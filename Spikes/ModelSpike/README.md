# ModelSpike

Stage 4 of the Words roadmap: measures the local models (and Apple Intelligence) outside the app, so the app's catalogue is chosen from numbers. Nothing here is part of the app target or of `Tests/run.sh`; it is kept to re-measure on other Macs (stages 6a and 26).

It uses the same `mlx-swift-lm` revision and Hugging Face packages as `Packages/WordsCompanion`, and loads a model the way the app does (vision factory first, then text).

## Checks (no models, no MLX)

```bash
./check.sh
```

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
$B actions qwen35-4b      # 17 requests x 3 runs against the six tools of Wordy (F29), simulated (--runs N)
$B samples qwen35-4b      # three companion answers to read by eye
$B summary                # table of everything in results/
```

Models live in `~/Library/Caches/WordsModelSpike/Models` (or `SPIKE_MODELS`), never in the app's own `Models` folder. Results are JSON in `results/` (committed); raw logs go to `results/raw/` (not committed).
