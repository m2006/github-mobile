#!/usr/bin/env bash
# Builds an unsigned iPhone IPA. The executable name stays ASCII.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

DERIVED="$ROOT/build/DerivedData"
STAGE="$ROOT/build/ipa-stage"
IPA="$ROOT/build/GitHubMobile-unsigned.ipa"

rm -rf "$STAGE" "$IPA"
mkdir -p "$ROOT/build"

xcodebuild \
  -project "$ROOT/GitHubMobile.xcodeproj" \
  -scheme GitHubMobile \
  -configuration Release \
  -sdk iphoneos \
  -destination "generic/platform=iOS" \
  -derivedDataPath "$DERIVED" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGN_ENTITLEMENTS="" \
  DEVELOPMENT_TEAM="" \
  build

APP_SRC="$(find "$DERIVED" -path '*Release-iphoneos/GitHubMobile.app' -type d | head -n 1)"
if [[ -z "$APP_SRC" ]]; then
  echo "GitHubMobile.app was not produced" >&2
  exit 1
fi

mkdir -p "$STAGE/Payload"
ditto "$APP_SRC" "$STAGE/Payload/GitHubMobile.app"
rm -rf "$STAGE/Payload/GitHubMobile.app/_CodeSignature" \
  "$STAGE/Payload/GitHubMobile.app/embedded.mobileprovision"
if command -v codesign >/dev/null 2>&1; then
  codesign --remove-signature "$STAGE/Payload/GitHubMobile.app" || true
fi

INFO="$STAGE/Payload/GitHubMobile.app/Info.plist"
EXEC="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$INFO")"
NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleName' "$INFO")"
DISP="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "$INFO")"
VER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$INFO")"

[[ "$EXEC" == "GitHubMobile" ]]
[[ "$NAME" == "GitHubMobile" ]]
[[ "$DISP" == "澜GitHub" ]]
[[ -f "$STAGE/Payload/GitHubMobile.app/GitHubMobile" ]]

echo "Executable: $EXEC"
echo "Display: $DISP"
echo "Version: $VER ($BUILD)"
file "$STAGE/Payload/GitHubMobile.app/GitHubMobile" || true
lipo -info "$STAGE/Payload/GitHubMobile.app/GitHubMobile" || true

(
  cd "$STAGE"
  zip -r -y -X "$IPA" Payload
)

python3 - "$IPA" << 'PY'
import sys, zipfile
path = sys.argv[1]
with zipfile.ZipFile(path) as archive:
    bad = [name for name in archive.namelist() if any(ord(ch) > 127 for ch in name)]
    if bad:
        raise SystemExit("non-ascii zip entry names: " + repr(bad))
    print(f"zip entries: {len(archive.namelist())}")
PY

ls -lh "$IPA"
