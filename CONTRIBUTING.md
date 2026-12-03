# Contributing to ScreenBox

Thanks for helping. ScreenBox is a small native Swift app with no Xcode
project: a shell script compiles `Sources/` into a universal `.app`.

## Build and run

You need macOS 13 or later and the Swift toolchain (Xcode or the Command Line
Tools: `xcode-select --install`).

```bash
git clone https://github.com/Orva-Studio/screenbox.git
cd screenbox
./build.sh
open build/ScreenBox.app
```

The first build downloads Sparkle (a pinned release, checked against its
checksum) into `build/`; later builds reuse it. Local builds are signed ad hoc,
which is all you need to run them.

Opening ScreenBox starts draw mode; `esc` leaves it, and the app stays in the
menu bar as a box icon, with no Dock icon or window. **⌃⌥⌘B** draws again. To run a fresh build, quit the old copy from
its menu first, then `open build/ScreenBox.app` again.

To start from default settings: `defaults delete local.screenbox`.

## Making a change

- Keep to the existing style: AppKit, no new dependencies, comments only where
  the *why* isn't obvious from the code.
- A new Swift file goes into `SOURCES` in `build.sh`.
- A new preference goes through `Sources/Prefs.swift` (see "Adding a
  preference" in the README).
- ScreenBox makes no network requests of its own apart from Sparkle's update
  check, and asks for no permissions. Changes that add telemetry, accounts or
  extra permissions won't be merged.
- If you change behaviour or a shortcut, update the README too.
- Check it by hand: build, draw with each tool you touched, and try it with
  click through on and with fade on and off.

## Submitting a pull request

1. Fork the repo and create a branch from `main` (`git checkout -b my-change`).
   Nothing is committed straight to `main`, including docs changes.
2. Commit with a short message saying what changed and why.
3. Push your branch and open a pull request against `main`. Say what you
   changed, how you tested it, and add a screenshot or short recording for
   anything visible.
4. `./build.sh` must succeed. A maintainer reviews it and merges it through
   the pull request.

## Reporting bugs and asking for features

Use the [issue templates](https://github.com/Orva-Studio/screenbox/issues/new/choose).
For a bug, include your macOS version, your Mac (Apple silicon or Intel), the
ScreenBox version from **About ScreenBox**, and the steps to reproduce it.

## Licence

By contributing you agree that your work is released under the
[MIT licence](LICENSE).
