<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/media/mark.svg">
  <img src=".github/media/mark-light.svg" width="96" alt="xenon">
</picture>

# xenon for Apple

**[xenon](https://github.com/heyxenon/heyxenon) on Mac, iPhone and Apple Watch.**

[![licence: AGPL-3.0](https://img.shields.io/badge/licence-AGPL--3.0-3366e6)](LICENSE)
[![openssf scorecard](https://img.shields.io/ossf-scorecard/github.com/heyxenon/xenon-apple)](https://scorecard.dev/viewer/?uri=github.com/heyxenon/xenon-apple)

</div>

<br>

On the Mac it reads the screen and acts through accessibility; it can even type on an iPhone as its Bluetooth keyboard. The watch carries its own network core, so you can ask from your wrist with the phone in another room.

## Get it

The signed, notarized Mac app is on the [releases page](https://github.com/heyxenon/xenon-apple/releases) and at [heyxenon.com/download](https://heyxenon.com/download/). It updates itself with Sparkle. iPhone and Apple Watch build from source for now.

## Build

```sh
git clone --recurse-submodules https://github.com/heyxenon/xenon-apple.git
```

`core/` is [xenon-core](https://github.com/heyxenon/xenon-core) as a submodule, pinned to the commit this app was built and tested with. After a pull, run `git submodule update` to follow it.

Needs a Mac with Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen), Go 1.27.3 or newer and gomobile. The apps target macOS 15, iOS 17 and watchOS 10.

```sh
core/libxenon/build.sh apple
(cd core/common/generate && go run .)
cd apple && xcodegen
```

Open `apple/Xenon.xcodeproj` and build `XenonMac` or `XenonPhone`. The watch app also needs its Rust core: `apple/build-watch-core.sh` (the nightly pinned in `apple/WatchCore/rust-toolchain.toml`, with `rust-src`).

## The code

| Folder | What it is |
|---|---|
| [`apple/Mac/`](apple/Mac), [`apple/Phone/`](apple/Phone) | the Mac and iPhone apps |
| [`apple/Shared/`](apple/Shared) | what they share: screens, chat, tools |
| [`apple/Watch/`](apple/Watch), [`apple/WatchCore/`](apple/WatchCore) | the watch app and its network core, in Rust |
| [`core/`](https://github.com/heyxenon/xenon-core) | the shared Go library, words, icons and look |

The look, icons, words, logo and font are generated from `core/common/` during the build. Edit them there.

Part of [xenon](https://github.com/heyxenon/heyxenon), with [core](https://github.com/heyxenon/xenon-core), [Android](https://github.com/heyxenon/xenon-android) and [desktop](https://github.com/heyxenon/xenon-desktop).

## Contributing

Pull requests are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md). Report vulnerabilities privately, as in [SECURITY.md](SECURITY.md).

## Licence

[AGPL-3.0](LICENSE). Third-party licences are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
