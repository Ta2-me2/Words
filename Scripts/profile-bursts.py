#!/usr/bin/env python3
"""Where the main thread was busy in a Time Profiler trace (stage 25c).

    python3 -I Scripts/profile-bursts.py TRACE.trace [--gap MS] [--min MS] [--top N]
        [--at SECONDS] [--app BINARY|all] [--under FRAME]

Exports the trace's time-profile table, keeps the samples of the main thread
of the profiled process, and splits them into bursts wherever the thread was
idle for longer than --gap (default 5 ms): a burst is time the main thread
never came back to the run loop, which the learner waits through — a screen
opening, a click, a key. For each burst longer than --min (default 30 ms; the
target is 100 ms for a click and 500 ms for a screen) it prints when it
started, how long it lasted, how many ms of samples it holds, and the heaviest
frames of the app (inclusive), so a burst can be matched to the action that
caused it. --at picks the one burst nearest a moment, --app all lists every
binary's frames, and --under keeps only what a given frame called.

Samples taken while the main thread answered an accessibility query (a
screenshot by an automation tool walks the window's elements) are counted
apart and left out of the bursts: a learner does not cause them.
"""
import argparse, collections, os, subprocess, sys, tempfile
import xml.etree.ElementTree as ET

parser = argparse.ArgumentParser()
parser.add_argument("trace")
parser.add_argument("--gap", type=float, default=5)
parser.add_argument("--min", type=float, default=30)
parser.add_argument("--top", type=int, default=12)
parser.add_argument("--app", default="Words", help="binary whose frames are listed; 'all' lists every binary's")
parser.add_argument("--under", help="count only frames called (directly or not) by this one")
parser.add_argument("--at", type=float, help="only the burst starting nearest this time (seconds)")
args = parser.parse_args()

with tempfile.TemporaryDirectory() as tmp:
    out = os.path.join(tmp, "profile.xml")
    with open(out, "wb") as handle:
        subprocess.run(["xcrun", "xctrace", "export", "--input", args.trace, "--xpath",
                        '/trace-toc/run[@number="1"]/data/table[@schema="time-profile"]'],
                       stdout=handle, check=True)

    # The export names each value once and refers back to it by id afterwards.
    known = {}
    samples = []  # (time ns, weight ns, frames [(name, binary)], is_ax)

    def resolve(element):
        ref = element.get("ref")
        return known[ref] if ref is not None else element

    def remember(element):
        if element.get("id") is not None:
            known[element.get("id")] = element
        for child in element:
            remember(child)

    binary_of = {}
    for _, row in ET.iterparse(out, events=("end",)):
        if row.tag != "row":
            continue
        remember(row)
        cells = {child.tag: resolve(child) for child in row}
        thread = cells.get("thread")
        if thread is None or not thread.get("fmt", "").startswith("Main Thread"):
            row.clear()
            continue
        stack = cells.get("tagged-backtrace") or cells.get("backtrace")
        frames = []
        if stack is not None:
            stack = resolve(stack)
            for frame in stack.iter("frame"):
                frame = resolve(frame)
                binary = frame.find("binary")
                if binary is not None:
                    binary = resolve(binary)
                    binary_of[frame.get("id")] = binary.get("name")
                frames.append((frame.get("name", "?"), binary_of.get(frame.get("id"), "")))
        names = {name for name, _ in frames}
        is_ax = any(n in names for n in ("_AXXMIGCopyAttributeValue", "_AXXMIGCopyMultipleAttributeValues",
                                         "_AXXMIGPerformAction", "_AXXMIGSetAttributeValue",
                                         "_AXXMIGCopyParameterizedAttributeValue", "_AXXMIGCopyAttributeNames"))
        idle = frames and frames[0][0] in ("mach_msg2_trap", "__semwait_signal", "__psynch_cvwait", "kevent_id")
        if not idle:
            samples.append((int(cells["sample-time"].text), int(resolve(cells["weight"]).text), frames, is_ax))
        row.clear()

samples.sort(key=lambda s: s[0])
ax_ms = sum(s[1] for s in samples if s[3]) / 1e6
work = [s for s in samples if not s[3]]
print(f"main thread: {sum(s[1] for s in work) / 1e6:.0f} ms of samples, plus {ax_ms:.0f} ms answering accessibility queries")

bursts, current = [], []
for sample in work:
    if current and sample[0] - current[-1][0] > args.gap * 1e6:
        bursts.append(current)
        current = []
    current.append(sample)
if current:
    bursts.append(current)

if args.at is not None:
    bursts = [min(bursts, key=lambda b: abs(b[0][0] / 1e9 - args.at))]
for burst in bursts:
    span = (burst[-1][0] - burst[0][0]) / 1e6
    busy = sum(s[1] for s in burst) / 1e6
    if busy < args.min:
        continue
    print(f"\n== at {burst[0][0] / 1e9:8.3f} s  span {span:6.0f} ms  busy {busy:6.0f} ms")
    inclusive = collections.Counter()
    for _, weight, frames, _ in burst:
        if args.under:
            depth = next((i for i, (name, _) in enumerate(frames) if name == args.under), None)
            if depth is None:
                continue
            frames = frames[:depth]
        for name in {name for name, binary in frames if args.app == "all" or binary == args.app}:
            inclusive[name] += weight
    leaf = collections.Counter()
    for _, weight, frames, _ in burst:
        if frames:
            leaf[f"{frames[0][0]} [{frames[0][1]}]"] += weight
    for name, weight in inclusive.most_common(args.top):
        print(f"   {weight / 1e6:6.0f} ms  {name[:150]}")
    print("   leaves: " + "; ".join(f"{n[:60]} {w / 1e6:.0f}" for n, w in leaf.most_common(4)))
