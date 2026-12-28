#!/usr/bin/env bash
# Builds a release uessh.app and packs it into dist/uessh-<version>.dmg
# with a custom Retina drag-to-Applications Finder installer window.
#
#   tool/build_macos_dmg.sh [--skip-build | --skip-ui-build]
#   --skip-build     Pack a previously built release .app.
#   --skip-ui-build  Reuse this revision's prebuilt UI (release workflow).
#
# Signing, picked automatically:
#   - A "Developer ID Application" certificate in your keychain (or the one
#     named in UESSH_SIGN_IDENTITY): the app and DMG are signed with it,
#     with the hardened runtime, so other Macs can open them.
#   - None: the app uses a local ad-hoc signature. It runs on this
#     Mac; on other Macs Gatekeeper blocks it until the user allows it in
#     System Settings > Privacy & Security.
#
# Notarization (needs Developer ID): set UESSH_NOTARY_PROFILE to a keychain
# profile created once with
#   xcrun notarytool store-credentials <profile> --apple-id <id> --team-id <team>
# and the DMG is submitted to Apple, waited on, and stapled.

set -euo pipefail

cd "$(dirname "$0")/.."

SKIP_BUILD=0
SKIP_UI_BUILD=0
for arg in "$@"; do
  case "$arg" in
    --skip-build) SKIP_BUILD=1 ;;
    --skip-ui-build) SKIP_UI_BUILD=1 ;;
    *)
      echo "Unknown argument: $arg" >&2
      exit 2
      ;;
  esac
done

APP_NAME=uessh
VERSION=$(sed -n 's/^version: *\([^+]*\).*/\1/p' pubspec.yaml)
APP="build/macos/Build/Products/Release/${APP_NAME}.app"
UI=assets/arc/index.html
BUNDLED_UI="$APP/Contents/Frameworks/App.framework/Resources/flutter_assets/$UI"
DIST=dist
DMG="${DIST}/${APP_NAME}-${VERSION}.dmg"
ENTITLEMENTS=macos/Runner/Release.entitlements
BG_1X=macos/packaging/dmg_background.png
BG_2X=macos/packaging/dmg_background@2x.png
ICONSET_SRC=macos/Runner/Assets.xcassets/AppIcon.appiconset

step() { printf '\n\033[1;34m==> %s\033[0m\n' "$1"; }

if [[ "$SKIP_BUILD" -eq 0 ]]; then
  if [[ "$SKIP_UI_BUILD" -eq 0 ]]; then
    step "Building offline Arc UI"
    (cd ui && npm ci && npm run build)
  fi
  if [[ ! -s "$UI" ]]; then
    echo "Missing $UI (run without --skip-ui-build to generate it)" >&2
    exit 1
  fi
  step "Building ${APP_NAME} ${VERSION} (release)"
  flutter build macos --release
  if ! cmp -s "$UI" "$BUNDLED_UI"; then
    echo "Missing or outdated Arc UI in $APP" >&2
    exit 1
  fi
elif [[ ! -d "$APP" ]]; then
  echo "Expected built app at $APP (run without --skip-build first)" >&2
  exit 1
elif [[ ! -s "$BUNDLED_UI" ]]; then
  echo "Missing Arc UI in $APP (run without --skip-build first)" >&2
  exit 1
fi

# --- signing -------------------------------------------------------------
IDENTITY="${UESSH_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
  IDENTITY=$(security find-identity -v -p codesigning \
    | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -n 1)
fi

if [[ -n "$IDENTITY" ]]; then
  step "Signing with: ${IDENTITY}"
  # Inside out: nested frameworks and dylibs first, then the app itself.
  find "$APP/Contents/Frameworks" \( -name '*.framework' -o -name '*.dylib' \) \
    -maxdepth 1 -print0 |
    while IFS= read -r -d '' item; do
      codesign --force --timestamp --options runtime --sign "$IDENTITY" "$item"
    done
  codesign --force --timestamp --options runtime \
    --entitlements "$ENTITLEMENTS" --sign "$IDENTITY" "$APP"
  codesign --verify --deep --strict --verbose=2 "$APP"
else
  step "No Developer ID certificate found: using local signing"
  # An incremental Flutter build can re-sign App.framework without updating
  # the outer bundle's resource seal. Re-seal only our freshly built ad-hoc
  # app. Never replace a distribution signature or re-sign a supplied app.
  if [[ "$SKIP_BUILD" -eq 0 ]] && codesign -dv "$APP" 2>&1 | grep '^Signature=adhoc$' >/dev/null; then
    codesign --verify --strict "$APP/Contents/Frameworks/App.framework"
    codesign --force --sign - --entitlements "$ENTITLEMENTS" "$APP"
  fi
  codesign --verify --deep --strict "$APP"
  echo "The app runs on this Mac. Other Macs will block it until allowed in"
  echo "System Settings > Privacy & Security (see the comment at the top)."
fi

# --- DMG -----------------------------------------------------------------
step "Packing custom installer ${DMG}"
WORK=$(mktemp -d)
MOUNT_DIR=""
ATTACH_DEV=""

cleanup() {
  if [[ -n "$ATTACH_DEV" ]]; then
    hdiutil detach "$ATTACH_DEV" -quiet >/dev/null 2>&1 \
      || hdiutil detach "$ATTACH_DEV" -force -quiet >/dev/null 2>&1 \
      || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

STAGING="${WORK}/staging"
mkdir -p "$STAGING/.background"
cp -R "$APP" "$STAGING/${APP_NAME}.app"
ln -s /Applications "$STAGING/Applications"

# Keep Finder metadata off the signed bundle. SetFile -a E adds a
# com.apple.FinderInfo attribute that fails strict signature validation.
codesign --verify --deep --strict "$STAGING/${APP_NAME}.app"

# Combine 1x and 2x artwork into a single HiDPI Retina TIFF background.
tiffutil -cathidpicheck "$BG_1X" "$BG_2X" \
  -out "$STAGING/.background/background.tiff"

# Build a custom .VolumeIcon.icns so the DMG title bar & mounted disk show uessh's icon.
ICONSET="${WORK}/VolumeIcon.iconset"
mkdir -p "$ICONSET"
cp "$ICONSET_SRC/app_icon_16.png"   "$ICONSET/icon_16x16.png"
cp "$ICONSET_SRC/app_icon_32.png"   "$ICONSET/icon_16x16@2x.png"
cp "$ICONSET_SRC/app_icon_32.png"   "$ICONSET/icon_32x32.png"
cp "$ICONSET_SRC/app_icon_64.png"   "$ICONSET/icon_32x32@2x.png"
cp "$ICONSET_SRC/app_icon_128.png"  "$ICONSET/icon_128x128.png"
cp "$ICONSET_SRC/app_icon_256.png"  "$ICONSET/icon_128x128@2x.png"
cp "$ICONSET_SRC/app_icon_256.png"  "$ICONSET/icon_256x256.png"
cp "$ICONSET_SRC/app_icon_512.png"  "$ICONSET/icon_256x256@2x.png"
cp "$ICONSET_SRC/app_icon_512.png"  "$ICONSET/icon_512x512.png"
cp "$ICONSET_SRC/app_icon_1024.png" "$ICONSET/icon_512x512@2x.png"
iconutil -c icns "$ICONSET" -o "$STAGING/.VolumeIcon.icns"

# Create a writable HFS+ image with room for Finder metadata & custom icon,
# mount it privately (-nobrowse) so we can compute exact HFS+ CNIDs for the
# Retina background alias and write .DS_Store without needing Finder AppleScript.
RW_DMG="${WORK}/${APP_NAME}-rw.dmg"
SIZE_MB=$(du -sm "$STAGING" | awk '{print $1 + 32}')
hdiutil create -fs HFS+ -volname "${APP_NAME}" -srcfolder "$STAGING" \
  -size "${SIZE_MB}m" -ov -format UDRW -quiet "$RW_DMG"

MOUNT_DIR="${WORK}/mnt"
mkdir -p "$MOUNT_DIR"
ATTACH_OUT=$(hdiutil attach -readwrite -noverify -noautoopen -nobrowse \
  -mountpoint "$MOUNT_DIR" "$RW_DMG")
ATTACH_DEV=$(printf '%s\n' "$ATTACH_OUT" | awk '/^\/dev\// {print $1; exit}')

# Hide metadata files and activate the custom volume icon bit.
chflags hidden "$MOUNT_DIR/.background" "$MOUNT_DIR/.VolumeIcon.icns" || true
if command -v SetFile >/dev/null 2>&1; then
  SetFile -a V "$MOUNT_DIR/.background" "$MOUNT_DIR/.VolumeIcon.icns" || true
  SetFile -a C "$MOUNT_DIR"
fi

python3 tool/make_dmg_dsstore.py \
  --mount "$MOUNT_DIR" \
  --volname "${APP_NAME}" \
  --background ".background/background.tiff" \
  --app "${APP_NAME}.app"

# Remove Spotlight/FSEvents clutter if macOS created any on the mounted image.
rm -rf "$MOUNT_DIR/.fseventsd" "$MOUNT_DIR/.Trashes" 2>/dev/null || true
sync

# Detach with brief retries in case macOS background daemons briefly hold it.
for attempt in 1 2 3 4 5; do
  if hdiutil detach "$ATTACH_DEV" -quiet 2>/dev/null; then
    ATTACH_DEV=""
    break
  fi
  sleep 1
done
if [[ -n "$ATTACH_DEV" ]]; then
  hdiutil detach "$ATTACH_DEV" -force -quiet
  ATTACH_DEV=""
fi

mkdir -p "$DIST"
rm -f "$DMG"
hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -quiet -o "$DMG"

if [[ -n "$IDENTITY" ]]; then
  codesign --force --timestamp --sign "$IDENTITY" "$DMG"
  if [[ -n "${UESSH_NOTARY_PROFILE:-}" ]]; then
    step "Notarizing (this can take a few minutes)"
    xcrun notarytool submit "$DMG" --keychain-profile "$UESSH_NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature -v "$DMG"
  else
    echo "Signed but not notarized: set UESSH_NOTARY_PROFILE to notarize."
  fi
fi

step "Done"
ls -lh "$DMG"
