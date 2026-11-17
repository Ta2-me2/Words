#!/usr/bin/env python3
"""Checks that no interface text bypasses the String Catalog.

Usage (from anywhere inside the repository, after an xcodebuild of Words):
    python3 -I Scripts/strings-check.py [--build build] [--config Debug]
    python3 -I Scripts/strings-check.py selftest

What it checks:
1. Words/Resources/Localizable.xcstrings and InfoPlist.xcstrings: source
   language English, no other language, no stale entries, every plural has
   "one" and "other", a value keeps the placeholders of its key.
2. The catalog holds exactly the keys the compiler extracted (*.stringsdata of
   the Words target). Fill it with
   xcodebuild -exportLocalizations -project Words.xcodeproj -scheme Words ...
3. Every string literal in Words/ and Packages/WordsCompanion/Sources that
   reads like text is either one the compiler extracted (it goes through the
   catalog), or sits in a file listed in Scripts/strings-exempt.txt, or carries
   a "// not UI: <reason>" marker on its line. Hand-made plurals
   (`n == 1 ? "word" : "words"`) are errors too.
4. Files the words-bridge target compiles hold no localized calls: the helper
   has no catalog.
5. Every human-readable INFOPLIST_KEY_* is in InfoPlist.xcstrings.
6. Scripts/strings-baseline.txt, while it exists, lists known violations
   ("path: literal"). They are counted, not reported; a new violation is an
   error, and so is a baseline line that no longer matches (it only shrinks).

Exit code 0 - fine; 1 - one error per line on stderr.
"""
import argparse
import fnmatch
import json
import re
import sys
import textwrap
from pathlib import Path

SOURCE_DIRS = ["Words", "Packages/WordsCompanion/Sources"]
CATALOG = "Words/Resources/Localizable.xcstrings"
INFOPLIST_CATALOG = "Words/Resources/InfoPlist.xcstrings"
PBXPROJ = "Words.xcodeproj/project.pbxproj"
EXEMPT = "Scripts/strings-exempt.txt"
BASELINE = "Scripts/strings-baseline.txt"
FIXTURES = "Scripts/strings-fixtures"
HUMAN_INFOPLIST = re.compile(
    r"INFOPLIST_KEY_(CFBundleDisplayName|CFBundleName|NSHumanReadableCopyright|NS\w+UsageDescription)\s*=")
MARKER = re.compile(r"//\s*not UI:\s*(\S.*)?$")
LOCALIZED_CALL = re.compile(
    r"String\(localized:|LocalizedStringResource|LocalizedStringKey|NSLocalizedString|Text\(\s*\"")
# A call whose text never reaches a person: logs, assertions, previews.
QUIET_CALL = re.compile(
    r"\b(print|debugPrint|fatalError|precondition|preconditionFailure|assert|assertionFailure"
    r"|NSLog|os_log|logger\.\w+|log\.\w+|Logger\(|#Preview)\s*\(")
FORMAT_SPEC = re.compile(r"%(\d+\$)?[-+ #0]*\d*(\.\d+)?(ll|l|h|hh|q|z|t|j)?[@dDiuUxXoOfFeEgGcCsSpaA]")
PLURAL_TERNARY = re.compile(r"==\s*1\s*\?\s*\"")


class Report:
    def __init__(self):
        self.errors = []

    def err(self, where, message):
        self.errors.append(f"{where}: {message}")


# --- Swift lexer -----------------------------------------------------------

class Literal:
    __slots__ = ("path", "line", "text", "static", "line_text")

    def __init__(self, path, line, text, line_text):
        self.path, self.line, self.text, self.line_text = path, line, text, line_text
        self.static = re.sub(r"\x00+", "\x00", text)


def literals(path, source):
    """String literals of a Swift file: (line, text with each interpolation as \\x00).

    Handles comments, raw strings (#"..."#), multi-line strings and nested
    interpolations; good enough for this check, not a full Swift lexer.
    """
    lines = source.split("\n")
    out = []
    i, n, line = 0, len(source), 1

    def read_string(i, line, hashes):
        multi = source.startswith('"""', i)
        i += 3 if multi else 1
        start_line = line
        buf = []
        closing = ('"""' if multi else '"') + "#" * hashes
        escape = "\\" + "#" * hashes
        while i < n:
            if source.startswith(closing, i):
                i += len(closing)
                return i, line, start_line, "".join(buf)
            if source.startswith(escape, i):
                j = i + len(escape)
                if j < n and source[j] == "(":
                    depth, j = 1, j + 1
                    while j < n and depth:
                        c = source[j]
                        if c == '"':
                            h = 0
                            k = j - 1
                            while k >= 0 and source[k] == "#":
                                h += 1
                                k -= 1
                            j, line, inner_line, inner = read_string(j, line, h)
                            record(inner_line, inner, h, source.startswith('"""', j - 3 - h))
                            continue
                        if c == "(":
                            depth += 1
                        elif c == ")":
                            depth -= 1
                        elif c == "\n":
                            line += 1
                        j += 1
                    buf.append("\x00")
                    i = j
                    continue
                if j < n:
                    buf.append({"n": "\n", "t": "\t", "0": "\0"}.get(source[j], source[j]))
                    if source[j] == "\n":
                        line += 1
                    i = j + 1
                    continue
            c = source[i]
            if c == "\n":
                line += 1
                if not multi:
                    return i, line, start_line, "".join(buf)
            buf.append(c)
            i += 1
        return i, line, start_line, "".join(buf)

    def record(start, text, hashes, multi):
        if hashes:
            text = text.replace("\\", "")
        if multi:
            # Swift drops the first line break and the indentation of the
            # closing delimiter; drop them here too.
            text = textwrap.dedent(text.removeprefix("\n")).rstrip(" \n")
        out.append(Literal(path, start, text, lines[start - 1] if start - 1 < len(lines) else ""))

    while i < n:
        c = source[i]
        if source.startswith("//", i):
            j = source.find("\n", i)
            i = n if j < 0 else j
            continue
        if source.startswith("/*", i):
            depth, i = 1, i + 2
            while i < n and depth:
                if source.startswith("/*", i):
                    depth, i = depth + 1, i + 2
                elif source.startswith("*/", i):
                    depth, i = depth - 1, i + 2
                else:
                    if source[i] == "\n":
                        line += 1
                    i += 1
            continue
        if c == "\n":
            line += 1
            i += 1
            continue
        if c == "#" or c == '"':
            hashes, j = 0, i
            while j < n and source[j] == "#":
                hashes, j = hashes + 1, j + 1
            if j < n and source[j] == '"' and (hashes == 0 or c == "#"):
                multi = source.startswith('"""', j)
                i, line, start, text = read_string(j, line, hashes)
                record(start, text, hashes, multi)
                continue
            i = j if j > i else i + 1
            continue
        i += 1
    return out


def reads_like_text(static):
    """True for a literal a person would read; False for keys, symbols, paths."""
    text = static.replace("\x00", " ").strip()
    if not any(ch.isalpha() for ch in text):
        return False
    if re.match(r"^(https?|file|mailto|x-[\w-]+):", text):
        return False
    words = re.findall(r"[^\W\d_]{2,}", text)
    if not words:
        return False
    word = r"[^\W\d_](?:[^\W\d_]|[’'](?=[^\W\d_]))+"
    if re.search(word + r"[ \u00a0][^\W\d_]", text) or re.search(word + r"[.!?…]\s*$", text):
        # Two words in a row, or a word ending a sentence. A dotted key
        # ("chevron.right", "Library.json") has no space and no final stop.
        return not re.fullmatch(r"[\w.\-/]+", text)
    # One word: a capitalised word ("Delete", "Words…") reads as a label;
    # camelCase, snake_case, dotted names and lowercase tokens do not.
    return bool(re.fullmatch(r"[A-Z][a-z’']+(…|\.\.\.)?", text))


# --- Catalog ---------------------------------------------------------------

def placeholders(text):
    return sorted(re.sub(r"\d+\$", "", m.group(0)) for m in FORMAT_SPEC.finditer(text.replace("%%", "")))


def check_catalog(report, path, name):
    if not path.exists():
        report.err(name, "missing")
        return {}
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as e:
        report.err(name, f"not JSON: {e}")
        return {}
    if data.get("sourceLanguage") != "en":
        report.err(name, "sourceLanguage is not en")
    strings = data.get("strings", {})
    for key, entry in strings.items():
        where = f"{name}: {key!r}"
        if entry.get("extractionState") == "stale":
            report.err(where, "stale: no longer in the code; re-export and remove it")
        locs = entry.get("localizations", {})
        for lang in locs:
            if lang != "en":
                report.err(where, f"has a {lang} localization; the interface is English only")
        en = locs.get("en", {})
        units = []
        if "stringUnit" in en:
            units.append(en["stringUnit"].get("value", ""))
        for kind, forms in en.get("variations", {}).items():
            if kind == "plural":
                missing = [f for f in ("one", "other") if f not in forms]
                if missing:
                    report.err(where, f"plural without {', '.join(missing)}")
            for form in forms.values():
                units.append(form.get("stringUnit", {}).get("value", ""))
        for name, sub in en.get("substitutions", {}).items():
            forms = sub.get("variations", {}).get("plural", {})
            missing = [f for f in ("one", "other") if f not in forms]
            if missing:
                report.err(where, f"substitution {name!r}: plural without {', '.join(missing)}")
        if "substitutions" in en:
            continue  # "%#@name@" stands for an argument; Xcode checks these
        for value in units:
            if "variations" in en and FORMAT_SPEC.search(key) and not FORMAT_SPEC.search(value):
                continue  # a plural form may spell the number out ("one word")
            if placeholders(value) != placeholders(key) and "variations" not in en:
                report.err(where, f"value {value!r} has other placeholders than its key")
    return strings


# --- Extracted strings -----------------------------------------------------

def stringsdata_dir(root, build, config):
    base = root / build / "Build/Intermediates.noindex/Words.build" / f"{config}" / "Words.build/Objects-normal"
    dirs = sorted(base.glob("*")) if base.exists() else []
    return dirs[0] if dirs else None


def extracted(root, folder):
    """{(relative path, line): [keys]} and the set of all keys."""
    places, keys = {}, set()
    for f in sorted(folder.glob("*.stringsdata")):
        data = json.loads(f.read_text(encoding="utf-8"))
        source = Path(data.get("source", ""))
        if not source.is_absolute():
            source = root / source
        try:
            rel = source.resolve().relative_to(root.resolve()).as_posix()
        except ValueError:
            rel = source.as_posix()
        for table, entries in data.get("tables", {}).items():
            if table != "Localizable":
                continue
            for e in entries:
                keys.add(e["key"])
                line = e.get("location", {}).get("startingLine")
                places.setdefault((rel, line), []).append(e["key"])
    return places, keys


def key_static(key):
    return FORMAT_SPEC.sub("\x00", key.replace("%%", "%"))


# --- Exemptions and baseline ----------------------------------------------

def read_exempt(report, path):
    rules = []
    if not path.exists():
        return rules
    for n, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        pattern, _, reason = line.partition(" — ")
        if not reason.strip():
            report.err(f"{path.name}:{n}", "an exemption needs a reason: '<glob> — <reason>'")
            continue
        rules.append(pattern.strip())
    return rules


def debug_lines(source):
    """Line numbers inside `#if DEBUG` blocks: code that never ships."""
    out, stack = set(), []
    for n, line in enumerate(source.split("\n"), 1):
        t = line.strip()
        if t.startswith("#if"):
            stack.append(t == "#if DEBUG")
        elif t.startswith("#else") or t.startswith("#elseif"):
            if stack:
                stack[-1] = False
        elif t.startswith("#endif"):
            if stack:
                stack.pop()
        elif any(stack):
            out.add(n)
    return out


def exempt(rel, rules):
    return any(fnmatch.fnmatch(rel, r) for r in rules)


def baseline_line(lit):
    shown = lit.text.replace("\x00", "\\(…)").replace("\n", "\\n")
    return f"{lit.path}: {shown}"


def bridge_files(root):
    path = root / PBXPROJ
    if not path.exists():
        return set()
    text = path.read_text(encoding="utf-8")
    return set(re.findall(r"path = (Words/[^;]+\.swift); sourceTree = SOURCE_ROOT;", text))


# --- The check -------------------------------------------------------------

def run(root, folder, baseline_path, report):
    rules = read_exempt(report, root / EXEMPT)
    strings = check_catalog(report, root / CATALOG, "Localizable.xcstrings")
    plist = check_catalog(report, root / INFOPLIST_CATALOG, "InfoPlist.xcstrings")

    pbx = root / PBXPROJ
    if pbx.exists():
        for key in sorted(set(HUMAN_INFOPLIST.findall(pbx.read_text(encoding="utf-8")))):
            if key not in plist:
                report.err("InfoPlist.xcstrings", f"{key} is set in the project but not in the catalog")

    places, keys = {}, set()
    if folder is None:
        report.err("build", "no *.stringsdata; build Words with xcodebuild first")
    else:
        places, keys = extracted(root, folder)
        shipped = set()
        debug_cache = {}
        for (rel, line), ks in places.items():
            if rel not in debug_cache:
                f = root / rel
                debug_cache[rel] = debug_lines(f.read_text(encoding="utf-8")) if f.exists() else set()
            if line not in debug_cache[rel]:
                shipped.update(ks)
        keys = shipped
        for key in sorted(keys - set(strings)):
            report.err("Localizable.xcstrings", f"{key!r} is in the code but not in the catalog; re-export")
        for key in sorted(set(strings) - keys):
            report.err("Localizable.xcstrings", f"{key!r} is in the catalog but not in the code")

    bridge = bridge_files(root)
    violations = []
    for d in SOURCE_DIRS:
        base = root / d
        if not base.exists():
            continue
        for f in sorted(base.rglob("*.swift")):
            rel = f.relative_to(root).as_posix()
            source = f.read_text(encoding="utf-8")
            if rel in bridge:
                for n, l in enumerate(source.split("\n"), 1):
                    code = l.split("//", 1)[0]
                    if LOCALIZED_CALL.search(code):
                        report.err(f"{rel}:{n}", "words-bridge compiles this file and has no catalog; no localized calls here")
            if exempt(rel, rules):
                continue
            debug = debug_lines(source)
            for lit in literals(rel, source):
                if lit.line in debug:
                    continue
                m = MARKER.search(lit.line_text)
                if m:
                    if not m.group(1):
                        report.err(f"{rel}:{lit.line}", "'// not UI:' needs a reason")
                    continue
                if PLURAL_TERNARY.search(lit.line_text) and any(ch.isalpha() for ch in lit.text):
                    violations.append((lit, "hand-made plural; use a %lld key with plural variations"))
                    continue
                if not reads_like_text(lit.static):
                    continue
                if QUIET_CALL.search(lit.line_text):
                    continue
                # A literal without interpolation is its key as written: "90% suits"
                # holds no format, though "% s" would read as one.
                if any(key_static(k) == lit.static or ("\x00" not in lit.text and k == lit.text)
                       for k in places.get((rel, lit.line), [])):
                    continue
                violations.append((lit, "text outside the catalog"))

    known = []
    if baseline_path is not None and baseline_path.exists():
        known = [l for l in baseline_path.read_text(encoding="utf-8").splitlines() if l.strip() and not l.startswith("#")]
    remaining = list(known)
    matched = 0
    for lit, why in violations:
        line = baseline_line(lit)
        if line in remaining:
            remaining.remove(line)
            matched += 1
        else:
            report.err(f"{lit.path}:{lit.line}", f"{why}: {lit.text.replace(chr(0), '…')!r}")
    for line in remaining:
        report.err(baseline_path.name if baseline_path else "baseline", f"no longer a violation, remove: {line}")
    return matched, len(keys)


def write_baseline(root, folder, path):
    report = Report()
    rules = read_exempt(report, root / EXEMPT)
    places, _ = extracted(root, folder) if folder else ({}, set())
    lines = []
    for d in SOURCE_DIRS:
        for f in sorted((root / d).rglob("*.swift")):
            rel = f.relative_to(root).as_posix()
            if exempt(rel, rules):
                continue
            source = f.read_text(encoding="utf-8")
            debug = debug_lines(source)
            for lit in literals(rel, source):
                if lit.line in debug or MARKER.search(lit.line_text):
                    continue
                plural = PLURAL_TERNARY.search(lit.line_text) and any(ch.isalpha() for ch in lit.text)
                if not plural:
                    if not reads_like_text(lit.static) or QUIET_CALL.search(lit.line_text):
                        continue
                    if any(key_static(k) == lit.static for k in places.get((rel, lit.line), [])):
                        continue
                lines.append(baseline_line(lit))
    path.write_text("# Known violations of strings-check.py; the list only shrinks (stage 25a).\n"
                    + "\n".join(lines) + "\n", encoding="utf-8")
    print(f"wrote {len(lines)} lines to {path}")


def selftest(root):
    cases = sorted(p for p in (root / FIXTURES).iterdir() if p.is_dir())
    failed = 0
    for case in cases:
        expect = [l.strip() for l in (case / "expect.txt").read_text(encoding="utf-8").splitlines() if l.strip()]
        report = Report()
        baseline = case / "baseline.txt"
        run(case, case / "stringsdata", baseline if baseline.exists() else None, report)
        got = report.errors
        ok = (expect == ["ok"] and not got) or (
            expect != ["ok"] and len(got) == len(expect) and all(any(e in g for g in got) for e in expect))
        if not ok:
            failed += 1
            print(f"FAIL {case.name}\n  expected: {expect}\n  got: {got}", file=sys.stderr)
    print(f"selftest: {len(cases) - failed} of {len(cases)} cases pass")
    return 1 if failed else 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("command", nargs="?", choices=["check", "selftest", "write-baseline"], default="check")
    parser.add_argument("--build", default="build")
    parser.add_argument("--config", default="Debug")
    args = parser.parse_args()
    root = Path(__file__).resolve().parent.parent

    if args.command == "selftest":
        return selftest(root)
    folder = stringsdata_dir(root, args.build, args.config)
    if args.command == "write-baseline":
        write_baseline(root, folder, root / BASELINE)
        return 0
    report = Report()
    matched, keys = run(root, folder, root / BASELINE, report)
    if report.errors:
        print("\n".join(report.errors), file=sys.stderr)
        return 1
    tail = f", {matched} known violations in {BASELINE}" if matched else ""
    print(f"ok: {keys} keys in the catalog{tail}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
