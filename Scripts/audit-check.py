#!/usr/bin/env python3
"""Checks the format of docs/AUDIT.md and its links to ROADMAP and DECISIONS.

Usage (from anywhere inside the repository):
    python3 Scripts/audit-check.py [--partial] [--allow-code-changes]
                                   [--audit PATH] [--roadmap PATH] [--decisions PATH]

--partial             the walk is not finished: skip the checks that need stages
                      and outcomes (plan items 10-14).
--allow-code-changes  stage 2x fixes code, so do not require the code to equal
                      the base commit.
Exit code 0 - fine; 1 - one error per line on stderr.
"""
import argparse
import re
import subprocess
import sys
from pathlib import Path

SECTIONS = [
    "Model", "Scheduling", "Persistence", "Exchange", "Anki", "Bridge", "Services",
    "App", "DesignSystem", "Scripts", "Features/Study", "Features/Words",
    "Features/Library", "Features/Home", "Features/Statistics", "Features/Language",
    "Features/Export", "Features/Games", "Features/Companion", "Features/Association",
    "Features/Audio", "Features/Intro", "Packages/WordsCompanion",
    "Packages/WordFallSDK", "Tests",
]
KINDS = ["логическая дыра", "мёртвый код", "дубль", "медленное место",
         "зависимость не в ту сторону", "нет проверки"]
LEVELS = ["высокая", "средняя", "низкая"]
FINDING_FIELDS = ["Место", "Раздел", "Вид", "Важность", "Что не так",
                  "Подтверждено", "Чем проверить фикс", "Этап", "Статус"]
DECISION_FIELDS = ["Место", "Раздел", "Правило", "Причина", "Итог"]
CODE_DIRS = ["Words", "Bridge", "Packages", "Tests", "Words.xcodeproj"]
FIELD_RE = re.compile(r"^- \*\*([^*]+):\*\*\s*(.*)$")
PLACE_RE = re.compile(r"`([^`]+?):(\d+)(?:-(\d+))?`")

errors = []


def err(where, message):
    errors.append(f"AUDIT.md: {where}: {message}")


def git(root, *args):
    return subprocess.run(["git", *args], cwd=root, capture_output=True, text=True)


class Base:
    """Files as they were in the base commit."""

    def __init__(self, root, commit):
        self.root, self.commit, self.cache = root, commit, {}

    def lines(self, path):
        """Number of lines of the file, or None if it does not exist."""
        if path not in self.cache:
            r = git(self.root, "show", f"{self.commit}:{path}")
            self.cache[path] = len(r.stdout.splitlines()) if r.returncode == 0 else None
        return self.cache[path]

    def has_commit(self, ref):
        return git(self.root, "cat-file", "-e", f"{ref}^{{commit}}").returncode == 0


def split_sections(text):
    """'## Name' -> list of lines until the next '## '."""
    result, name = {}, None
    for line in text.splitlines():
        m = re.match(r"^## (.+?)\s*$", line)
        if m:
            name = m.group(1)
            result[name] = []
        elif name is not None:
            result[name].append(line)
    return result


def parse_entries(lines, prefix):
    """Entries '### A-001. Title' with '- **Field:** value' lines."""
    entries, current = [], None
    head = re.compile(rf"^### ({prefix}-\d{{3}})\. (.+)$")
    for line in lines:
        m = head.match(line)
        if m:
            current = {"id": m.group(1), "title": m.group(2), "fields": {}, "order": []}
            entries.append(current)
            continue
        if line.startswith("### "):
            current = None
            continue
        if current is None:
            continue
        f = FIELD_RE.match(line)
        if f:
            current["fields"].setdefault(f.group(1), []).append(f.group(2).strip())
            current["order"].append(f.group(1))
            current["open"] = True
        elif not line.strip():
            current["open"] = False
        elif current.get("open") and not line.startswith(("- ", ">")):
            last = current["order"][-1]
            current["fields"][last][-1] += " " + line.strip()
    return entries


def check_fields(entry, required):
    for name in required:
        values = entry["fields"].get(name, [])
        if len(values) != 1:
            err(entry["id"], f"поле «{name}» должно быть ровно одно, найдено {len(values)}")
        elif not values[0]:
            err(entry["id"], f"поле «{name}» пустое")
    return {n: v[0] for n, v in entry["fields"].items() if len(v) == 1}


def check_places(entry, value, base):
    places = PLACE_RE.findall(value)
    if not places:
        err(entry["id"], "в «Место» нет ни одного `файл:строка`")
    for path, start, end in places:
        count = base.lines(path)
        if count is None:
            err(entry["id"], f"файла {path} нет в коммите {base.commit}")
            continue
        last = int(end) if end else int(start)
        if int(start) < 1 or last < int(start) or last > count:
            err(entry["id"], f"{path}:{start}{'-' + end if end else ''} вне файла ({count} строк)")


def check_findings(findings, base, partial):
    seen = []
    for e in findings:
        if e["id"] in seen:
            err(e["id"], "номер повторяется")
        if seen and e["id"] < seen[-1]:
            err(e["id"], "номера идут не по возрастанию")
        seen.append(e["id"])
        f = check_fields(e, FINDING_FIELDS)
        if f.get("Раздел") and f["Раздел"] not in SECTIONS:
            err(e["id"], f"неизвестный раздел «{f['Раздел']}»")
        if f.get("Вид") and f["Вид"] not in KINDS:
            err(e["id"], f"неизвестный вид «{f['Вид']}»")
        if f.get("Важность") and f["Важность"] not in LEVELS:
            err(e["id"], f"неизвестная важность «{f['Важность']}»")
        proof = f.get("Подтверждено", "")
        if proof and not proof.startswith(("проверкой", "чтением", "предположение")):
            err(e["id"], "«Подтверждено» начинается не с проверкой/чтением/предположение")
        if proof.startswith("предположение") and f.get("Важность") == "высокая":
            err(e["id"], "высокая важность не может быть предположением")
        status = f.get("Статус", "")
        if status and not status.startswith(("открыта", "закрыта", "оставлена")):
            err(e["id"], "«Статус» начинается не с открыта/закрыта/оставлена")
        if status.startswith("открыта") and f.get("Место"):
            check_places(e, f["Место"], base)
        stage = f.get("Этап", "")
        if stage and stage != "—":
            if not (re.fullmatch(r"2[a-z]", stage) or
                    (stage.startswith("не чиним: ") and len(stage[len("не чиним: "):].split()) >= 3)):
                err(e["id"], f"«Этап» должен быть 2x или «не чиним: <причина из 3+ слов>», сейчас «{stage}»")
        elif not partial:
            err(e["id"], "«Этап» не заполнен")


def check_decisions(decisions, findings, base, partial, decisions_text):
    seen = []
    finding_ids = {e["id"] for e in findings}
    decision_nums = set(re.findall(r"^### (\d+)\. ", decisions_text, re.M))
    for e in decisions:
        if e["id"] in seen:
            err(e["id"], "номер повторяется")
        if seen and e["id"] < seen[-1]:
            err(e["id"], "номера идут не по возрастанию")
        seen.append(e["id"])
        f = check_fields(e, DECISION_FIELDS)
        if f.get("Раздел") and f["Раздел"] not in SECTIONS:
            err(e["id"], f"неизвестный раздел «{f['Раздел']}»")
        if f.get("Место"):
            check_places(e, f["Место"], base)
        reason = f.get("Причина", "")
        if reason:
            check_reason(e, reason, base, partial)
        outcome = f.get("Итог", "")
        if outcome == "—":
            if not partial:
                err(e["id"], "«Итог» не заполнен")
        elif outcome:
            m = re.fullmatch(r"в DECISIONS п\. (\d+)", outcome)
            n = re.fullmatch(r"находка (A-\d{3})", outcome)
            if m:
                if m.group(1) not in decision_nums:
                    err(e["id"], f"в DECISIONS нет пункта {m.group(1)}")
                if reason == "неизвестно":
                    err(e["id"], "перенесено в DECISIONS, а причина «неизвестно»")
            elif n:
                if n.group(1) not in finding_ids:
                    err(e["id"], f"находки {n.group(1)} нет")
            elif not outcome.startswith("не записываем: "):
                err(e["id"], f"«Итог» не по формату: «{outcome}»")


def check_reason(entry, reason, base, partial):
    m = re.match(r"^`(ARCHITECTURE\.md|README\.md):(\d+)` — .+", reason)
    if m:
        count = base.lines(m.group(1))
        if count is None or not 1 <= int(m.group(2)) <= count:
            err(entry["id"], f"причина ссылается на {m.group(1)}:{m.group(2)}, такой строки нет")
        return
    m = re.match(r"^коммит `([0-9a-f]{7,40})` — .+", reason)
    if m:
        if not base.has_commit(m.group(1)):
            err(entry["id"], f"причина ссылается на несуществующий коммит {m.group(1)}")
        return
    if reason == "неизвестно":
        return
    if re.match(r"^пользователь \(\d{2}\.\d{2}\.\d{4}\) — .+", reason):
        if partial:
            err(entry["id"], "причина «пользователь» разрешена только после 1e (без --partial)")
        return
    err(entry["id"], "«Причина» не по формату: нужна ссылка на ARCHITECTURE.md/README.md, коммит или «неизвестно»")


def check_walk_table(lines, findings, partial):
    rows = []
    for line in lines:
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if line.startswith("|") and len(cells) == 5 and cells[0] not in ("Раздел", "---") \
                and not set(cells[0]) <= {"-"}:
            rows.append(cells)
    names = [r[0] for r in rows]
    if sorted(names) != sorted(SECTIONS):
        err("Обход", f"в таблице должны быть ровно 25 разделов из плана; лишние/недостающие: "
                     f"{sorted(set(names) ^ set(SECTIONS))}")
    for name, _, _, done, count in rows:
        if done == "да":
            expected = sum(1 for e in findings if e["fields"].get("Раздел", [""])[0] == name)
            if count != str(expected):
                err("Обход", f"{name}: «Находок» {count}, а находок с этим разделом {expected}")
        elif done != "нет":
            err("Обход", f"{name}: «Пройден» должно быть да или нет")
        elif not partial:
            err("Обход", f"{name}: раздел не пройден")


def check_roadmap(findings, roadmap_text):
    stages = {}
    for e in findings:
        stage = e["fields"].get("Этап", [""])[0]
        if re.fullmatch(r"2[a-z]", stage):
            stages.setdefault(stage, []).append(e["id"])
    for stage, ids in stages.items():
        m = re.search(rf"^### Этап {stage}\.[^\n]*\n(.*?)(?=^### |\Z)", roadmap_text, re.M | re.S)
        if not m:
            err("ROADMAP", f"нет заголовка «### Этап {stage}.»")
        else:
            mentioned = set(re.findall(r"A-\d{3}", m.group(1)))
            for i in ids:
                if i not in mentioned:
                    err(i, f"в ROADMAP, этап {stage}, находка не упомянута")
        if not re.search(rf"^\s*- \[[ x~]\] {stage}\.", roadmap_text, re.M):
            err("ROADMAP", f"в «Статусе» нет строки «- [ ] {stage}.»")
    owner = {i: s for s, ids in stages.items() for i in ids}
    for m in re.finditer(r"^### Этап (2[a-z])\.[^\n]*\n(.*?)(?=^### |\Z)", roadmap_text, re.M | re.S):
        for i in set(re.findall(r"A-\d{3}", m.group(2))):
            if owner.get(i) != m.group(1):
                err(i, f"в ROADMAP числится за этапом {m.group(1)}, а в AUDIT.md этап «{owner.get(i, '—')}»")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--partial", action="store_true")
    ap.add_argument("--allow-code-changes", action="store_true")
    ap.add_argument("--audit")
    ap.add_argument("--roadmap")
    ap.add_argument("--decisions")
    args = ap.parse_args()

    top = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True,
                         cwd=Path(__file__).resolve().parent)
    root = Path(top.stdout.strip())
    audit_path = Path(args.audit) if args.audit else root / "docs/AUDIT.md"
    roadmap_path = Path(args.roadmap) if args.roadmap else root / "docs/ROADMAP.md"
    decisions_path = Path(args.decisions) if args.decisions else root / "docs/DECISIONS.md"

    if not audit_path.exists():
        print(f"AUDIT.md: файла нет: {audit_path}", file=sys.stderr)
        return 1
    if "docs/AUDIT.md" not in (root / "CLAUDE.md").read_text(encoding="utf-8"):
        err("CLAUDE.md", "нет ссылки на docs/AUDIT.md")

    text = audit_path.read_text(encoding="utf-8")
    m = re.search(r"Обход по коммиту `([0-9a-f]{7,40})`", text)
    if not m:
        err("шапка", "нет «Обход по коммиту `<hash>`»")
        print("\n".join(errors), file=sys.stderr)
        return 1
    base = Base(root, m.group(1))
    if not base.has_commit(base.commit):
        err("шапка", f"коммита {base.commit} нет в репозитории")
    elif not args.allow_code_changes:
        diff = git(root, "diff", "--quiet", base.commit, "--", *CODE_DIRS)
        if diff.returncode != 0:
            err("код", f"код изменился после базового коммита {base.commit}")

    sections = split_sections(text)
    findings = parse_entries(sections.get("Находки", []), "A")
    decisions = parse_entries(sections.get("Решения в коде", []), "R")
    check_findings(findings, base, args.partial)
    check_decisions(decisions, findings, base, args.partial,
                    decisions_path.read_text(encoding="utf-8") if decisions_path.exists() else "")
    check_walk_table(sections.get("Обход", []), findings, args.partial)
    if not args.partial:
        check_roadmap(findings, roadmap_path.read_text(encoding="utf-8"))

    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    print(f"ok: {len(findings)} находок, {len(decisions)} решений в коде")
    return 0


if __name__ == "__main__":
    sys.exit(main())
