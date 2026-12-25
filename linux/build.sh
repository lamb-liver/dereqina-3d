#!/bin/sh
# Build 德蕾琪娜 3D 0.9.2 for Linux.
# Debian/Ubuntu: sudo apt install g++ pkg-config libgtk-3-dev libx11-dev zlib1g-dev libcurl4-openssl-dev libsecret-1-dev
set -e
cd "$(dirname "$0")"
CXX=${CXX:-g++}
FLAGS="-std=c++17 -O2 -Wall -Wextra -Wno-deprecated-declarations -Wno-unused-parameter -I../shared -I src"
SRC="../shared/pack.cpp ../shared/energy.cpp ../shared/draw.cpp ../shared/companion_rng.cpp ../shared/companion.cpp ../shared/companion_input.cpp ../shared/companion_life.cpp ../shared/companion_shell.cpp"
$CXX $FLAGS src/main.cpp $SRC -o dereqina-pet \
  $(pkg-config --cflags --libs gtk+-3.0 x11 zlib libcurl libsecret-1) -lm -lpthread
$CXX $FLAGS tests/host_tests.cpp $SRC -o tests/host_tests -lm -lpthread
echo "built ./dereqina-pet"
if [ "${RUN_TESTS:-1}" = 1 ]; then
  ./tests/host_tests ../macos/pack ../macos/Extras
  ./dereqina-pet --self-test --pack ../macos/pack --extras ../macos/Extras
fi
