#!/bin/bash
# Builds a universal MacBanque.app signed with Developer ID, notarized by Apple and stapled,
# then packages it as a notarized disk image (preferred: nothing to unzip, so no quarantine
# trap from sandboxed unarchivers) and as a zip. Prerequisites (once):
#   1. A "Developer ID Application" certificate for team NCJG6HQSMH in the login keychain
#      (Xcode ▸ Réglages ▸ Comptes ▸ Gérer les certificats ▸ + ▸ Developer ID Application).
#   2. Notarization credentials stored under the profile name "notarytool" (shared by all apps of the team):
#      xcrun notarytool store-credentials notarytool --apple-id <apple id> --team-id NCJG6HQSMH
# Usage: scripts/release.sh [output-dir]   (default: ~/Downloads)
set -euo pipefail
cd "$(dirname "$0")/.."
TEAM=NCJG6HQSMH
PROFILE=notarytool
OUT="${1:-$HOME/Downloads}"
DD="$(mktemp -d)/dd"

IDENTITY=$(security find-identity -v -p codesigning | grep -o "\"Developer ID Application: [^\"]*($TEAM)\"" | head -1 | tr -d '"')
if [ -z "$IDENTITY" ]; then
    echo "Certificat « Developer ID Application » de l'équipe $TEAM introuvable." >&2
    exit 1
fi
echo "Signature : $IDENTITY"

./scripts/test-core.sh

xcodebuild -project BankManager.xcodeproj -scheme BankManager -configuration Release -derivedDataPath "$DD" \
    ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$IDENTITY" DEVELOPMENT_TEAM="$TEAM" \
    ENABLE_HARDENED_RUNTIME=YES OTHER_CODE_SIGN_FLAGS="--timestamp" \
    CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
    build | grep -E "error:|BUILD"

APP="$DD/Build/Products/Release/MacBanque.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
codesign --verify --deep --strict "$APP"
if codesign -d --entitlements - "$APP" 2>/dev/null | grep -q get-task-allow; then
    echo "L'app contient encore get-task-allow : la notarisation serait refusée." >&2
    exit 1
fi
lipo -archs "$APP/Contents/MacOS/MacBanque"

ZIP="$OUT/MacBanque-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "Notarisation (quelques minutes)…"
notarize() {
    local RESULT ID
    RESULT=$(xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait)
    echo "$RESULT"
    if ! grep -q "status: Accepted" <<<"$RESULT"; then
        ID=$(grep -m1 -oE "id: [0-9a-f-]+" <<<"$RESULT" | cut -d' ' -f2)
        xcrun notarytool log "$ID" --keychain-profile "$PROFILE" >&2
        rm -f "$1"
        echo "Notarisation refusée par Apple (voir le journal ci-dessus)." >&2
        exit 1
    fi
}
notarize "$ZIP"
xcrun stapler staple "$APP"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
spctl -a -vv "$APP"

# Disk image: the stapled app next to an Applications alias, signed, notarized and stapled.
DMG="$OUT/MacBanque-$VERSION.dmg"
STAGE="$(mktemp -d)/MacBanque"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/MacBanque.app"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "MacBanque $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
codesign --sign "$IDENTITY" --timestamp "$DMG"
echo "Notarisation de l'image disque…"
notarize "$DMG"
xcrun stapler staple "$DMG"
spctl -a -vv -t open --context context:primary-signature "$DMG"
echo "Prêt : $DMG (et $ZIP)"
