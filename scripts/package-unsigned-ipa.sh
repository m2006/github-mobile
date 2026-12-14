#!/usr/bin/env bash
# Builds an unsigned iPhone IPA. The executable name stays ASCII.
# Requires Xcode 26.x so SwiftUI glassEffect (liquid glass) can compile.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

select_xcode_26() {
  local candidate=""
  for path in \
    /Applications/Xcode_26.3.app/Contents/Developer \
    /Applications/Xcode_26.2.app/Contents/Developer \
    /Applications/Xcode_26.1.app/Contents/Developer \
    /Applications/Xcode_26.0.app/Contents/Developer \
    /Applications/Xcode_26.app/Contents/Developer
  do
    if [[ -d "$path" ]]; then
      candidate="$path"
      break
    fi
  done
  if [[ -z "$candidate" ]]; then
    echo "Xcode 26.x is required to compile glassEffect (system liquid glass)." >&2
    echo "Installed under /Applications:" >&2
    ls -1 /Applications | grep -i xcode || true
    exit 1
  fi
  echo "Selecting Xcode developer dir: $candidate"
  sudo xcode-select -s "$candidate"
}

select_xcode_26

echo "=== xcodebuild -version ==="
VERSION_OUTPUT="$(xcodebuild -version)"
echo "$VERSION_OUTPUT"
echo "=== xcode-select -p ==="
xcode-select -p

VERSION_LINE="${VERSION_OUTPUT%%$'\n'*}"
case "$VERSION_LINE" in
  Xcode\ 2[6-9]*|Xcode\ 3[0-9]*)
    echo "Xcode major is new enough: $VERSION_LINE"
    ;;
  *)
    echo "Expected Xcode 26+, got: $VERSION_LINE" >&2
    exit 1
    ;;
esac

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

# Confirm liquid-glass API made it into this binary.
if strings "$STAGE/Payload/GitHubMobile.app/GitHubMobile" | grep -q "glassEffect\|GlassEffect\|UIGlass\|LiquidGlass"; then
  echo "Binary strings mention glass/liquid glass symbols."
else
  echo "Note: glassEffect symbol name may be mangled; source uses glassEffect under #available(iOS 26.0, *)."
fi
if strings "$STAGE/Payload/GitHubMobile.app/GitHubMobile" | grep -F "邮箱登录" >/dev/null; then
  echo "Binary contains 邮箱登录"
else
  echo "Warning: 邮箱登录 string not found via strings" >&2
fi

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
