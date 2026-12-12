#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .ai/tmp
swiftc PourPaint/Game/Models.swift PourPaint/Game/LevelGenerator.swift \
  PourPaint/Game/ProgressStore.swift PourPaint/Game/PaintEngine.swift \
  PourPaint/Game/Palette.swift PourPaint/Game/BlendPuzzles.swift \
  PourPaint/Game/LessonStore.swift \
  PourPaint/Game/Views/PourLayout.swift PourPaint/Game/Views/PourStream.swift \
  PourPaint/Game/DailyPuzzle.swift PourPaint/Game/CoinRules.swift \
  PourPaint/Game/Cosmetics.swift PourPaint/Game/RetentionStore.swift \
  PourPaint/Game/PackageC.swift \
  tests/EngineRegression.swift -o .ai/tmp/engine-regression
python3 -c 'import subprocess,sys; sys.exit(subprocess.run(sys.argv[1:],timeout=240).returncode)' .ai/tmp/engine-regression
python3 -c 'import subprocess,sys; sys.exit(subprocess.run([sys.argv[1]]+sys.argv[3:],timeout=240,stdout=open(sys.argv[2],"w")).returncode)' .ai/tmp/engine-regression .ai/tmp/levels-first.txt --fingerprint
python3 -c 'import subprocess,sys; sys.exit(subprocess.run([sys.argv[1]]+sys.argv[3:],timeout=240,stdout=open(sys.argv[2],"w")).returncode)' .ai/tmp/engine-regression .ai/tmp/levels-second.txt --fingerprint
diff -u .ai/tmp/levels-first.txt .ai/tmp/levels-second.txt
echo "PASS: target and rack fingerprints match across independent processes"
# STARS INVARIANT (Package A, MATCH 4): stars are earned only by playing.
# `.recordWin(` may be called only from PaintEngine.swift — no coin spend,
# chest, reward-track claim, shop action, daily completion, or endless win
# may grant stars. The definition in ProgressStore.swift has no leading dot.
# Comment lines are skipped so doc mentions of the call cannot trip this.
if grep -rn "\.recordWin(" PourPaint --include='*.swift' | grep -v "PaintEngine.swift" | grep -v ":[0-9]*: *//"; then
  echo "FAIL: stars granted outside PaintEngine"
  exit 1
fi
echo "PASS: stars are granted only by PaintEngine wins"
