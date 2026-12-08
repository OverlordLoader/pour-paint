#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .ai/tmp
swiftc PourPaint/Game/Models.swift PourPaint/Game/LevelGenerator.swift \
  PourPaint/Game/ProgressStore.swift PourPaint/Game/PaintEngine.swift \
  tests/EngineRegression.swift -o .ai/tmp/engine-regression
.ai/tmp/engine-regression
.ai/tmp/engine-regression --fingerprint > .ai/tmp/levels-first.txt
.ai/tmp/engine-regression --fingerprint > .ai/tmp/levels-second.txt
diff -u .ai/tmp/levels-first.txt .ai/tmp/levels-second.txt
echo "PASS: target and rack fingerprints match across independent processes"
