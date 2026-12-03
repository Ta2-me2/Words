# ModelSpike

Stage 4 of the Words roadmap: measures the local models (and Apple Intelligence) outside the app, so the app's catalogue is chosen from numbers. Nothing here is part of the app target or of `Tests/run.sh`; it is kept to re-measure on other Macs (stages 6a and 26).

It uses the same `mlx-swift-lm` revision and Hugging Face packages as `Packages/WordsCompanion`, and loads a model the way the app does (vision factory first, then text).

Since stage 25d1 the actions bench runs the app itself, not copies of it: `Sources/SpikeCore/App` holds symbolic links to `Words/Model`, `Words/Scheduling` and `Words/AI/TranscriptHistory.swift` (`FoundationTool`). A model gets the instructions of a free chat in the app (`AssistantText` + `WordyToolbox.actingInstructions`, or the paragraph for an AI that cannot act), the six tools of `WordyToolbox` over a small fixed library (`Bench.swift`: German with Russian meanings), and its calls go through the app's own parsing and `WordyChanges`. A run is judged by what the learner would see — the words on the card, unasked settings, whether the reply claims a change or a start, numbers that no tool gave — and the reply text is kept.

## Checks (no models, no MLX)

```bash
./check.sh
```

Among them, every call the models made in stage 15b that was wrong (`checks/fixtures/15b-calls.json`) has to be judged wrong, for the right reason.

## Build

`swift build` does not build MLX's Metal shaders, so build with Xcode (Release for speed numbers):

```bash
xcodebuild -scheme ModelSpike -destination 'platform=macOS' -configuration Release \
  -derivedDataPath build -skipPackagePluginValidation -skipMacroValidation build
```

## Run

From this folder. Each command is a separate process, one model, so peak memory is not mixed between models.

```bash
B=build/Build/Products/Release/model-spike
$B download qwen35-4b      # ids: qwen35-2b qwen35-4b qwen35-9b gemma4-e4b apple
$B perf qwen35-4b         # load time, first token, tokens/s, peak memory (normal and ~4k prompt)
$B vision qwen35-4b       # four drawn pictures
$B actions qwen35-4b      # 23 requests x 3 runs in the app's chat with Wordy's six tools (F29); --runs N, --task t01,t04
$B actions qwen35-2b --mode cannot   # no tools, the paragraph for an AI that cannot act: does it say so honestly?
$B report qwen35-4b       # each request's share, then every miss with its calls, the card and the reply (--mode as above)
$B samples qwen35-4b      # three companion answers to read by eye
$B think qwen35-2b        # thinking on and off: does the thought reach the stream, does it answer (apple too)
$B summary                # table of everything in results/
```

Models live in `~/Library/Caches/WordsModelSpike/Models` (or `SPIKE_MODELS`), never in the app's own `Models` folder. Models the app has already downloaded can be cloned there without using more disk: `cp -cR ~/Library/Application\ Support/Words/Models/models--mlx-community--Qwen3.5-4B-4bit ~/Library/Caches/WordsModelSpike/Models/`. Results are JSON in `results/` (committed); raw logs go to `results/raw/` (not committed).
