#!/bin/bash
# Live X11 smoke test on a private Xvfb display (+ xfwm4 if available). Only kills PIDs it starts.
cd "$(dirname "$0")/.."
DISP=${DISP:-:57}
OUT=${OUT:-/tmp/dereqina-smoke}; rm -rf "$OUT"; mkdir -p "$OUT/cfg" "$OUT/run"
export XDG_CONFIG_HOME="$OUT/cfg" XDG_RUNTIME_DIR="$OUT/run"
COMP=${COMP:-false}
Xvfb $DISP -screen 0 1920x1080x24 +extension Composite -nolisten tcp >/dev/null 2>&1 & XV=$!
sleep 1.5
export DISPLAY=$DISP
WM=""
if command -v xfwm4 >/dev/null; then xfwm4 --compositor=$( [ "$COMP" = true ] && echo on || echo off ) --sm-client-disable >/dev/null 2>&1 & WM=$!; sleep 2; fi
./dereqina-pet --verify "$OUT/audit.log" --verify-seconds 44 --quit-after 45 >"$OUT/pet.out" 2>"$OUT/pet.err" & PET=$!
sleep 4
python3 -c "from PIL import ImageGrab; ImageGrab.grab(xdisplay='$DISP').save('$OUT/shot_walk.png')"
PW=$(xwininfo -root -tree | grep '德蕾琪娜 3D' | grep -v '工具列' | grep -v '提示' | head -1 | awk '{print $1}')
echo "pet window: $PW" > "$OUT/report.txt"
xwininfo -id "$PW" | grep -E 'Absolute|Width|Height|Map State|Override' >> "$OUT/report.txt"
# click-through probe: transparent corner vs body
read X Y < <(xwininfo -id "$PW" | awk '/Absolute upper-left X/{x=$4}/Absolute upper-left Y/{y=$4}END{print x, y}')
C=$(./tests/xprobe $((X+3)) $((Y+3))); echo "corner probe (transparent) input window=$C (pet=$PW) passthrough=$([ "$((C))" != "$((PW))" ] && echo yes || echo no)" >> "$OUT/report.txt"
read X Y < <(xwininfo -id "$PW" | awk '/Absolute upper-left X/{x=$4}/Absolute upper-left Y/{y=$4}END{print x, y}')
FOUND=0
for dy in 60 70 80 90 100 110 120; do for dx in 62 66 70 74 78; do
  C=$(./tests/xprobe $((X+dx)) $((Y+dy)))
  if [ "$((C))" = "$((PW))" ]; then FOUND=1; break 2; fi
done; done
echo "body probe hit pet=$FOUND" >> "$OUT/report.txt"
./tests/xprobe 1900 300 >/dev/null
sleep 1
./tests/fakewin editor "Text Editor" 0 300 520 1000 420 13 > "$OUT/fake1.out" & F1=$!
sleep 14
echo "T_game_start $(date +%s.%N)" >> "$OUT/report.txt"
./tests/fakewin ZenlessZoneZero.exe "絕區零" 1 0 0 0 0 6 > "$OUT/fake2.out" & F2=$!
sleep 3
python3 -c "from PIL import ImageGrab; ImageGrab.grab(xdisplay='$DISP').save('$OUT/shot_game.png')"
wait $F2
echo "T_game_end $(date +%s.%N)" >> "$OUT/report.txt"
sleep 4
./tests/fakewin mpv "movie.mkv - mpv" 1 0 0 0 0 4 > "$OUT/fake3.out" & F3=$!
wait $F3
sleep 4
python3 -c "from PIL import ImageGrab; ImageGrab.grab(xdisplay='$DISP').save('$OUT/shot_end.png')"
wait $PET; echo "pet exit code $?" >> "$OUT/report.txt"
[ -n "$WM" ] && kill $WM 2>/dev/null
kill $XV 2>/dev/null
wait 2>/dev/null
echo done >> "$OUT/report.txt"
