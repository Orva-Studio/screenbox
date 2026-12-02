# Plan

Next improvements, in the order to build them. Each is its own PR, and any
new Swift file goes into `SOURCES` in `build.sh` in the PR that adds it.

## 1. Stable-named release download
Attach a copy of the DMG as `ScreenBox.dmg` alongside `ScreenBox-x.y.z.dmg` in
`.github/workflows/release.yml`, so
`https://github.com/Orva-Studio/screenbox/releases/latest/download/ScreenBox.dmg`
always works for the README and anywhere else a link has to outlive a
release. The Homebrew cask keeps the versioned zip URL, since it pins the
version and checksum.

- [ ] In the Publish release step (after "Notarize the DMG" has signed and
      stapled it), `cp "$DMG" ScreenBox.dmg` and pass it with `$DMG` and
      `$ZIP` to both the `gh release upload` and `gh release create` branches
- [ ] Upload `ScreenBox.dmg` to the current latest release by hand before
      changing any link, so the stable URL never 404s
- [ ] Then point README's manual-install link at the stable URL; the site's
      `/download` Worker route can redirect there without calling the
      GitHub API

## 2. Launch at login
A **Launch at Login** item in the menu bar menu, using `SMAppService.mainApp`
(macOS 13+, which is already the minimum). Replaces the README's "add it in
System Settings → Login Items" step.

- [ ] Tick the item only when `status == .enabled`; read the status each time
      the menu (or Settings) opens, since people can change it in System
      Settings without the app knowing
- [ ] `register()` / `unregister()` throw: catch, show the error, leave the
      tick as the real status
- [ ] On `.requiresApproval`, call `SMAppService.openSystemSettingsLoginItems()`
- [ ] Drop the manual step from the README and the site FAQ

## 3. First-run welcome
On first launch, show a small popover anchored to the menu bar icon: "ScreenBox
lives here. Press ⌃⌥⌘B to draw." Fixes "I opened it and nothing happened".

- [ ] `hasLaunchedBefore` key in `Prefs.swift`
- [ ] `NSPopover` from `statusItem.button`, dismissed on click or after the
      first ⌃⌥⌘B
- [ ] Offer **Launch at Login** in the same popover

## 4. Settings window
A small window opened from **Settings…** (⌘,) in the menu, holding what's in
the menu today plus the new options below. The menu keeps the quick toggles.

- [x] Tabs: General (fade, fade speed, keep normal cursor, toolbar),
      Drawing (colour, thickness, highlighter size, corner radius,
      spotlight size). Launch at login joins General with item 2, and
      Shortcuts arrives with item 5
- [x] Backed by `Prefs.swift`. `Prefs.onChange` is one closure that
      `AppDelegate` already owns, so turn it into a list of observers (or
      have `AppDelegate`'s closure also refresh Settings) rather than
      reassigning it. Controls update from prefs without writing back.
- [x] No Dock icon, so call `NSApp.activate(ignoringOtherApps: true)` (the
      macOS 13 API that `showShortcuts()` uses; `activate()` is 14+), then
      `makeKeyAndOrderFront`
- [x] Disabled in `validateMenuItem` while drawing, like About and Keyboard
      Shortcuts, since the `.screenSaver`-level overlay would cover it

## 5. Custom global shortcuts
Let people rebind the three global hotkeys (draw ⌃⌥⌘B, click through ⌃⌥⌘X,
fade ⌃⌥⌘F) in the Settings window's Shortcuts tab.

- [x] Recorder control that captures a key + modifiers, converting
      `NSEvent.ModifierFlags` to Carbon masks explicitly
- [x] Store key code + Carbon modifier mask per action in `Prefs.swift`
- [x] Split `registerHotKey()`: `InstallEventHandler` once at launch, and a
      separate function for the `RegisterEventHotKey` calls, so rebinding
      doesn't stack handlers
- [x] Rebind transactionally: reject a combo another action already uses,
      register the new one before unregistering the old, keep the old
      binding and report the clash if registration fails, save only on
      success
- [x] Menu titles and the Keyboard Shortcuts window build their labels from
      the current bindings (`Shortcuts.rows` is static today, and the window
      builds its labels once, so it needs a refresh). The README keeps
      documenting the defaults.
- [x] Stays Carbon, so still no Accessibility permission

## 6. Auto-update with Sparkle
Signed, notarized releases make this straightforward. Sparkle owns updates
for every install: the cask gets `auto_updates true`, so `brew upgrade`
skips ScreenBox unless run with `--greedy`, as it does for other
self-updating casks.

- [x] Fetch a pinned Sparkle 2 release in `build.sh` (verify its checksum;
      the repo otherwise has no dependencies) and link it with swiftc:
      `-F <dir> -framework Sparkle -Xlinker -rpath -Xlinker
      @executable_path/../Frameworks`. Keep the universal build and the
      ad-hoc local-build path working.
- [x] Copy `Sparkle.framework` into `Contents/Frameworks` and sign inside
      out with the Developer ID, hardened runtime and `--timestamp`,
      following the pinned version's signing docs: the XPC services
      (`Downloader.xpc` with `--preserve-metadata=entitlements`, or drop the
      XPC services, which an unsandboxed app doesn't need), `Autoupdate`,
      `Updater.app`, then the framework, then the app (no `--deep`)
- [x] Generate the EdDSA key once, back it up, store the private key as a
      GitHub secret and feed it to the tools through their file/stdin
      option (the default is the login Keychain, which CI can't reach).
      Never print it or regenerate it. `SUPublicEDKey` and `SUFeedURL` go
      in the Info.plist that `build.sh` writes.
- [x] Release workflow builds `appcast.xml` with `generate_appcast` (or
      `sign_update` plus a template) from the final zip holding the stapled
      app: `sparkle:version` is the app's `CFBundleVersion` (the commit
      count, which must keep increasing), the short version is the tag,
      minimum system 13.0, enclosure URL the versioned zip. Fail the release
      before publishing if signing fails.
- [x] Upload the zip and DMGs first and the appcast last. Versioned assets
      are immutable once published: a rerun reuses them rather than
      `--clobber`ing them, or the live feed's signature and the cask's
      checksum would stop matching. The site's Worker can proxy the appcast
      at `/appcast.xml`.
- [x] Start an `SPUStandardUpdaterController` on the main thread at launch
      and keep a reference to it; **Check for Updates…** menu item wired to
      it and validated by it, disabled while drawing
- [x] Leave `SUEnableAutomaticChecks` unset so Sparkle asks permission on
      second launch; the Settings checkbox binds to the updater's
      `automaticallyChecksForUpdates`, not a pref of our own
- [x] Gentle reminders, since a menu bar app's scheduled update alert can
      land behind other windows: badge the status item when an update is
      waiting
- [x] The first Sparkle release has to be installed by hand or with
      `brew upgrade`; older builds have no updater to fetch it
