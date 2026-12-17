<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/media/mark.svg">
  <img src=".github/media/mark-light.svg" width="96" alt="xenon">
</picture>

# xenon for Apple

**[xenon](https://github.com/heyxenon/heyxenon) on Mac, iPhone and Apple Watch.**

[![release](https://img.shields.io/github/v/release/heyxenon/xenon-apple?color=3366e6&label=release)](https://github.com/heyxenon/xenon-apple/releases)
[![licence: AGPL-3.0](https://img.shields.io/badge/licence-AGPL--3.0-3366e6)](LICENSE)

</div>

<br>

xenon on the Mac, iPhone and Apple Watch. On the Mac it reads the screen and acts through accessibility; it can even type on an iPhone as its Bluetooth keyboard. The watch carries its own network core, so you can ask from your wrist with the phone in another room.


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
| [`core/`](https://github.com/heyxenon/xenon-core) | xenon-core: the Go library, words, icons and look, as a submodule |

The look, icons, words, logo and font are generated from `core/common/` during the build and are gitignored.

## The xenon repositories

| Repository | What it is |
|---|---|
| [heyxenon](https://github.com/heyxenon/heyxenon) | start here: what xenon is, install, and links |
| [xenon-core](https://github.com/heyxenon/xenon-core) | the Go library every app runs, plus words, icons, look and local-model builds |
| [xenon-android](https://github.com/heyxenon/xenon-android) | Android phone, TV and Wear OS, in Kotlin and Compose |
| [xenon-apple](https://github.com/heyxenon/xenon-apple) | Mac, iPhone and Apple Watch, in Swift and SwiftUI |
| [xenon-desktop](https://github.com/heyxenon/xenon-desktop) | Windows and Linux, in C# and Avalonia |

## Contributing

Pull requests are welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md). To report a vulnerability, see [SECURITY.md](SECURITY.md). Everyone here follows the [code of conduct](CODE_OF_CONDUCT.md).

## Licence

Free software under the [GNU Affero General Public License v3.0](LICENSE). The software it builds on, and their licences, are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
