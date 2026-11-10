# WordySpike

Stages 8a and 8b of the Words roadmap: Wordy as one picture of its body with the eyes and all motion drawn by code. The brief is [`docs/WORDY.md`](../../docs/WORDY.md). Nothing here is part of the app target or of `Tests/run.sh`; stage 9a moves the states into `Model` and the view into the app.

## Preview

```bash
./preview.sh                     # a window: every state, 300/120/40/20 pt, light and dark, Reduce Motion
./preview.sh --snapshot DIR      # contact sheets instead (preview-light.png, preview-dark.png)
```

```bash
./check.sh                       # every change of state, frame by frame: no jerks
```

`check.sh` plays all 56 changes of state (at three moments each) at 60 fps and fails if any frame-to-frame jump is bigger than either state makes on its own plus the planned easing of the pose. It also replays the first version, which eased the breathing rhythm between states, and expects it to fail: easing the period of `sin(clock / period)` spins the phase round many times in a fraction of a second, and Wordy shook up and down on every change. Now each state's motion is worked out with its own fixed rhythm and the results are mixed (`Motion.between`).

`WordyPreview.swift` holds the eye geometry (`Geometry`), the pose of each state (`WordyState.pose`) and the motion on top of it (`Motion.at`: breathing, blinks, the wander of the eyes, the hop, the nod, talking).

## The body

```bash
./make-body.sh
```

Cuts `docs/wordy/master_without_eyes.png` out of its green background into `docs/wordy/wordy-body.png` (cropped to the body plus 6 px, transparent, green spill removed) and prints where the eyes are on `docs/wordy/master.png`, as fractions of the body's box. If the body picture is ever remade, run it again and copy the numbers into `Geometry`.

## Where the master frame came from

```bash
./render-reference.sh
```

Renders the intro companion from the app's own sources into `docs/wordy/ref-rest.png` and `ref-rest-green.png` — the reference the master frame was drawn from in ChatGPT. Each picture is one frame of the live companion (Reduce Motion cannot be forced from outside), so a frame caught mid-blink is fixed by running it again.
