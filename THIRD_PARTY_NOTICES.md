# Third-party notices

The Go library, words, icons, font and local-model builds come from [xenon-core](https://github.com/heyxenon/xenon-core); its [THIRD_PARTY_NOTICES.md](https://github.com/heyxenon/xenon-core/blob/main/THIRD_PARTY_NOTICES.md) lists their licences.

## Apple (Swift packages)

| Package | Licence |
|---|---|
| Valet | Apache-2.0 |
| swift-subprocess | Apache-2.0 |
| KeyboardShortcuts | MIT |
| Sparkle (Mac) | MIT, with the licences of its bundled code in its repository |

## Rust crates (Apple Watch core)

`apple/WatchCore/Cargo.lock` pins the exact crates and versions. Most are `MIT OR Apache-2.0` or `MIT`; the rest are BSD, ISC, Unicode-3.0, Zlib, 0BSD or Unlicense. These are MPL-2.0, whose terms apply to those files only:

- `uniffi`, `uniffi_bindgen`, `uniffi_core`, `uniffi_internal_macros`, `uniffi_macros`, `uniffi_meta`, `uniffi_pipeline`, `uniffi_udl` (0.31.2)
- `dyn-eq`

## Built with the watch core

| What | Where it comes from | Licence |
|---|---|---|
| tailscale-rs 0.7.1 | fetched by `apple/WatchCore/fetch-tailscale-rs.sh`, plus `patches/tailscale-rs.patch` | BSD-3-Clause |
