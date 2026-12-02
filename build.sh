#!/bin/bash
# Builds ScreenBox.app into ./build/
#
# The version comes from the latest git tag (`v1.2.0` -> `1.2.0`), so tagging a
# release is the only thing that changes it. Set VERSION= to override.
set -euo pipefail

cd "$(dirname "$0")"
APP="build/ScreenBox.app"

# Marketing version: the tag without its leading v. Untagged builds are marked
# as such rather than borrowing a release number they aren't.
if [ -z "${VERSION:-}" ]; then
  if TAG=$(git describe --tags --abbrev=0 2>/dev/null); then
    VERSION="${TAG#v}"
    git describe --tags --exact-match >/dev/null 2>&1 || VERSION="$VERSION-dev"
  else
    VERSION="0.0.0-dev"
  fi
fi

# Build number: commit count, which only ever goes up. Falls back to 1 outside
# a checkout (a source tarball, say).
BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 1)

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# The icon is checked in prebuilt: iconutil needs a whole .iconset directory,
# and regenerating it on every build would only ever produce the same file.
cp design/ScreenBox.icns "$APP/Contents/Resources/ScreenBox.icns"

# Sparkle, for updates: a pinned release, checked against its published
# checksum, cached under build/ so only the first build fetches it.
SPARKLE_VERSION=2.10.1
SPARKLE_SHA256=1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27
SPARKLE="build/Sparkle-$SPARKLE_VERSION"
if [ ! -d "$SPARKLE/Sparkle.framework" ]; then
  TMP=$(mktemp -d)
  trap 'rm -rf "$TMP"' EXIT
  curl -fsSL -o "$TMP/sparkle.tar.xz" \
    "https://github.com/sparkle-project/Sparkle/releases/download/$SPARKLE_VERSION/Sparkle-$SPARKLE_VERSION.tar.xz"
  echo "$SPARKLE_SHA256  $TMP/sparkle.tar.xz" | shasum -a 256 -c --quiet -
  mkdir "$TMP/x"
  tar -xJf "$TMP/sparkle.tar.xz" -C "$TMP/x"
  rm -rf "$SPARKLE"
  mv "$TMP/x" "$SPARKLE"
fi

# Universal binary. CI runs on Apple Silicon, so building for the host alone
# would ship releases that Intel Macs refuse to launch ("bad CPU type").
SOURCES=(Sources/Prefs.swift Sources/HotKeys.swift Sources/Tool.swift Sources/Shortcuts.swift Sources/Toolbar.swift Sources/Settings.swift Sources/Updater.swift Sources/main.swift)
SLICES=()
for ARCH in arm64 x86_64; do
  SLICE="build/$ARCH-ScreenBox"
  swiftc -O \
    -target "$ARCH-apple-macos13.0" \
    -framework Cocoa -framework Carbon \
    -F "$SPARKLE" -framework Sparkle \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
    -o "$SLICE" \
    "${SOURCES[@]}"
  SLICES+=("$SLICE")
done

lipo -create -output "$APP/Contents/MacOS/ScreenBox" "${SLICES[@]}"
rm -f "${SLICES[@]}"

mkdir -p "$APP/Contents/Frameworks"
ditto "$SPARKLE/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
# The XPC services are only for sandboxed apps, and ScreenBox isn't one.
rm -rf "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices" \
       "$APP/Contents/Frameworks/Sparkle.framework/XPCServices"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleName</key>
	<string>ScreenBox</string>
	<key>CFBundleIdentifier</key>
	<string>local.screenbox</string>
	<key>CFBundleVersion</key>
	<string>${BUILD}</string>
	<key>CFBundleShortVersionString</key>
	<string>${VERSION}</string>
	<key>CFBundleExecutable</key>
	<string>ScreenBox</string>
	<key>CFBundleIconFile</key>
	<string>ScreenBox</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>LSMinimumSystemVersion</key>
	<string>13.0</string>
	<key>LSUIElement</key>
	<true/>
	<key>NSHumanReadableCopyright</key>
	<string>MIT licence. Copyright © 2026 Orva Studio Limited.</string>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>SUFeedURL</key>
	<string>https://github.com/Orva-Studio/screenbox/releases/latest/download/appcast.xml</string>
	<key>SUPublicEDKey</key>
	<string>3WeWe5y6+gRwwPUhqCNK8SPM63moXcgOGbWLIfj2RYk=</string>
</dict>
</plist>
PLIST

# With SIGN_IDENTITY (CI sets it from the Developer ID secrets), signed for
# notarizing: the hardened runtime and a secure timestamp, both of which Apple
# requires. Without it, ad hoc, as local builds always were.
#
# Inside out and without --deep, as Sparkle's docs ask: the framework has to
# be re-signed either way, since dropping its XPC services broke its seal.
if [ -n "${SIGN_IDENTITY:-}" ]; then
  SIGN=(codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY")
else
  SIGN=(codesign --force --sign -)
fi
FRAMEWORK="$APP/Contents/Frameworks/Sparkle.framework"
"${SIGN[@]}" "$FRAMEWORK/Versions/B/Autoupdate"
"${SIGN[@]}" "$FRAMEWORK/Versions/B/Updater.app"
"${SIGN[@]}" "$FRAMEWORK"
"${SIGN[@]}" "$APP"
codesign --verify --deep --strict "$APP"

echo "Built $APP ($VERSION, build $BUILD)"
