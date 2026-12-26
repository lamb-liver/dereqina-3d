#!/bin/sh
# Compatibility entry for the existing macOS CI job.
set -eu
cd "$(dirname "$0")"
tests="$(mktemp -d)"
trap 'rm -rf "$tests"' EXIT
bash build.sh
app="../德蕾琪娜3D.app"
plutil -lint "$app/Contents/Info.plist"
codesign --verify --strict "$app"
python3 verification/pack-check.py
swiftc -O -parse-as-library -target arm64-apple-macos13.0 src/Safety.swift tests/safety_tests.swift -o "$tests"/dereqina-safety-tests
"$tests"/dereqina-safety-tests
swiftc -O -parse-as-library -target arm64-apple-macos13.0 src/Product.swift tests/product_tests.swift -o "$tests"/dereqina-product-tests
"$tests"/dereqina-product-tests
swiftc -O -parse-as-library -target arm64-apple-macos13.0 src/Polish.swift src/Rules.swift tests/polish_tests.swift -o "$tests"/dereqina-polish-tests
"$tests"/dereqina-polish-tests
swiftc -O -parse-as-library -target arm64-apple-macos13.0 src/Safety.swift src/HoYoLAB.swift tests/hoyolab_tests.swift -o "$tests"/dereqina-hoyolab-tests
"$tests"/dereqina-hoyolab-tests
swiftc -O -parse-as-library -target arm64-apple-macos13.0 src/Safety.swift src/HoYoLAB.swift src/Polish.swift src/PetRuntime.swift src/EnergySession.swift tests/session_tests.swift -o "$tests"/dereqina-session-tests
"$tests"/dereqina-session-tests
swiftc -parse -target arm64-apple-macos13.0 src/*.swift
mkdir -p build
ditto -c -k --sequesterRsrc --keepParent "$app" "build/Dereqina3D-macOS-arm64-0.10.1.zip"
