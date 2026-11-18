#!/bin/zsh
# Recreates the large library and Anki deck stage 25c profiles on:
#   <folder>/Library.json   20 000 + 300 words, 30 decks, 100 000+ answers
#   <folder>-anki.apkg      an Anki deck of 50 000 notes in nested decks
# <folder> defaults to build/big-library. Open the library with
#   WORDS_DATA_FOLDER="$PWD/build/big-library" open build-release/Build/Products/Release/Words.app
# The learner's own library is never touched: the folder is replaced as a whole.
set -e
cd "$(dirname "$0")/.."

FOLDER=${1:-build/big-library}
case "$FOLDER" in
  "$HOME/Library/Application Support/Words"*) echo "refusing to write into the real library folder" >&2; exit 2 ;;
esac

BUILD=$(mktemp -d "${TMPDIR:-/tmp}/words-big-library.XXXXXX")
trap 'rm -rf "$BUILD"' EXIT

swiftc -swift-version 6 -default-isolation MainActor -O -parse-as-library \
  Words/Model/*.swift Words/Scheduling/*.swift Scripts/BigLibrary.swift \
  -o "$BUILD/big-library"

rm -rf "$FOLDER"
"$BUILD/big-library" "$FOLDER"

python3 -I - "$FOLDER-anki.apkg" <<'ANKI'
"""50 000 notes of a vocabulary note type in a deck three levels deep, with a
recording on every tenth note and a hundred notes the library already has."""
import json, os, sqlite3, sys, tempfile, zipfile

target = sys.argv[1]
with tempfile.TemporaryDirectory() as tmp:
    path = os.path.join(tmp, "collection.anki21")
    db = sqlite3.connect(path)
    db.executescript("""
        create table col (id integer primary key, crt integer, mod integer, scm integer, ver integer,
            dty integer, usn integer, ls integer, conf text, models text, decks text, dconf text, tags text);
        create table notes (id integer primary key, guid text, mid integer, mod integer, usn integer,
            tags text, flds text, sfld integer, csum integer, flags integer, data text);
        create table cards (id integer primary key, nid integer, did integer, ord integer, mod integer,
            usn integer, type integer, queue integer, due integer, ivl integer, factor integer, reps integer,
            lapses integer, left integer, odue integer, odid integer, flags integer, data text);
        create table revlog (id integer primary key, cid integer, usn integer, ease integer, ivl integer,
            lastIvl integer, factor integer, time integer, type integer);
    """)
    fields = ["German", "English", "Example", "Example translation", "Audio"]
    models = {"31": {
        "id": 31, "name": "Vocabulary", "type": 0, "sortf": 0, "css": ".card {}",
        "flds": [{"name": f, "ord": i} for i, f in enumerate(fields)],
        "tmpls": [{"name": "Card 1", "ord": 0,
                   "qfmt": "{{German}} {{Audio}}", "afmt": "{{FrontSide}}<hr id=answer>{{English}} <i>{{Example}}</i>"}],
    }}
    decks = {"1": {"id": 1, "name": "Default"}}
    leaves = []
    for course in range(5):
        decks[str(100 + course)] = {"id": 100 + course, "name": f"Course {course}"}
        for chapter in range(10):
            did = 1000 + course * 10 + chapter
            decks[str(did)] = {"id": did, "name": f"Course {course}::Chapter {chapter}"}
            leaves.append(did)
    db.execute("insert into col values (1, 0, 0, 0, 11, 0, 0, 0, '{}', ?, ?, '{}', '{}')",
               (json.dumps(models), json.dumps(decks)))
    media, stored = {}, []
    sound = b"ID3\x03\x00\x00\x00\x00\x00\x00" + bytes((i * 7) % 251 for i in range(2000))
    for index in range(50_000):
        # The first hundred are words the library already has: duplicates.
        word = f"Wort{index}" if index < 100 else f"Ankiwort{index}"
        audio = ""
        if index % 10 == 0:
            name = f"a{index}.mp3"
            media[str(len(stored))] = name
            stored.append((str(len(stored)), sound))
            audio = f"[sound:{name}]"
        flds = [f"der {word}" if index % 3 == 0 else word, f"anki word {index}",
                f"Ein Satz mit {word}." if index % 2 == 0 else "", f"A sentence with {word}." if index % 2 == 0 else "", audio]
        nid = 10_000 + index
        db.execute("insert into notes values (?, ?, 31, 0, 0, '', ?, '', 0, 0, '')", (nid, f"g{index}", "\x1f".join(flds)))
        db.execute("insert into cards values (?, ?, ?, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, '')",
                   (nid, nid, leaves[index % len(leaves)]))
    db.commit()
    db.close()
    with zipfile.ZipFile(target, "w") as archive:
        archive.writestr(zipfile.ZipInfo("meta"), b"\x08\x02")
        archive.write(path, "collection.anki21", compress_type=zipfile.ZIP_DEFLATED)
        archive.writestr("media", json.dumps(media), compress_type=zipfile.ZIP_DEFLATED)
        for name, data in stored:
            archive.writestr(zipfile.ZipInfo(name), data)
print("wrote", target, os.path.getsize(target) // 1_000_000, "MB: 50000 notes,", len(stored), "recordings")
ANKI
