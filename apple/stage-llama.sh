#!/bin/sh
# Puts what the iPhone's local models need into Vendor: the llama.cpp release
# that Kronk pins, built with Metal, and libffi built for iOS (Apple doesn't
# ship it there). The Mac downloads its own.
set -eu
LLAMA=b12283
LLAMA_SHA256=f2d6f62462057c1d1a87770273896d33174848ad9b72a3b8959de56ca3e0b094
LIBFFI=3.8.1
LIBFFI_SHA256=81e879c094cc5ec3186c48510c6385ac6b3e866192e8bc71a35245703757ee40
IOS=17.0

cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
rm -rf Vendor/llama.xcframework Vendor/libffi.xcframework
mkdir -p Vendor "$tmp/sim"

curl -fsSL -o "$tmp/llama.zip" "https://github.com/ggml-org/llama.cpp/releases/download/$LLAMA/llama-$LLAMA-xcframework.zip"
echo "$LLAMA_SHA256  $tmp/llama.zip" | shasum -a 256 -c -
unzip -q "$tmp/llama.zip" -d "$tmp"
llama=$tmp/build-apple/llama.xcframework/ios-arm64/llama.framework
# llama.cpp publishes no Simulator build; on Apple silicon its iPhone one runs
# there once marked for the Simulator.
cp -R "$llama" "$tmp/sim/"
xcrun vtool -set-build-version iossim "$IOS" "$IOS" -replace -output "$tmp/sim/llama.framework/llama" "$llama/llama"
codesign -fs - "$tmp/sim/llama.framework"
xcodebuild -create-xcframework -framework "$llama" -framework "$tmp/sim/llama.framework" -output Vendor/llama.xcframework >/dev/null

curl -fsSL -o "$tmp/libffi.tar.gz" "https://github.com/libffi/libffi/releases/download/v$LIBFFI/libffi-$LIBFFI.tar.gz"
echo "$LIBFFI_SHA256  $tmp/libffi.tar.gz" | shasum -a 256 -c -
tar -xzf "$tmp/libffi.tar.gz" -C "$tmp"

# ffi sdk target platform builds libffi as a framework, the only way App Store
# apps load a dynamic library.
ffi() {
	sdk=$1 target=$2 platform=$3
	cc="xcrun --sdk $sdk clang -target $target"
	src=$tmp/libffi-$sdk fw=$tmp/$sdk/libffi.framework
	cp -R "$tmp/libffi-$LIBFFI" "$src"
	(cd "$src" && ./configure -q --host=aarch64-apple-darwin --prefix="$src/out" CC="$cc" --disable-shared --disable-docs && make -s install) >/dev/null
	mkdir -p "$fw"
	$cc -dynamiclib -Wl,-all_load "$src/out/lib/libffi.a" -install_name @rpath/libffi.framework/libffi -o "$fw/libffi"
	cat >"$fw/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>libffi</string>
<key>CFBundleIdentifier</key><string>dev.xenon.libffi</string>
<key>CFBundleName</key><string>libffi</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>$LIBFFI</string>
<key>CFBundleVersion</key><string>$LIBFFI</string>
<key>CFBundleSupportedPlatforms</key><array><string>$platform</string></array>
<key>MinimumOSVersion</key><string>$IOS</string>
</dict></plist>
EOF
}
ffi iphoneos "arm64-apple-ios$IOS" iPhoneOS
ffi iphonesimulator "arm64-apple-ios$IOS-simulator" iPhoneSimulator
xcodebuild -create-xcframework -framework "$tmp/iphoneos/libffi.framework" -framework "$tmp/iphonesimulator/libffi.framework" -output Vendor/libffi.xcframework >/dev/null
