<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/media/header-dark.svg">
  <img src=".github/media/header-light.svg" width="720" alt="xenon for Mac, iPhone, iPad and Apple Watch">
</picture>

# xenon for Apple

**[xenon](https://github.com/heyxenon/heyxenon) on Mac, iPhone, iPad and Apple Watch.**

[![checks](https://github.com/heyxenon/xenon-apple/actions/workflows/checks.yml/badge.svg)](https://github.com/heyxenon/xenon-apple/actions/workflows/checks.yml)
[![licence: AGPL-3.0](https://img.shields.io/badge/licence-AGPL--3.0-3366e6)](LICENSE)
[![openssf scorecard](https://img.shields.io/ossf-scorecard/github.com/heyxenon/xenon-apple)](https://scorecard.dev/viewer/?uri=github.com/heyxenon/xenon-apple)
[![openssf best practices](https://www.bestpractices.dev/projects/18392/badge)](https://www.bestpractices.dev/projects/18392)

</div>

This is the xenon app for Apple devices: the Mac, the iPhone and iPad, and the Apple Watch. New to xenon? Start with the [overview](https://github.com/heyxenon/heyxenon).

Android, Linux and Windows have their own repos, which the [overview](https://github.com/heyxenon/heyxenon) links. The shared library, its Go tests and xenon's server (including xenon-relay, which the Apple Watch uses) are in [xenon-core](https://github.com/heyxenon/xenon-core).

## What it does here

- **On a Mac**, xenon uses your apps the way you would: it reads the screen, clicks, types and handles app windows. It runs commands and Shortcuts, locks the screen, controls media, and can be your iPhone's Bluetooth keyboard. xenon stays in the menu bar when you close its window, because your other devices reach the Mac only while it runs. The menu shows who is watching or controlling the Mac, with a Stop button for each.
- **On an iPhone**, you chat and talk with xenon, and it handles your calendar, reminders, contacts, location and Shortcuts. iOS doesn't let any app act on other apps, so another device of yours, such as your Mac, acts as the iPhone's Bluetooth keyboard and taps for xenon. An iPad runs the iPhone app, so this page should hold for it too, but it hasn't been tried on one yet.
- **On an Apple Watch**, you ask by voice or text, and another device answers and does the work.

## Get it

| Device | Needs | How | App Store build |
|---|---|---|---|
| Mac | macOS 15 | direct download from [releases](https://github.com/heyxenon/xenon-apple/releases); updates itself | coming |
| iPhone, iPad | iOS 17 | [build from source](#build) | coming |
| Apple Watch | watchOS 10 | installs with the iPhone app | coming, with the iPhone app |

Or pick your devices at [heyxenon.com/download](https://heyxenon.com/download/). There's no iPhone download yet, so for now you build it yourself.

Every file on a release page has a `.sigstore.json` signature beside it. [How to check it](https://github.com/heyxenon/heyxenon/blob/main/docs/RELEASING.md#verify-a-download).

This is version 0.2.1, an early release: some parts aren't tried on a real device yet, as listed [below](#why-some-things-are-limited).

A Mac or iPhone joins your network when you sign in. The Apple Watch runs its own small xenon, so it joins on its own: it shows a short join code, and you type it on a device that's already in.

The **App Store build** is coming. The main difference: it doesn't read or tap the screen of the device it's installed on. On an iPhone, you can still show that screen to your other devices. The Mac App Store build doesn't show the Mac's screen. Either way, it still works on your other devices as usual ([what changes](https://github.com/heyxenon/heyxenon/blob/main/docs/platforms.md#store-builds-coming)).

The App Store build is in this repo ([how to build it](#the-store-build)), but it isn't released yet.

## What works here

✓ works · S needs a setup or permission from you first · F only while xenon is open · B needs another device of yours · ✗ the OS doesn't allow it · ⊘ left out of store builds · — not built yet (not an OS limit) · ? not confirmed yet

Which permission each S needs is in [permissions](https://github.com/heyxenon/heyxenon/blob/main/docs/platforms.md#permissions).

| Feature | Mac | iPhone | iPhone, App Store (coming) | Apple Watch |
|---|:-:|:-:|:-:|:-:|
| Your other devices can act on it | ✓ | ✓ | ✓ | ✗¹ |
| Type to ask | ✓ | ✓ | ✓ | B² |
| Quick-ask panel | ✓²¹ | — | — | — |
| Talk | S³ | S | S | B |
| "Hey xenon" | S³ | F | F | — |
| Answer only my voice | ✓³ | ✓ | ✓ | —⁴ |
| Natural voice | ✓³ | — | — | — |
| "Talk to xenon" in Siri | — | ✓ | ✓ | — |
| Model on this device | ✓³ | ✓⁵ | ✓⁵ | — |
| Another device answers | ✓ | ✓ | ✓ | B |
| Use another device's model, or lend this one | ?²⁵ | ?²⁵ | ?²⁵ | — |
| Use apps | S⁶ | B⁷ | B⁸ | ✗ |
| Won't tap on permission or password prompts | ✓²² | — | — | — |
| Open an app | S⁹ | B⁷ | B⁸ | ✗ |
| App windows | S⁹ | — | — | — |
| Run commands | ✓ | — | — | — |
| Shortcuts | ✓¹⁰ | ✓¹¹ | ⊘ | — |
| Lock the screen | S⁹ | ✗ | ✗ | — |
| Media | S¹² | — | — | — |
| Calendar and reminders | — | S¹³ | S¹³ | — |
| Contacts | — | S | S | — |
| Where am I | — | S | S¹⁴ | — |
| Vibrate | — | F | F | — |
| Show this screen | S¹⁵ | S¹⁶ | S¹⁶ | ✗ |
| See a screen | ✓ | ✓²³ | ✓²³ | — |
| Take control | ✓ | ✓¹⁷ | ✓¹⁷ | — |
| Be controlled by your other devices | S⁹ | B⁷ | B⁸ | ✗ |
| Be a Bluetooth keyboard | S | ✗ | ✗ | ✗ |
| Ring an iPhone's doorbell | ?²⁴ | — | — | — |
| Hear the doorbell | — | ?²⁴ | ?²⁴ | — |
| Read and answer notifications | ✗ | ✗ | ✗ | — |
| Plugins | ✓ | F¹⁸ | F²⁶ | — |
| Place triggers | S | S | S²⁷ | — |
| Send files | ✓ | ✓¹⁹ | ✓¹⁹ | — |
| Starts with the device | S²⁰ | ✗ | ✗ | ✗ |

1. The Apple Watch can't run xenon-core, so it has no tools. You only ask from it, by voice or text.
2. One question at a time, sent to the answering device. The watch keeps no chats.
3. Macs with Apple silicon. Not built for Intel Macs.
4. xenon doesn't learn your voice on a watch. When you talk through a watch, the answering device answers anyone.
5. Small models only. On older iPhones, such as the SE, it runs on the processor rather than the graphics chip, so it's slower. The 2B model doesn't fit on an iPhone with 3 GB of memory.
6. Accessibility and Screen Recording.
7. Only through another device acting as the iPhone's Bluetooth keyboard.
8. Same as note 7, and the iPhone's own xenon never does it. The App Store build shows how to pair the keyboard but skips the AssistiveTouch step. Whether taps work without it isn't confirmed yet.
9. Accessibility.
10. xenon asks you first.
11. The iPhone switches to the Shortcuts app. xenon asks you first.
12. Accessibility. The Mac can't pause.
13. xenon asks you before it adds an event or reminder.
14. Only while xenon is in use.
15. Screen Recording, once.
16. iOS asks each time: you tap Start Sharing. A Bluetooth keyboard can tap it for you.
17. One finger.
18. Only while xenon is open, or when a place trigger wakes it. A plugin started only by time runs on another device instead ([why](https://github.com/heyxenon/heyxenon/blob/main/docs/platforms.md#plugins)).
19. Only files in xenon's own folder, which you see in the Files app.
20. Turn on "Open at login".
21. ⌥⇧Space, which you can change, opens a panel over any app, on every Space. The panel stays out of screen captures.
22. Taps and keys are refused while a permission, password or Touch ID prompt is on screen, or while System Settings shows xenon's own pane. Those are for you.
23. On iPhone the picture can keep playing in a small window over other apps.
24. Not tried on a real device yet.
25. Coming in the next release.
26. As note 18, and a plugin turns on only on this iPhone, after xenon shows you its code or prompt, its tools and its triggers.
27. xenon asks for Location "always" only when a place trigger needs it.

Every device side by side, and every permission: [what works where](https://github.com/heyxenon/heyxenon/blob/main/docs/platforms.md).

## Why some things are limited

- **iOS doesn't let any app act on other apps.** A Bluetooth keyboard is the only way in: your Mac or an Android phone, paired once in the iPhone's Bluetooth settings, with AssistiveTouch (the iPhone setting that lets a mouse tap the screen) turned on. A Linux computer is written to do it too, but it hasn't been tried on a real device yet. Windows can't ([why](https://github.com/heyxenon/heyxenon/blob/main/docs/platforms.md#why-some-devices-can-do-less)).
- **iOS pauses xenon when it isn't on screen.** So the iPhone is reachable only while xenon is open, or after a **doorbell** wakes it: a Bluetooth signal a nearby device of yours sends. The keyboard then opens xenon. A locked iPhone can't be opened; the details are in [reaching an iPhone](https://github.com/heyxenon/heyxenon/blob/main/docs/platforms.md#reaching-an-iphone).
- **The iPhone sees only its own folder** of files, and iOS asks each time before it shows the iPhone's screen.
- **The Apple Watch can't run xenon-core**, the shared library, so it runs a smaller xenon of its own. It reaches your network through xenon's server. It has no tools and no voice of its own, and keeps no chats.
- **Not yet tried on a real device:** an iPad, the Apple Watch app, and the doorbell waking an iPhone.
- **The App Store build (coming)** doesn't run Shortcuts, asks for Location "always" only when a place trigger needs it, and doesn't show the AssistiveTouch step. It never reads or taps the iPhone's screen itself.
- **The Mac App Store build (coming)** never reads, clicks or types on that Mac, and doesn't show its screen. It has no Bluetooth keyboard or doorbell, the App Store updates it, and it reads files only in folders you choose.

## How it works inside

The app does what only the OS can: the screen, Accessibility, screen capture and Bluetooth. Everything else, from your network to chats, tools, plugins, voice and the model calls, is [xenon-core](https://github.com/heyxenon/xenon-core), the shared library, built into the Mac and iPhone apps. How the parts fit together across devices is in [architecture](https://github.com/heyxenon/heyxenon/blob/main/docs/architecture.md).

## Build

```sh
git clone --recurse-submodules https://github.com/heyxenon/xenon-apple.git
```

`core/` is [xenon-core](https://github.com/heyxenon/xenon-core), pinned to the commit this app was built and tested with. After a pull, run `git submodule update`.

You'll need a Mac with Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen), Go 1.27.4 or newer, gomobile and CMake, and [rustup](https://rustup.rs) for the watch app. The middle step writes the app's text, icons and look as Swift; those files aren't in git.

```sh
core/libxenon/build.sh apple
(cd core/common/generate && go run .)
cd apple && xcodegen
```

Open `apple/Xenon.xcodeproj` and build `XenonMac` or `XenonPhone`. To run it on an iPhone, sign it with your own Apple developer team. The watch app also needs its Rust core: run `apple/build-watch-core.sh`, with the Rust toolchain pinned in `apple/WatchCore/rust-toolchain.toml`. The App Store build has its own steps, [below](#the-store-build).

## The store build

The App Store build uses xenon-core's store library. Build the full one first, since the store apps use the llama and hearing frameworks it puts in `apple/Vendor`:

```sh
core/libxenon/build.sh apple
core/libxenon/build.sh apple-store
(cd core/common/generate && go run .)
cd apple && xcodegen
```

Build `XenonPhone` in the `Store` configuration for the iPhone and the Apple Watch, and `XenonMacStore` for the Mac. The Mac store app has no updater; the App Store updates it.

## The code

| Folder | What it is |
|---|---|
| [`apple/Mac/`](apple/Mac), [`apple/Phone/`](apple/Phone) | the Mac and iPhone apps |
| [`apple/Shared/`](apple/Shared) | what they share: screens, chat, tools |
| [`apple/Broadcast/`](apple/Broadcast), [`apple/Screen/`](apple/Screen) | the iPhone's screen broadcast, for show this screen, and the video encoder the Mac and iPhone share |
| [`apple/Watch/`](apple/Watch), [`apple/WatchCore/`](apple/WatchCore) | the watch app and its own smaller core, written in Rust |
| [`core/`](https://github.com/heyxenon/xenon-core) | xenon-core: the shared library, and the app's text, icons and look |

The app's text, icons and look are written in from `core/common/` during the build, so that's where you change them.

## Contributing

Pull requests are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md). Build both `XenonMac` and `XenonPhone` before you open one. Report a bug or an idea in this repo's [issues](https://github.com/heyxenon/xenon-apple/issues/new/choose); a problem that isn't only about Apple devices goes to the [xenon tracker](https://github.com/heyxenon/heyxenon/issues/new/choose). Please report vulnerabilities privately, as in [SECURITY.md](SECURITY.md).

## Licence

Copyright (C) 2026 Gokul Adethya and Indresh P.

[AGPL-3.0](LICENSE). Third-party licences are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
