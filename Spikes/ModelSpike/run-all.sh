#!/bin/zsh
# Runs every measurement, one model and one command per process.
cd "$(dirname "$0")"
B=build/Build/Products/Release/model-spike
for m in qwen35-2b gemma4-e4b qwen35-4b qwen35-9b; do
  for c in perf vision actions samples; do
    $B $c $m > results/raw/$m-$c.log 2>&1 || echo "$m $c failed" >> results/raw/failures.log
  done
done
for c in perf vision actions samples; do
  $B $c apple > results/raw/apple-$c.log 2>&1 || echo "apple $c failed" >> results/raw/failures.log
done
echo done > results/raw/all-done
