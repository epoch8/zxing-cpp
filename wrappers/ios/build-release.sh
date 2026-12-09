#!/bin/bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/../.." && pwd)
OUTPUT=${1:-"$SCRIPT_DIR/ZXing.xcframework"}
OPENCV=${OPENCV_IOS_XCFRAMEWORK:-"$SCRIPT_DIR/vendor/opencv2.xcframework"}
MINIMUM_IOS_VERSION=$(plutil -extract MinimumOSVersion raw "$REPO_ROOT/Info 2.plist")
STAGE=$(mktemp -d "${TMPDIR:-/tmp}/zxing-ios.XXXXXX")
trap 'rm -rf "$STAGE"' EXIT
export PATH="/Applications/CMake.app/Contents/bin:$PATH"

build_framework() {
    local sdk=$1 archs=$2 build_dir="$STAGE/$1"
    cmake -S "$REPO_ROOT" -B "$build_dir" -G "Unix Makefiles" \
        -DCMAKE_BUILD_TYPE=Release -DCMAKE_SYSTEM_NAME=iOS \
        -DCMAKE_OSX_SYSROOT="$(xcrun --sdk "$sdk" --show-sdk-path)" \
        -DCMAKE_OSX_ARCHITECTURES="$archs" -DCMAKE_OSX_DEPLOYMENT_TARGET="$MINIMUM_IOS_VERSION" \
        -DCMAKE_CXX_STANDARD=20 -DCMAKE_OBJCXX_STANDARD=20 \
        -DBUILD_SHARED_LIBS=ON -DBUILD_APPLE_FRAMEWORK=ON \
        -DBUILD_READERS=ON -DBUILD_WRITERS=ON \
        -DBUILD_UNIT_TESTS=OFF -DBUILD_BLACKBOX_TESTS=OFF -DBUILD_EXAMPLES=OFF \
        -DOPENCV_IOS_XCFRAMEWORK="$OPENCV"
    cmake --build "$build_dir" --target ZXing --parallel "${JOBS:-4}"
    local framework="$build_dir/core/ZXing.framework"
    mkdir -p "$framework/Modules"
    cp "$SCRIPT_DIR/Sources/Wrapper/framework.modulemap" "$framework/Modules/module.modulemap"
}

build_framework iphonesimulator 'arm64;x86_64'
build_framework iphoneos arm64
xcodebuild -create-xcframework \
    -framework "$STAGE/iphonesimulator/core/ZXing.framework" \
    -framework "$STAGE/iphoneos/core/ZXing.framework" \
    -output "$STAGE/ZXing.xcframework"

XCFRAMEWORK="$STAGE/ZXing.xcframework"
DEVICE_FRAMEWORK="$XCFRAMEWORK/ios-arm64/ZXing.framework"
SIMULATOR_FRAMEWORK="$XCFRAMEWORK/ios-arm64_x86_64-simulator/ZXing.framework"
cp "$REPO_ROOT/Info.plist" "$XCFRAMEWORK/Info.plist"
cp "$REPO_ROOT/Info 2.plist" "$DEVICE_FRAMEWORK/Info.plist"
cp "$REPO_ROOT/Info 3.plist" "$SIMULATOR_FRAMEWORK/Info.plist"

# The consumer signs the framework when embedding it. Replacing the plists
# invalidates any signatures added before packaging.
codesign --remove-signature "$DEVICE_FRAMEWORK" 2>/dev/null || true
codesign --remove-signature "$SIMULATOR_FRAMEWORK" 2>/dev/null || true

if [ -d "$OUTPUT" ]; then
    rsync -a --delete "$XCFRAMEWORK/" "$OUTPUT/"
else
    mkdir -p "$(dirname "$OUTPUT")"
    mv "$XCFRAMEWORK" "$OUTPUT"
fi
