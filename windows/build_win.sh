#!/bin/sh
# 德蕾琪娜 3D 0.10.0 Windows x64：主機端測試 → 交叉編譯 → PE 相依檢查。
set -eu
cd "$(dirname "$0")"
PACK="${PACK:-../macos/pack}"
EXTRAS="${EXTRAS:-../macos/Extras}"
OUT="${OUT_DIR:-dist}"
CXX="${CXX_WIN:-x86_64-w64-mingw32-g++-posix}"
command -v "$CXX" >/dev/null 2>&1 || CXX=x86_64-w64-mingw32-g++
command -v "$CXX" >/dev/null 2>&1 || CXX=g++
WINDRES="${WINDRES:-x86_64-w64-mingw32-windres}"
command -v "$WINDRES" >/dev/null 2>&1 || WINDRES=windres
OBJDUMP="${OBJDUMP:-x86_64-w64-mingw32-objdump}"
command -v "$OBJDUMP" >/dev/null 2>&1 || OBJDUMP=objdump
mkdir -p "$OUT" tests
SRC="../shared/pack.cpp ../shared/energy.cpp ../shared/draw.cpp ../shared/companion_rng.cpp ../shared/companion.cpp ../shared/companion_pack.cpp ../shared/companion_prefs.cpp ../shared/companion_motion.cpp ../shared/companion_activity.cpp ../shared/companion_render.cpp ../shared/companion_hoyolab.cpp ../shared/companion_tick.cpp ../shared/companion_recovery.cpp ../shared/companion_input.cpp ../shared/companion_life.cpp ../shared/companion_shell.cpp"

echo "== 主機端測試"
g++ -std=c++17 -O2 -Wall -Wextra -I../shared -o tests/host_tests tests/host_tests.cpp $SRC -lm -lpthread
./tests/host_tests "$PACK" "$EXTRAS"

echo "== 資源檔"
"$WINDRES" -c 65001 -i res/DereqinaPet.rc -o "$OUT/DereqinaPet.res.o" -I res

echo "== 交叉編譯 DereqinaPet.exe"
"$CXX" -std=c++17 -O2 -Wall -Wextra -municode -mwindows -DNDEBUG -I../shared \
  -o "$OUT/DereqinaPet.exe" src/main_win.cpp src/win_globals.cpp src/win_host.cpp src/win_dialog.cpp src/win_menu.cpp src/win_input.cpp $SRC "$OUT/DereqinaPet.res.o" \
  -static -static-libgcc -static-libstdc++ -s \
  -ldwmapi -lshell32 -lcomdlg32 -lgdi32 -luser32 -lkernel32 -ladvapi32 -lole32 -lshcore -lwinhttp -lwinpthread
rm -f "$OUT/DereqinaPet.res.o"
rm -rf "$OUT/pack" "$OUT/Extras" "$OUT/Resources"
cp -a "$PACK" "$OUT/pack"
cp -a "$EXTRAS" "$OUT/Extras"
cp README.md "$OUT/README.md"
mkdir -p "$OUT/fonts"
cp ../macos/fonts/NaikaiFont-Regular.ttf ../macos/fonts/OFL.txt "$OUT/fonts/"
cp ../macos/NOTICE.txt "$OUT/NOTICE.txt"

echo "== PE 檢查"
file "$OUT/DereqinaPet.exe" || true
"$OBJDUMP" -p "$OUT/DereqinaPet.exe" | grep -i "DLL Name" | sort -u
if "$OBJDUMP" -p "$OUT/DereqinaPet.exe" | grep -i "DLL Name" | grep -Eiv "KERNEL32|USER32|GDI32|SHELL32|DWMAPI|ADVAPI32|COMDLG32|OLE32|SHCORE|WINHTTP|msvcrt|api-ms-win-crt" ; then
  echo "有非系統 DLL 相依！"; exit 1
fi
ls -l "$OUT/DereqinaPet.exe"
