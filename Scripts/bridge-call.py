#!/usr/bin/env python3
"""Talk to words-bridge by hand, the way the browser does.

  Scripts/bridge-call.py BRIDGE hello
  Scripts/bridge-call.py BRIDGE snapshot
  Scripts/bridge-call.py BRIDGE push PACK.wordspack [NAME]
  Scripts/bridge-call.py BRIDGE remove DECK TERM [LEARNING NATIVE]
  Scripts/bridge-call.py BRIDGE raw '{"v":2,"id":"x","op":"hello"}'

remove asks the app to take back a word the browser added; DECK is the full
path, "Severance › S01E03", and the languages are en and ru unless given.

BRIDGE is the path to Words.app/Contents/MacOS/words-bridge. WORDS_DATA_FOLDER
is passed on, so a library made up for the occasion can stand in for yours.
Prints the answer, and for snapshot only its size and counts.
"""
import base64, json, struct, subprocess, sys, uuid

bridge, op, *rest = sys.argv[1:]
if op == "raw":
    request = json.loads(rest[0])
else:
    request = {"v": 1, "id": str(uuid.uuid4()), "op": op}
    if op == "push":
        request["name"] = rest[1] if len(rest) > 1 else "manual"
        request["pack"] = base64.b64encode(open(rest[0], "rb").read()).decode()
    if op == "remove":
        deck, term, *codes = rest
        learning, native = codes if len(codes) == 2 else ("en", "ru")
        request["items"] = [{"learningCode": learning, "nativeCode": native, "deck": deck, "term": term}]
body = json.dumps(request).encode()
frame = struct.pack("=I", len(body)) + body
done = subprocess.run([bridge], input=frame, capture_output=True)
out = done.stdout
if len(out) < 4:
    sys.exit(f"no frame; stderr: {done.stderr.decode()}")
(size,) = struct.unpack("=I", out[:4])
assert len(out) == 4 + size, f"stdout is not exactly one frame ({len(out)} bytes, length says {size})"
reply = json.loads(out[4:])
if op == "snapshot" and reply.get("ok"):
    v = reply["value"]
    print(f"snapshot: {size} bytes, profiles={len(v['profiles'])} decks={len(v['decks'])} entries={len(v['entries'])}, changedAt={v['changedAt']}")
else:
    print(json.dumps(reply, ensure_ascii=False, indent=2))
