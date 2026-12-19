#!/bin/sh
# Builds the Apple Watch's Rust core into Vendor: XenonWatch.xcframework, for
# the watch and its Simulator, and xenon_watch.swift, which calls it. Go
# can't build for watchOS. The Rust it needs is pinned in
# WatchCore/rust-toolchain.toml, a nightly, as watchOS has no prebuilt
# standard library and -Zbuild-std builds it.
set -eu
WATCHOS=10.0
DEVICES="arm64_32-apple-watchos aarch64-apple-watchos"
SIMULATOR=aarch64-apple-watchos-sim

cd "$(dirname "$0")/WatchCore"
./fetch-tailscale-rs.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export WATCHOS_DEPLOYMENT_TARGET=$WATCHOS
# aws-lc's assembly assumes 64-bit pointers, which arm64_32 doesn't have.
export CFLAGS_arm64_32_apple_watchos=-DOPENSSL_NO_ASM
# Panic messages carry source paths; this keeps the builder's home out of them.
export RUSTFLAGS="--remap-path-prefix=$HOME=~"

for target in $DEVICES $SIMULATOR; do
	cargo build --release --lib -Zbuild-std=std,panic_abort --target "$target"
done
lib() { echo "target/$1/release/libxenon_watch.a"; }

mkdir -p "$tmp/headers" ../Vendor
cargo run --release --features bindgen --bin uniffi-bindgen -- generate \
	--library "$(lib $SIMULATOR)" --language swift --out-dir "$tmp"
mv "$tmp/xenon_watchFFI.h" "$tmp/headers/"
mv "$tmp/xenon_watchFFI.modulemap" "$tmp/headers/module.modulemap"
lipo -create $(for target in $DEVICES; do lib "$target"; done) -output "$tmp/libxenon_watch.a"
rm -rf ../Vendor/XenonWatch.xcframework
xcodebuild -create-xcframework \
	-library "$tmp/libxenon_watch.a" -headers "$tmp/headers" \
	-library "$(lib $SIMULATOR)" -headers "$tmp/headers" \
	-output ../Vendor/XenonWatch.xcframework >/dev/null
cp "$tmp/xenon_watch.swift" ../Vendor/
