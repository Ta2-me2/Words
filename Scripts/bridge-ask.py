#!/usr/bin/env python3
"""Talk to words-bridge about the AI, the way the browser would.

  Scripts/bridge-ask.py [--app PATH] ask  "TEXT" [--system S] [--task explain] [--max N] [--no-stream]
  Scripts/bridge-ask.py [--app PATH] chat "TEXT" --learning en --native ru [--chat-id UUID]
  Scripts/bridge-ask.py [--app PATH] status
  Scripts/bridge-ask.py [--app PATH] hello
  Scripts/bridge-ask.py [--app PATH] snapshot [--cursor N]
  Scripts/bridge-ask.py [--app PATH] settings
  Scripts/bridge-ask.py [--app PATH] memory

Prints each piece of the answer as it arrives, then the time to the first piece
and the last frame as JSON. `ask` and `chat` start Words without a window when
it is not running; `status`, `hello`, `snapshot`, `settings` and `memory` never do. WORDS_DATA_FOLDER is passed on
to the broker, and from it to a Words it starts, so a throwaway library works.
Run it as `python3 -I Scripts/bridge-ask.py ...`.
"""
import json
import os
import struct
import subprocess
import sys
import time
import uuid

here = os.path.dirname(os.path.abspath(__file__))
args = sys.argv[1:]


def option(name, default=None, flag=False):
    if name in args:
        i = args.index(name)
        if flag:
            del args[i]
            return True
        value = args[i + 1]
        del args[i:i + 2]
        return value
    return False if flag else default


app = option("--app", os.path.join(here, "..", "build/Build/Products/Debug/Words.app"))
system = option("--system", "You are a helpful tutor.")
task = option("--task", "explain")
max_tokens = int(option("--max", "300"))
no_stream = option("--no-stream", flag=True)
learning = option("--learning", "en")
native = option("--native", "ru")
chat_id = option("--chat-id", str(uuid.uuid4()))

if not args:
    sys.exit(__doc__)
command, rest = args[0], args[1:]
bridge = os.path.join(os.path.abspath(app), "Contents/MacOS/words-bridge")
if not os.access(bridge, os.X_OK):
    sys.exit(f"no bridge at {bridge}: build the app first (xcodebuild line in CLAUDE.md)")

proc = subprocess.Popen([bridge], stdin=subprocess.PIPE, stdout=subprocess.PIPE)


def send(request):
    body = json.dumps(request).encode()
    proc.stdin.write(struct.pack("=I", len(body)) + body)
    proc.stdin.flush()


def frames():
    while True:
        head = proc.stdout.read(4)
        if len(head) < 4:
            return
        (size,) = struct.unpack("=I", head)
        yield json.loads(proc.stdout.read(size))


def run(request):
    send(request)
    started = time.monotonic()
    first = None
    last = None
    for frame in frames():
        piece = frame.get("chunk", frame.get("reset"))
        if piece is not None:
            if first is None:
                first = time.monotonic() - started
            print(("\n[reset] " if "reset" in frame else "") + piece, end="", flush=True)
        if "ok" in frame:
            last = frame
            break
    if first is not None:
        print()
        print(f"first piece after {first:.2f} s", file=sys.stderr)
    print(json.dumps(last, ensure_ascii=False, indent=2))
    return 0 if last and last.get("ok") else 1


rid = str(uuid.uuid4())
if command in ("ask", "chat"):
    if not rest:
        sys.exit("what should I ask?")
    request = {"v": 1, "id": rid, "op": "ai.ask", "task": "chat" if command == "chat" else task,
               "system": system, "text": rest[0], "maxTokens": max_tokens, "stream": not no_stream}
    if command == "chat":
        request["chat"] = {"chatID": chat_id, "turns": [], "learningCode": learning, "nativeCode": native}
    code = run(request)
elif command == "status":
    code = run({"v": 1, "id": rid, "op": "ai.status"})
elif command == "hello":
    code = run({"v": 1, "id": rid, "op": "hello"})
elif command == "snapshot":
    request = {"v": 1, "id": rid, "op": "snapshot"}
    cursor = option("--cursor")
    if cursor is not None:
        request["cursor"] = cursor
    code = run(request)
elif command == "settings":
    code = run({"v": 1, "id": rid, "op": "settings.get"})
elif command == "memory":
    code = run({"v": 1, "id": rid, "op": "memory.read"})
else:
    sys.exit(__doc__)
proc.stdin.close()
proc.wait(timeout=5)
sys.exit(code)
