#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
pack="${1:-$PWD/pack}"
bash build.sh
../德蕾琪娜3D.app/Contents/MacOS/Dereqina3D --self-test --pack "$pack"
python3 verification/test.py "$pack"
if [[ "${2:-}" == "--real" ]]; then python3 verification/test.py "$pack" --real; fi
python3 verification/pack-check.py
