# Plan

Next improvements, in the order to build them. Each is its own PR.

## 1. Stable-named release download
Attach a copy of the DMG as `ScreenBox.dmg` alongside `ScreenBox-x.y.z.dmg` in
`.github/workflows/release.yml`, so
`https://github.com/Orva-Studio/screenbox/releases/latest/download/ScreenBox.dmg`
always works for the README and anywhere else a link has to outlive a
release. The Homebrew cask keeps the versioned zip URL, since it pins the
version and checksum.

- [ ] In the Publish release step (after "Notarize the DMG" has signed and
      stapled it), `cp "$DMG" ScreenBox.dmg` and upload both
- [ ] Point README's manual-install link at the stable URL; the site's
      `/download` Worker route can then redirect there without calling the
      GitHub API

## 2. Launch at login
A **Launch at Login** item in the menu bar menu, using `SMAppService.mainApp`
(macOS 13+, which is already the minimum). Replaces the README's "add it in
System Settings → Login Items" step.

- [ ] Menu item ticked from `SMAppService.mainApp.status`, toggles
      `register()` / `unregister()`
- [ ] Handle `.requiresApproval` by opening Login Items settings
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

- [ ] Tabs: General (launch at login, fade speed, keep normal cursor),
      Drawing (colours, thickness, highlighter size, corner radius),
      Shortcuts (item 5)
- [ ] Backed by `Prefs.swift`, so the menu and overlay stay in sync through
      the existing `onChange`
- [ ] ScreenBox has no Dock icon, so call `NSApp.activate()` before showing
      the window or it opens behind the frontmost app

## 5. Custom global shortcuts
Let people rebind the three global hotkeys (draw ⌃⌥⌘B, click through ⌃⌥⌘X,
fade ⌃⌥⌘F) in the Settings window's Shortcuts tab.

- [ ] Recorder control that captures a key + modifiers
- [ ] Store key code + Carbon modifier mask per action in `Prefs.swift`
- [ ] Re-register with `UnregisterEventHotKey` / `RegisterEventHotKey` on
      change; report a clash when registration fails
- [ ] Menu titles, Keyboard Shortcuts window and README read the live binding
- [ ] Stays Carbon, so still no Accessibility permission

## 6. Auto-update with Sparkle
Signed, notarized releases make this straightforward. Homebrew installs keep
updating through `brew upgrade`.

- [ ] Fetch a pinned Sparkle 2 release in `build.sh` (verify its checksum;
      the repo otherwise has no dependencies) and link it with swiftc:
      `-F <dir> -framework Sparkle -Xlinker -rpath -Xlinker
      @executable_path/../Frameworks`
- [ ] Copy `Sparkle.framework` into `Contents/Frameworks` and sign inside
      out with the Developer ID and hardened runtime: the XPC services,
      `Autoupdate`, `Updater.app`, then the framework, then the app (no
      `--deep`)
- [ ] Generate an EdDSA key; `SUPublicEDKey` and `SUFeedURL` in the
      Info.plist that `build.sh` writes, private key as a GitHub secret
- [ ] Release workflow runs Sparkle's `sign_update` on the notarized zip and
      uploads `appcast.xml` as a release asset. The signature only exists in
      CI, so the site's Worker proxies that file at `/appcast.xml` rather
      than building it.
- [ ] **Check for Updates…** menu item; automatic checks on by default,
      switchable in Settings
- [ ] Sparkle's own update-permission prompt on second launch, not first
