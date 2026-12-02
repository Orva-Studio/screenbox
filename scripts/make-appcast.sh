#!/bin/bash
# Writes the Sparkle feed for one release, signed with the EdDSA key:
#
#   SPARKLE_ED_PRIVATE_KEY=… ./scripts/make-appcast.sh ScreenBox-1.7.0.zip 1.7.0 appcast.xml
#
# The zip must be the published one (holding the stapled app), since the
# signature and length are of its exact bytes. Run ./build.sh first: the
# signing tool comes with the Sparkle it fetches.
set -euo pipefail

ZIP="$1"
VERSION="$2"
OUT="$3"
: "${SPARKLE_ED_PRIVATE_KEY:?the EdDSA private key, from the SPARKLE_ED_PRIVATE_KEY secret}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SIGN_UPDATE=$(ls "$ROOT"/build/Sparkle-*/bin/sign_update 2>/dev/null | tail -1)
[ -x "$SIGN_UPDATE" ] || { echo "sign_update not found: run ./build.sh first" >&2; exit 1; }

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
ditto -x -k "$ZIP" "$WORK"
PLIST="$WORK/ScreenBox.app/Contents/Info.plist"
read_plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$PLIST"; }

BUILD=$(read_plist CFBundleVersion)
SHORT=$(read_plist CFBundleShortVersionString)
PUBLIC_KEY=$(read_plist SUPublicEDKey)
MIN_SYSTEM=$(read_plist LSMinimumSystemVersion)
if [ "$SHORT" != "$VERSION" ]; then
  echo "the zip holds $SHORT, not $VERSION" >&2
  exit 1
fi

# Base64 has no whitespace; a secret pasted with a trailing newline would.
SIGNATURE=$(printf '%s' "$SPARKLE_ED_PRIVATE_KEY" | tr -d '[:space:]' | "$SIGN_UPDATE" --ed-key-file - -p "$ZIP")
LENGTH=$(stat -f %z "$ZIP")

# Check the signature against the public key the app itself carries, so a
# secret that doesn't match it fails here rather than in every user's updater.
cat > "$WORK/verify.swift" <<'SWIFT'
import CryptoKit
import Foundation
let args = CommandLine.arguments
guard let key = Data(base64Encoded: args[1]), let sig = Data(base64Encoded: args[2]),
      let data = FileManager.default.contents(atPath: args[3]),
      let pub = try? Curve25519.Signing.PublicKey(rawRepresentation: key),
      pub.isValidSignature(sig, for: data) else { exit(1) }
SWIFT
if ! swift "$WORK/verify.swift" "$PUBLIC_KEY" "$SIGNATURE" "$ZIP"; then
  echo "the update's signature doesn't match the app's SUPublicEDKey" >&2
  exit 1
fi

URL="https://github.com/Orva-Studio/screenbox/releases/download/v$VERSION/$(basename "$ZIP")"
NOTES="https://github.com/Orva-Studio/screenbox/releases/tag/v$VERSION"
DATE=$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')

cat > "$OUT" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>ScreenBox</title>
    <item>
      <title>$VERSION</title>
      <pubDate>$DATE</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MIN_SYSTEM</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>$NOTES</sparkle:fullReleaseNotesLink>
      <enclosure url="$URL" length="$LENGTH" type="application/octet-stream" sparkle:edSignature="$SIGNATURE"/>
    </item>
  </channel>
</rss>
XML

echo "Wrote $OUT ($VERSION, build $BUILD)"
