#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
pack="${1:-$PWD/pack}"
bash build.sh
../桌寵.app/Contents/MacOS/DesktopPet --self-test --pack "$pack"
python3 verification/test.py "$pack"
if [[ "${2:-}" == "--real" ]]; then python3 verification/test.py "$pack" --real; fi
python3 verification/pack-check.py
