#!/bin/sh
# Puts tailscale-rs into ./tailscale-rs: its 0.7.1 release with
# patches/tailscale-rs.patch, which lets the watch carry its connections to
# Headscale and DERP over HTTPS, as watchOS lets apps open no sockets, and
# reach DERP servers behind a proxy by name. The patch is meant for upstream.
set -eu
VERSION=0.7.1
SHA256=e5ed53badbb9240161a5b4314f095776a2e7176ae84380c1849d2e86f28aa8a7

cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -fsSL -o "$tmp/tailscale-rs.tar.gz" "https://github.com/tailscale/tailscale-rs/archive/refs/tags/v$VERSION.tar.gz"
echo "$SHA256  $tmp/tailscale-rs.tar.gz" | shasum -a 256 -c - >/dev/null
tar -xzf "$tmp/tailscale-rs.tar.gz" -C "$tmp"
patch -s -d "$tmp/tailscale-rs-$VERSION" -p1 <patches/tailscale-rs.patch
rm -rf tailscale-rs
mv "$tmp/tailscale-rs-$VERSION" tailscale-rs
