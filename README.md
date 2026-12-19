<!-- v0.1.0 is a prerelease, so /releases/latest/ 404s; switch the links to /releases/latest/ after the first full release. -->
<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/media/header-dark.svg">
  <img src=".github/media/header-light.svg" width="720" alt="xenon for Mac, iPhone and Apple Watch">
</picture>

# xenon for Apple

**[xenon](https://github.com/heyxenon/heyxenon) on Mac, iPhone and Apple Watch.**

[![licence: AGPL-3.0](https://img.shields.io/badge/licence-AGPL--3.0-3366e6)](LICENSE)
[![openssf scorecard](https://img.shields.io/ossf-scorecard/github.com/heyxenon/xenon-apple)](https://scorecard.dev/viewer/?uri=github.com/heyxenon/xenon-apple)
[![openssf best practices](https://www.bestpractices.dev/projects/18392/badge)](https://www.bestpractices.dev/projects/18392)

</div>

On the Mac, xenon reads the screen and acts through accessibility, runs commands and Shortcuts, and can act as a Bluetooth keyboard for an iPhone. On the iPhone it answers chats, listens for "Hey xenon", handles reminders, calendar, contacts, Shortcuts and files, runs plugins and broadcasts its screen. iOS lets no app control other apps, so another device does that as the iPhone's paired Bluetooth keyboard. The watch carries its own network core, so you can ask from your wrist with the phone in another room.

## What it runs on

| Device | Needs | Get it |
|---|---|---|
| Mac | macOS 15 | [xenon-mac.dmg](https://github.com/heyxenon/xenon-apple/releases/download/v0.1.0/xenon-mac.dmg), signed and notarized; updates itself with Sparkle |

From v0.2.0 on, every download has a `.sigstore.json` signature beside it, made by this repository's `sign-release` workflow. To check one: `cosign verify-blob <file> --bundle <file>.sigstore.json --certificate-oidc-issuer https://token.actions.githubusercontent.com --certificate-identity https://github.com/heyxenon/xenon-apple/.github/workflows/sign-release.yml@refs/heads/main` ([more](https://github.com/heyxenon/heyxenon/blob/main/docs/RELEASING.md#verify-a-download)).

| iPhone | iOS 17 | build from source, with your own Apple developer team |
| Apple Watch | watchOS 10 | build from source, with your own Apple developer team |

There is no App Store or TestFlight listing yet. All builds are on the [releases page](https://github.com/heyxenon/xenon-apple/releases) and at [heyxenon.com/download](https://heyxenon.com/download/).

## Build

```sh
git clone --recurse-submodules https://github.com/heyxenon/xenon-apple.git
```

`core/` is [xenon-core](https://github.com/heyxenon/xenon-core) as a submodule, pinned to the commit this app was built and tested with. After a pull, run `git submodule update` to follow it.

Needs a Mac with Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen), Go 1.27.3 or newer and gomobile.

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
| [`apple/Broadcast/`](apple/Broadcast), [`apple/Screen/`](apple/Screen) | the iPhone's screen broadcast extension and its encoder |
| [`apple/Watch/`](apple/Watch), [`apple/WatchCore/`](apple/WatchCore) | the watch app and its network core, in Rust, since Go can't build for watchOS |
| [`core/`](https://github.com/heyxenon/xenon-core) | the shared Go library, words, icons and look |

The look, icons, words, logo and font are generated from `core/common/` during the build. Edit them there.

## Contributing

Pull requests are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md). Build both `XenonMac` and `XenonPhone` before one. Report vulnerabilities privately, as in [SECURITY.md](https://github.com/heyxenon/.github/blob/main/SECURITY.md).

## Licence

Copyright (C) 2026 Gokul Adethya and Indresh P.

[AGPL-3.0](LICENSE). Third-party licences are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Additional permission under GNU AGPL version 3 section 7: the copyright holders also allow you to distribute this program, or a work based on it, through an app store whose terms add restrictions the AGPL would otherwise forbid (for example, limits on devices or copy protection), as long as you still offer the Corresponding Source under the AGPL. This permission covers only the code we own; third-party code keeps its own licence.
