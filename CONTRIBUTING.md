# Contributing

Build as in the [README](README.md#build), and build `XenonMac`, `XenonMacStore` and `XenonPhone` before a pull request. Before you push, run `swift format lint --strict -r apple`. If you changed `apple/WatchCore`, also run `cargo fmt --check` there, after `sh fetch-tailscale-rs.sh`. CI runs both, and checks that `XenonMacStore` never names Sparkle. Go tests live in [xenon-core](https://github.com/heyxenon/xenon-core).

## Branches and pull requests

- One feature or fix per pull request, on its own branch from `main`: `feature/<name>`, `fix/<name>` or `docs/<name>`.
- Fixes and review comments go into the same pull request, not a new one.
- Commit subjects are one line, in conventional form: `feat(update): xenon updates itself`, `fix: ...`, `docs: ...`.
- The pull request says what changed and why in a sentence or two, and one line on how you tested it.
- A change that needs a new [xenon-core](https://github.com/heyxenon/xenon-core) lands there first; the app's pull request then moves the `core` submodule to it.

## Code

- Plain code: small functions, plain control flow, names that say what a thing is.
- A comment says why, in one plain line. It does not narrate what the code does or its history.
- Every word the apps show lives in `common/words/en.json` in xenon-core. To translate, edit `common/words/<language>.json` (such as `es.json`, or a new file named by the language's tag) with the same keys, and send a pull request. A word left out shows in English. Generated files are gitignored in the apps. In xenon-core, `libxenon/internal/words/english.go` is generated but committed: after you change `en.json`, run `common/generate` and commit it too.
- Write "xenon" in lower case in the apps and in text.
- Add a test for logic of ours that nothing else checks. Skip tests of thin wrappers or of library behaviour.
- Prefer a maintained library to new code of your own.

By contributing you agree to follow the [code of conduct](https://github.com/heyxenon/.github/blob/main/CODE_OF_CONDUCT.md).

## Licence

By sending a pull request you agree that your contribution is licensed under the [AGPL-3.0](LICENSE), and you sign the [contributor licence agreement](https://github.com/heyxenon/heyxenon/blob/main/CLA.md) once in each repository, by a comment the CLA bot asks for. You keep your copyright.
