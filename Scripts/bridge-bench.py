#!/usr/bin/env python3
"""Bench: a whole series translated through words-bridge, the way Words EX will do it.

  bridge-bench.py run SUBS.srt --engine ID [--batch 50] [--first N] [--prep whole|none|head:MIN]
                               [--minutes M] [--max-batches K]
                               [--out DIR] [--data DIR] [--app PATH] [--ex PATH]
  bridge-bench.py report DIR [DIR ...] [--quality FILE.md] [--ref NAME=FILE.srt ...]
  bridge-bench.py selftest

ID is what Words keeps as the chosen AI: qwen35-2b, qwen35-4b, gemma4-e4b,
qwen35-9b, apple, api. `run` starts its own Words without a window on a
throwaway data folder (the models are linked, never copied or written), sends
the prepare request and then the batches through the broker, and writes
requests.jsonl, translations.json, prep.json and summary.json into DIR.
The live way, as a learner watching would get it: `--prep none` (or
`head:10`, a preparation from the first ten minutes only), `--first 8` (a
small first batch, so the first subtitles come quickly), `--batch 20`. Each
cue's ready time is kept, and the summary plays the episode against them:
how long the learner waits before pressing play and how often, and for how
long, playback would stop for a translation that is not there yet. Progress
and requests.jsonl are written as the run goes.
`report` prints the table for ROADMAP "Итоги спайков" and, with --quality, a
sample of 40 lines side by side for reading.

The prompts are read from Words EX (src/core/llm/prompt.ts) so the bench asks
what the extension asks. The subtitles are never put in the repository.
Run it as `python3 -I Scripts/bridge-bench.py ...`.
"""
import json
import os
import re
import socket
import statistics
import struct
import subprocess
import sys
import tempfile
import time
import uuid
from datetime import datetime

here = os.path.dirname(os.path.abspath(__file__))
root = os.path.dirname(here)

CONTEXT_SIZE = 5
MIN_SPLIT = 5
PREP_TOKENS = 4096
BATCH_TOKENS = 8192

# copied from Words EX src/core/llm/prompt.ts
IDIOMS_SCHEMA = {
    "type": "array",
    "items": {
        "type": "object",
        "properties": {"expr": {"type": "string"}, "meaning": {"type": "string"}},
        "required": ["expr", "meaning"],
        "additionalProperties": False,
    },
}
BATCH_SCHEMA = {
    "type": "object",
    "properties": {
        "items": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "id": {"type": "string"},
                    "ru": {"type": "string"},
                    "idioms": IDIOMS_SCHEMA,
                },
                "required": ["id", "ru", "idioms"],
                "additionalProperties": False,
            },
        }
    },
    "required": ["items"],
    "additionalProperties": False,
}
PREP_SCHEMA = {
    "type": "object",
    "properties": {
        "glossary": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "en": {"type": "string"},
                    "ru": {"type": "string"},
                    "note": {"type": "string"},
                },
                "required": ["en", "ru"],
                "additionalProperties": False,
            },
        },
        "characters": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "name": {"type": "string"},
                    "gender": {"type": "string", "enum": ["m", "f", "unknown"]},
                },
                "required": ["name", "gender"],
                "additionalProperties": False,
            },
        },
        "synopsis": {"type": "string"},
    },
    "required": ["glossary", "characters", "synopsis"],
    "additionalProperties": False,
}


# MARK: - Subtitles

TIME = re.compile(r"(\d+):(\d+):(\d+)[,.](\d+)\s*-->\s*(\d+):(\d+):(\d+)[,.](\d+)")


def _ms(h, m, s, f):
    return ((int(h) * 60 + int(m)) * 60 + int(s)) * 1000 + int((f + "00")[:3])


def parse_subtitles(text):
    """Cues from .srt or .vtt: [{id, start_ms, end_ms, text}], ids from "1"."""
    cues = []
    for block in re.split(r"\n\s*\n", text.replace("\r\n", "\n").replace("\r", "\n").strip()):
        lines = block.split("\n")
        at = next((i for i, line in enumerate(lines) if TIME.search(line)), None)
        if at is None:
            continue
        g = TIME.search(lines[at]).groups()
        body = []
        for line in lines[at + 1:]:
            line = re.sub(r"<[^>]*>", "", line)
            line = re.sub(r"\{\\[^}]*\}", "", line).strip()
            if line:
                body.append(line)
        if not body:
            continue
        cues.append({"id": str(len(cues) + 1), "start_ms": _ms(*g[:4]), "end_ms": _ms(*g[4:]),
                     "text": "\n".join(body)})
    return cues


# MARK: - Requests, as Words EX builds them

def load_prompts(path):
    source = open(path, encoding="utf-8").read()
    found = {}
    for name in ("PREP_SYSTEM", "BATCH_SYSTEM"):
        m = re.search(r"export const " + name + r" = `(.*?)`;", source, re.DOTALL)
        if not m or "${" in m.group(1):
            sys.exit(f"cannot read {name} from {path}")
        found[name] = m.group(1)
    return found["PREP_SYSTEM"], found["BATCH_SYSTEM"]


def prep_text(cues):
    return "\n".join(c["text"] for c in cues)


def prep_block(prep):
    if not prep:
        return "No glossary for this episode."
    glossary = "\n".join(
        f"- {g['en']} — {g['ru']}" + (f" ({g['note']})" if g.get("note") else "") for g in prep["glossary"])
    characters = "\n".join(f"- {c['name']}: {c['gender']}" for c in prep["characters"])
    return "\n\n".join([f"Synopsis: {prep['synopsis']}", f"Glossary:\n{glossary or '-'}",
                        f"Characters:\n{characters or '-'}"])


def batch_text(cues, before, after):
    parts = []
    if before:
        parts.append("Context before (do not translate):\n" + "\n".join(c["text"] for c in before))
    parts.append("Translate:\n" + "\n".join(f"#{c['id']}\n{c['text']}" for c in cues))
    if after:
        parts.append("Context after (do not translate):\n" + "\n".join(c["text"] for c in after))
    return "\n\n".join(parts)


def example(schema):
    """The shape a JSON Schema asks for, as a sample answer: small models copy a
    sample far better than they read a schema."""
    kind = schema.get("type")
    if kind == "object":
        return {k: example(v) for k, v in schema.get("properties", {}).items()}
    if kind == "array":
        return [example(schema.get("items", {}))]
    if "enum" in schema:
        return "|".join(schema["enum"])
    return {"integer": 0, "number": 0, "boolean": False}.get(kind, "...")


EXAMPLE_LEAD = "Answer with JSON only, with no Markdown and no code fences, in exactly this shape:"


# MARK: - Reading answers, as parse.ts does

def json_level(text):
    """(level, value): strict, fenced (after taking off a fence or text around), invalid."""
    try:
        return "strict", json.loads(text)
    except ValueError:
        pass
    candidates = []
    m = re.search(r"```(?:json)?\s*(.*?)```", text, re.DOTALL)
    if m:
        candidates.append(m.group(1))
    a, b = text.find("{"), text.rfind("}")
    if 0 <= a < b:
        candidates.append(text[a:b + 1])
    for c in candidates:
        try:
            return "fenced", json.loads(c)
        except ValueError:
            pass
    return "invalid", None


def check_batch(text, batch):
    """(ok, reason or items). Items: [{id, ru, idioms}]."""
    level, value = json_level(text)
    if level == "invalid":
        return False, "не JSON", level
    if not isinstance(value, dict) or not isinstance(value.get("items"), list):
        return False, "не по схеме", level
    ids = {c["id"] for c in batch}
    seen, items = set(), []
    for raw in value["items"]:
        if not (isinstance(raw, dict) and isinstance(raw.get("id"), str) and isinstance(raw.get("ru"), str)
                and isinstance(raw.get("idioms"), list)
                and all(isinstance(i, dict) and isinstance(i.get("expr"), str) and isinstance(i.get("meaning"), str)
                        for i in raw["idioms"])):
            return False, "не по схеме", level
        ident = raw["id"].strip().lstrip("#")
        if ident not in ids:
            return False, "чужой id", level
        if ident in seen:
            return False, "дубль id", level
        if not raw["ru"].strip():
            return False, "пустой перевод", level
        seen.add(ident)
        items.append({"id": ident, "ru": raw["ru"].strip(), "idioms": raw["idioms"]})
    if ids - seen:
        return False, "нет перевода", level
    return True, items, level


def check_prep(text):
    level, value = json_level(text)
    if level == "invalid" or not isinstance(value, dict):
        return False, "не JSON", level
    try:
        ok = (isinstance(value["synopsis"], str)
              and all(isinstance(g["en"], str) and isinstance(g["ru"], str) for g in value["glossary"])
              and all(isinstance(c["name"], str) and c["gender"] in ("m", "f", "unknown")
                      for c in value["characters"]))
    except (KeyError, TypeError):
        ok = False
    return (True, value, level) if ok else (False, "не по схеме", level)


def translate_with_split(batch, ask, log):
    """Retry once, then halve down to MIN_SPLIT, as split.ts does.

    `ask(cues)` -> (ok, items or reason, code). Returns (items, failed) where
    failed maps id -> reason; `log` is told how many splits happened.
    """
    items, failed = [], {}

    def attempt(cues):
        reason = "invalid"
        for _ in range(2):
            ok, value, code = ask(cues)
            if ok:
                items.extend(value)
                return
            reason = value
            if code == "refused":
                break
        if len(cues) <= MIN_SPLIT:
            for c in cues:
                failed[c["id"]] = reason
            return
        log("split")
        mid = (len(cues) + 1) // 2
        attempt(cues[:mid])
        attempt(cues[mid:])

    attempt(batch)
    return items, failed


# MARK: - Talking to words-bridge

def frames(pipe):
    while True:
        head = pipe.read(4)
        if len(head) < 4:
            return
        (size,) = struct.unpack("=I", head)
        yield json.loads(pipe.read(size))


class Bridge:
    def __init__(self, path, env):
        self.proc = subprocess.Popen([path], stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=env)

    hint = "schema"

    def ask(self, task, system, text, schema, max_tokens):
        """(final frame, seconds, seconds to first piece, characters)."""
        rid = str(uuid.uuid4())
        if self.hint == "example" and schema:
            text = text + "\n\n" + EXAMPLE_LEAD + "\n" + json.dumps(example(schema), ensure_ascii=False)
            schema = None
        body = json.dumps({"v": 1, "id": rid, "op": "ai.ask", "task": task, "system": system, "text": text,
                           "schema": schema, "maxTokens": max_tokens, "stream": True}).encode()
        self.proc.stdin.write(struct.pack("=I", len(body)) + body)
        self.proc.stdin.flush()
        started = time.monotonic()
        first, chars = None, 0
        for frame in frames(self.proc.stdout):
            piece = frame.get("chunk", frame.get("reset"))
            if piece is not None:
                if first is None:
                    first = time.monotonic() - started
                chars = chars + len(piece) if "chunk" in frame else len(piece)
            if "ok" in frame:
                return frame, time.monotonic() - started, first, chars
        return {"ok": False, "code": "io", "error": "the broker closed"}, time.monotonic() - started, first, chars

    def close(self):
        try:
            self.proc.stdin.close()
            self.proc.wait(timeout=10)
        except Exception:
            self.proc.kill()


def can_connect(path):
    s = socket.socket(socket.AF_UNIX)
    s.settimeout(1)
    try:
        s.connect(path)
        return True
    except OSError:
        return False
    finally:
        s.close()


# MARK: - Playback against ready times

def playback(cues, ready):
    """The learner presses play when the first cue is ready; playback stops at a
    cue whose translation is not ready yet and goes on when it is. Returns the
    wait before play, the number of stops and their seconds in all."""
    if not cues or cues[0]["id"] not in ready:
        return {"startup_wait_seconds": None, "stalls": None, "stall_seconds": None}
    origin = cues[0]["start_ms"] / 1000
    start = ready[cues[0]["id"]]
    stalled, stalls = 0.0, 0
    for c in cues:
        if c["id"] not in ready:
            break
        due = start + (c["start_ms"] / 1000 - origin) + stalled
        if ready[c["id"]] > due + 0.01:
            stalls += 1
            stalled += ready[c["id"]] - due
    return {"startup_wait_seconds": round(start, 1), "stalls": stalls, "stall_seconds": round(stalled, 1)}


# MARK: - run

def option(args, name, default=None):
    if name in args:
        i = args.index(name)
        value = args[i + 1]
        del args[i:i + 2]
        return value
    return default


def latin_words(text):
    return re.findall(r"[A-Za-z]{2,}", text)


def run(args):
    engine_id = option(args, "--engine")
    batch_size = int(option(args, "--batch", "50"))
    max_batches = option(args, "--max-batches")
    first_size = int(option(args, "--first", "0")) or batch_size
    prep_mode = option(args, "--prep", "whole")
    limit_minutes = option(args, "--minutes")
    hint = option(args, "--hint", "schema")
    app = os.path.abspath(option(args, "--app", os.path.join(root, "build/Build/Products/Debug/Words.app")))
    ex = option(args, "--ex", os.path.join(root, "..", "Words EX", "src/core/llm/prompt.ts"))
    data = os.path.abspath(option(args, "--data", os.path.join(tempfile.gettempdir(), "words-bench-data")))
    stamp = datetime.now().strftime("%Y%m%d-%H%M")
    out = option(args, "--out", os.path.join(tempfile.gettempdir(), "words-bench",
                                            f"{engine_id}-{stamp}-b{batch_size}-p{prep_mode.replace(':', '')}"))
    if not engine_id or not args:
        sys.exit(__doc__)
    real = os.path.expanduser("~/Library/Application Support/Words")
    if os.path.realpath(data) == os.path.realpath(real):
        sys.exit("refusing to run on your real library: pick another --data")
    socket_path = os.path.join(data, "bridge.sock")
    if len(socket_path.encode()) > 103:
        sys.exit("the data folder path is too long for the bridge socket: pass a shorter --data")

    cues = parse_subtitles(open(args[0], encoding="utf-8-sig").read())
    if limit_minutes:
        cues = [c for c in cues if c["start_ms"] - cues[0]["start_ms"] < float(limit_minutes) * 60000]
    if not cues:
        sys.exit("no cues found in the file")
    if prep_mode == "none":
        prep_cues = []
    elif prep_mode == "whole":
        prep_cues = cues
    elif prep_mode.startswith("head:"):
        prep_cues = [c for c in cues if c["start_ms"] - cues[0]["start_ms"] < float(prep_mode[5:]) * 60000]
    else:
        sys.exit("--prep is whole, none or head:MINUTES")
    prep_system, batch_system = load_prompts(ex)

    os.makedirs(data, exist_ok=True)
    os.makedirs(out, exist_ok=True)
    log = open(os.path.join(out, "requests.jsonl"), "w")
    models = os.path.join(data, "Models")
    if not os.path.lexists(models):
        os.symlink(os.path.join(real, "Models"), models)
    if can_connect(socket_path):
        sys.exit("a Words already listens on this data folder")

    env = dict(os.environ, WORDS_DATA_FOLDER=data)
    words = subprocess.Popen([os.path.join(app, "Contents/MacOS/Words"), "--bridge-host", "-companion", engine_id],
                             env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    bridge = None
    requests, translations, failed_all = [], {}, {}
    splits = 0
    prep = None
    summary = {}
    ready = {}
    prepare_seconds = 0
    try:
        deadline = time.monotonic() + 20
        while not can_connect(socket_path):
            if time.monotonic() > deadline or words.poll() is not None:
                sys.exit("Words did not start listening within 20 seconds")
            time.sleep(0.2)
        bridge = Bridge(os.path.join(app, "Contents/MacOS/words-bridge"), env)
        bridge.hint = hint
        engine_info = {}
        started = time.monotonic()

        def record(kind, ids, size, final, seconds, first, chars, level, ok, reason):
            row = {"kind": kind, "ids": ids, "size": size, "seconds": round(seconds, 2),
                   "first_chunk": None if first is None else round(first, 2), "chars_out": chars,
                   "json_level": level, "ok": ok, "reason": reason, "code": final.get("code")}
            requests.append(row)
            log.write(json.dumps(row, ensure_ascii=False) + "\n")
            log.flush()

        def stop_on_unavailable(final):
            if final.get("code") in ("ai-unavailable", "no-words"):
                sys.exit(f"stopped: {final.get('code')} {final.get('reason', '')}: {final.get('error')}")

        # preparation
        final = None
        if prep_cues:
            print(f"preparing from {len(prep_cues)} cues...", flush=True)
            final, seconds, first, chars = bridge.ask("prepare", prep_system, prep_text(prep_cues), PREP_SCHEMA, PREP_TOKENS)
            stop_on_unavailable(final)
            prepare_seconds = seconds
            print(f"preparation: {'ok' if final.get('ok') else final.get('code')} in {seconds:.1f} s", flush=True)
        level = "invalid"
        if final is None:
            pass
        elif final.get("ok"):
            engine_info = final["value"].get("engine", {})
            ok, value, level = check_prep(final["value"]["text"])
            if ok:
                prep = value
                json.dump(value, open(os.path.join(out, "prep.json"), "w"), ensure_ascii=False, indent=1)
            record("prepare", f"1-{prep_cues[-1]['id']}", len(prep_cues), final, seconds, first, chars, level, ok,
                   None if ok else value)
        else:
            record("prepare", f"1-{prep_cues[-1]['id']}", len(prep_cues), final, seconds, first, chars, level, False,
                   final.get("reason") or final.get("code"))
        block = prep_block(prep)

        batches = [cues[:first_size]] + [cues[i:i + batch_size] for i in range(first_size, len(cues), batch_size)]
        if max_batches:
            batches = batches[:int(max_batches)]
        by_index = {c["id"]: i for i, c in enumerate(cues)}
        batch_seconds, first_ok, first_ready = [], 0, None

        for n, batch in enumerate(batches):
            first_try = {"ok": None}

            def ask(part):
                nonlocal engine_info
                a = by_index[part[0]["id"]]
                b = by_index[part[-1]["id"]]
                text = block + "\n\n" + batch_text(part, cues[max(0, a - CONTEXT_SIZE):a], cues[b + 1:b + 1 + CONTEXT_SIZE])
                final, seconds, first, chars = bridge.ask("translate", batch_system, text, BATCH_SCHEMA, BATCH_TOKENS)
                stop_on_unavailable(final)
                ids = f"{part[0]['id']}-{part[-1]['id']}"
                if not final.get("ok"):
                    record("batch", ids, len(part), final, seconds, first, chars, "invalid", False,
                           final.get("reason") or final.get("code"))
                    code = final.get("reason") if final.get("reason") in ("refused",) else "other"
                    result = (False, final.get("reason") or final.get("code") or "ошибка", code)
                else:
                    engine_info = final["value"].get("engine", engine_info)
                    ok, value, level = check_batch(final["value"]["text"], part)
                    record("batch", ids, len(part), final, seconds, first, chars, level, ok, None if ok else value)
                    if not ok:
                        with open(os.path.join(out, "rejected.jsonl"), "a") as f:
                            f.write(json.dumps({"ids": ids, "reason": value, "text": final["value"]["text"]},
                                               ensure_ascii=False) + "\n")
                    result = (True, value, None) if ok else (False, value, "invalid")
                    if ok:
                        batch_seconds.append(seconds)
                if first_try["ok"] is None and len(part) == len(batch):
                    first_try["ok"] = result[0]
                return result

            def note(what):
                nonlocal splits
                splits += 1

            items, failed = translate_with_split(batch, ask, note)
            if first_try["ok"]:
                first_ok += 1
            if first_ready is None:
                first_ready = time.monotonic() - started
            now = time.monotonic() - started
            for item in items:
                cue = cues[by_index[item["id"]]]
                translations[item["id"]] = {"en": cue["text"], "ru": item["ru"], "idioms": item["idioms"]}
            for c in batch:
                ready[c["id"]] = now
            failed_all.update(failed)
            with open(os.path.join(out, "translations.json"), "w") as f:
                json.dump(translations, f, ensure_ascii=False, indent=1)
            last = batch[-1]
            video = (last["end_ms"] - cues[0]["start_ms"]) / 1000
            print(f"[{100 * by_index[last['id']] // len(cues) + 1:3d}%] cues {batch[0]['id']}-{last['id']} of {len(cues)}"
                  f"  video {int(video // 60):02d}:{int(video % 60):02d}  elapsed {now:.0f} s"
                  f"  ahead {video - (now - (first_ready or now)):+.0f} s"
                  + (f"  failed {len(failed)}" if failed else ""), flush=True)

        total = time.monotonic() - started
        minutes = (cues[-1]["end_ms"] - cues[0]["start_ms"]) / 60000
        done = [c for c in cues if c["id"] in translations] if max_batches else cues
        translated_minutes = minutes * (len(done) / len(cues)) if max_batches else minutes
        glossary = {g["en"].lower() for g in (prep or {}).get("glossary", [])}
        glossary_words = {w.lower() for g in glossary for w in latin_words(g)}
        latin = sum(1 for t in translations.values()
                    if any(w.lower() not in glossary_words for w in latin_words(t["ru"])))
        mismatch = sum(1 for t in translations.values() if t["ru"].count("\n") != t["en"].count("\n"))
        idioms = sum(len(t["idioms"]) for t in translations.values())
        batch_rows = [r for r in requests if r["kind"] == "batch"]
        ok_rows = [r for r in batch_rows if r["ok"]]
        chars_total = sum(r["chars_out"] for r in ok_rows)
        seconds_ok = sum(r["seconds"] for r in ok_rows) or 1
        play = playback(cues, ready)
        summary = {
            "prep": prep_mode, "first": first_size, "hint": hint, **play,
            "engine": engine_info, "engine_id": engine_id, "batch": batch_size, "cues": len(cues),
            "translated": len(translations), "video_minutes": round(translated_minutes, 1),
            "prepare_seconds": round(prepare_seconds, 1),
            "first_batch_ready_seconds": None if first_ready is None else round(first_ready, 1),
            "total_seconds": round(total, 1),
            "seconds_per_cue": round(total / max(1, len(translations)), 2),
            "speed": round(translated_minutes / (total / 60), 2) if total else 0,
            "batch_seconds_median": round(statistics.median(batch_seconds), 1) if batch_seconds else None,
            "batch_seconds_max": round(max(batch_seconds), 1) if batch_seconds else None,
            "requests": len(requests), "batches": len(batches), "batches_ok_first_try": first_ok,
            "strict_json_share": round(sum(1 for r in requests if r["json_level"] == "strict") / len(requests), 2),
            "fenced_json_share": round(sum(1 for r in requests if r["json_level"] in ("strict", "fenced")) / len(requests), 2),
            "splits": splits, "failed_cues": len(failed_all), "latin_lines": latin, "line_mismatch": mismatch,
            "idioms_per_100": round(100 * idioms / max(1, len(translations)), 1),
            "chars_per_second": round(chars_total / seconds_ok, 1),
        }
    finally:
        log.close()
        if bridge:
            bridge.close()
        words.terminate()
        try:
            words.wait(timeout=10)
        except subprocess.TimeoutExpired:
            words.kill()
        json.dump(translations, open(os.path.join(out, "translations.json"), "w"), ensure_ascii=False, indent=1)
        if summary:
            json.dump(summary, open(os.path.join(out, "summary.json"), "w"), ensure_ascii=False, indent=1)
    print(json.dumps(summary, ensure_ascii=False, indent=1))
    print(f"written to {out}")
    return 0


# MARK: - report

def sample_indexes(n, count=40):
    return [round(i * (n - 1) / (count - 1)) for i in range(count)]


def report(args):
    quality = option(args, "--quality")
    refs = []
    while "--ref" in args:
        name, _, path = option(args, "--ref").partition("=")
        refs.append((name, reference(open(path, encoding="utf-8-sig").read())))
    folders = args
    if not folders:
        sys.exit(__doc__)
    rows, runs = [], []
    for folder in folders:
        s = json.load(open(os.path.join(folder, "summary.json")))
        runs.append((s, json.load(open(os.path.join(folder, "translations.json")))))
        e = s.get("engine", {})
        pct = lambda x: f"{round(100 * x)}"
        rows.append([e.get("name", s["engine_id"]), s.get("prep", "whole"), f"{s.get('first', s['batch'])}/{s['batch']}",
                     s.get("startup_wait_seconds"), f"{s.get('stalls')} / {s.get('stall_seconds')}", s["cues"], s["video_minutes"], s["prepare_seconds"],
                     s["first_batch_ready_seconds"], round(s["total_seconds"] / 60, 1), s["speed"],
                     f"{s['batch_seconds_median']} / {s['batch_seconds_max']}",
                     pct(s["batches_ok_first_try"] / max(1, s["batches"])), pct(s["strict_json_share"]),
                     s["splits"], s["failed_cues"], s["latin_lines"], s["line_mismatch"], s["idioms_per_100"]])
        rows[-1][5:6] = []
    head = ["Модель", "Подготовка", "Первая/пачка", "Ждать до старта, с", "Пауз / с",
            "Реплик", "Мин видео", "Подготовка, с", "Первая пачка готова, с", "Всего, мин",
            "Скорость ×", "Пачка мед./макс, с", "Годных с 1-го раза, %", "Строгий JSON, %", "Делений",
            "Без перевода", "Латиница", "Строк не совпало", "Идиом на 100"]
    print("| " + " | ".join(head) + " |")
    print("|" + "---|" * len(head))
    for row in rows:
        print("| " + " | ".join(str(x) for x in row) + " |")
    if quality:
        ids = sorted({i for _, t in runs for i in t}, key=int)
        everything = max((len(t) for _, t in runs), default=0)
        total = max((s["cues"] for s, _ in runs), default=everything)
        picks = [str(i + 1) for i in sample_indexes(total)]
        names = [s.get("engine", {}).get("name", s["engine_id"]) for s, _ in runs] + [n for n, _ in refs]
        runs = runs + [({}, r) for _, r in refs]
        cell = lambda x: x.replace("|", "\\|").replace("\n", "<br>")
        english = {}
        for _, t in runs:
            for i, v in t.items():
                english.setdefault(i, v["en"])
        with open(quality, "w") as f:
            f.write("| # | en | " + " | ".join(names) + " |\n|" + "---|" * (2 + len(names)) + "\n")
            for i in picks:
                row = [cell(t[i]["ru"]) if i in t else "—" for _, t in runs]
                f.write(f"| {i} | {cell(english.get(i, '—'))} | " + " | ".join(row) + " |\n")
            f.write("\n## Оценка\n\n")
        print(f"quality sample written to {quality}")
    return 0


def reference(text):
    """A translated .srt as {id: {"ru"}}: the Cyrillic lines of each cue, so a
    two-language file (English lines, then Russian) works too. Ids are by order,
    like parse_subtitles, and the timings must be the same file's."""
    out = {}
    for c in parse_subtitles(text):
        ru = [line for line in c["text"].split("\n") if re.search("[А-Яа-яЁё]", line)]
        out[c["id"]] = {"en": "", "ru": "\n".join(ru) or "—"}
    return out


# MARK: - selftest

def selftest():
    n = 0

    def ok(cond, what):
        nonlocal n
        assert cond, what
        n += 1
        print(f"ok {n}: {what}")

    srt = ("1\n00:00:01,000 --> 00:00:02,500\n<i>Hello</i> there.\nSecond line.\n\n"
           "2\n00:00:03,000 --> 00:00:04,000\n{\\an8}\n\n"
           "3\n00:00:05,250 --> 00:00:06,000\nBye.\n")
    cues = parse_subtitles(srt)
    ok(len(cues) == 2 and [c["id"] for c in cues] == ["1", "2"], "srt: empty cue skipped, ids in order")
    ok(cues[0]["text"] == "Hello there.\nSecond line." and cues[0]["start_ms"] == 1000 and cues[0]["end_ms"] == 2500,
       "srt: tags off, two lines kept, times in ms")
    vtt = "WEBVTT\n\nNOTE a note\n\n00:00:01.500 --> 00:00:02.000\nOne\n\ncue-2\n00:00:03.000 --> 00:00:04.000\nTwo"
    cues = parse_subtitles(vtt)
    ok([c["text"] for c in cues] == ["One", "Two"] and cues[0]["start_ms"] == 1500, "vtt: header, note and cue names skipped")

    small = [{"id": "1", "text": "Hi"}, {"id": "2", "text": "Yo\nYo"}]
    ok(batch_text(small[1:], small[:1], []) == "Context before (do not translate):\nHi\n\nTranslate:\n#2\nYo\nYo",
       "batch text: context, then the numbered cues")
    ok(prep_block(None) == "No glossary for this episode.", "prep block without a preparation")
    prep = {"synopsis": "S", "glossary": [{"en": "A", "ru": "Б", "note": "н"}, {"en": "C", "ru": "Д"}],
            "characters": [{"name": "X", "gender": "f"}]}
    ok(prep_block(prep) == "Synopsis: S\n\nGlossary:\n- A — Б (н)\n- C — Д\n\nCharacters:\n- X: f", "prep block with a preparation")
    ok(prep_text(small) == "Hi\nYo\nYo", "prep text: the lines one under another")

    good = json.dumps({"items": [{"id": "1", "ru": "а", "idioms": []}]})
    ok(json_level(good)[0] == "strict", "json level: strict")
    ok(json_level("```json\n" + good + "\n```")[0] == "fenced", "json level: fenced")
    ok(json_level("{broken")[0] == "invalid", "json level: invalid")

    batch = [{"id": "11"}, {"id": "12"}]

    def answer(*items):
        return json.dumps({"items": [{"id": i, "ru": r, "idioms": []} for i, r in items]})

    ok(check_batch(answer(("11", "а"), ("#12", "б")), batch)[0], "a '#12' id is the id 12")
    ok(check_batch(answer(("11", "а"), ("99", "б")), batch)[1] == "чужой id", "a stranger id")
    ok(check_batch(answer(("11", "а"), ("11", "б")), batch)[1] == "дубль id", "a double id")
    ok(check_batch(answer(("11", "а"), ("12", " ")), batch)[1] == "пустой перевод", "an empty translation")
    ok(check_batch(answer(("11", "а")), batch)[1] == "нет перевода", "a missing cue")
    ok(check_batch('{"items": 3}', batch)[1] == "не по схеме", "not the schema")
    ok(check_batch("nonsense", batch)[1] == "не JSON", "not JSON")

    # A model that answers well only up to ten cues.
    calls = []

    def fake(cues):
        calls.append(len(cues))
        if len(cues) > 10:
            return False, "не по схеме", "invalid"
        return True, [{"id": c["id"], "ru": "x", "idioms": []} for c in cues], None

    splits = []
    items, failed = translate_with_split([{"id": str(i)} for i in range(40)], fake, splits.append)
    ok(len(items) == 40 and not failed, "split: all forty translated")
    ok(calls == [40, 40, 20, 20, 10, 10, 20, 20, 10, 10], f"split: a retry, then halves, as the rule says ({calls})")
    items, failed = translate_with_split([{"id": str(i)} for i in range(4)], lambda c: (False, "нет перевода", "invalid"), splits.append)
    ok(not items and len(failed) == 4, "split: a small batch that never works is failed, not halved")

    ref = reference("1\n00:00:01,000 --> 00:00:02,000\nHi.\nПривет.\n\n2\n00:00:03,000 --> 00:00:04,000\nYo\n")
    ok(ref["1"]["ru"] == "Привет." and ref["2"]["ru"] == "—", "reference: Russian lines of a two-language file")
    cs = [{"id": str(i), "start_ms": i * 10000} for i in range(1, 5)]
    ok(playback(cs, {"1": 5, "2": 6, "3": 40, "4": 41}) == {"startup_wait_seconds": 5, "stalls": 1, "stall_seconds": 15.0},
       "playback: wait for the first cue, one stop for a late one")
    ok(playback(cs, {"1": 5, "2": 5, "3": 5, "4": 5})["stalls"] == 0, "playback: no stops when all is ready")

    ok(example(BATCH_SCHEMA) == {"items": [{"id": "...", "ru": "...", "idioms": [{"expr": "...", "meaning": "..."}]}]},
       "example: the batch shape")
    ok(example(PREP_SCHEMA)["characters"] == [{"name": "...", "gender": "m|f|unknown"}], "example: an enum")

    picks = sample_indexes(600)
    ok(len(set(picks)) == 40 and picks[0] == 0 and picks[-1] == 599, "sample: forty different, first 0, last 599")
    print(f"selftest: {n} ok")
    return 0


if __name__ == "__main__":
    argv = sys.argv[1:]
    if not argv:
        sys.exit(__doc__)
    command, rest = argv[0], argv[1:]
    if command == "run":
        sys.exit(run(rest))
    if command == "report":
        sys.exit(report(rest))
    if command == "selftest":
        sys.exit(selftest())
    sys.exit(__doc__)
