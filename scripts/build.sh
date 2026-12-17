#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="$ROOT/build"
DIST="$ROOT/dist"
DOBBY="$ROOT/third_party/Dobby"

mkdir -p "$BUILD" "$DIST"

if [[ ! -f "$DOBBY/CMakeLists.txt" ]]; then
  echo "third_party/Dobby is missing. Run: git submodule update --init --recursive" >&2
  exit 1
fi

echo "== geometry tests =="
HOST_CXX="${HOST_CXX:-clang++}"
"$HOST_CXX" -std=c++17 -Wall -Wextra -Werror \
  -I "$ROOT/src" "$ROOT/tests/geometry_test.cpp" \
  -o "$BUILD/geometry_test"
"$BUILD/geometry_test"

echo "== Dobby (iOS arm64 static) =="
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
IOS_CC="$(xcrun --sdk iphoneos --find clang)"
IOS_CXX="$(xcrun --sdk iphoneos --find clang++)"
cmake -S "$DOBBY" -B "$BUILD/dobby" \
  -DCMAKE_SYSTEM_NAME=iOS \
  -DCMAKE_SYSTEM_PROCESSOR=arm64 \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_OSX_SYSROOT="$SDK" \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 \
  -DCMAKE_C_COMPILER="$IOS_CC" \
  -DCMAKE_CXX_COMPILER="$IOS_CXX" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
  -DDOBBY_DEBUG=OFF
cmake --build "$BUILD/dobby" --target dobby_static --parallel 4

DOBBY_LIB="$BUILD/dobby/libdobby.a"
if [[ ! -f "$DOBBY_LIB" ]]; then
  echo "Dobby static library not found at $DOBBY_LIB" >&2
  exit 1
fi

echo "== BlockmanMenu.dylib =="
"$IOS_CXX" -target arm64-apple-ios15.0 -isysroot "$SDK" \
  -std=c++17 -fobjc-arc -O2 -fvisibility=hidden \
  -Wall -Wextra -Wno-unused-parameter -Wno-deprecated-declarations \
  -I "$ROOT/src" -I "$DOBBY/include" \
  "$ROOT/src/BlockmanMenu.mm" \
  "$ROOT/src/BKClient.mm" \
  "$ROOT/src/BKOverlay.mm" \
  "$DOBBY_LIB" \
  -dynamiclib \
  -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics \
  -framework Security \
  -Wl,-install_name,@rpath/BlockmanMenu.dylib \
  -o "$DIST/BlockmanMenu.dylib"

codesign --force --sign - "$DIST/BlockmanMenu.dylib"
file "$DIST/BlockmanMenu.dylib"
shasum -a 256 "$DIST/BlockmanMenu.dylib" | tee "$DIST/BlockmanMenu.dylib.sha256"
echo "Built $DIST/BlockmanMenu.dylib"
