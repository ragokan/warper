#!/usr/bin/env bash
set -euo pipefail

binary="${1:?Usage: bundle-macos.sh BINARY OUTPUT_DIRECTORY}"
output="${2:?Usage: bundle-macos.sh BINARY OUTPUT_DIRECTORY}"
tag="${GIT_RELEASE_TAG:-}"
identity="${WARPER_SIGNING_IDENTITY:-}"
notary="${WARPER_NOTARY_PROFILE:-}"
sign_options=(--timestamp=none)
if [[ -n "$tag" ]]; then
  if [[ ! "$tag" =~ ^lean-v[0-9]+\.[0-9]+\.[0-9]+([-+].+)?$ ]]; then
    printf 'Invalid lean release tag: %s\n' "$tag" >&2
    exit 1
  fi
  : "${identity:?Set WARPER_SIGNING_IDENTITY to the Developer ID Application identity}"
  sign_options=(--options runtime --timestamp)
fi
identity="${identity:--}"

mkdir -p "$output"
output="$(cd "$output" && pwd)"
stage="$(mktemp -d "$output/.warper-package.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/Warper.app"
contents="$app/Contents"
plugin="$contents/PlugIns/WarpDockTilePlugin.docktileplugin"
mkdir -p "$contents/MacOS" "$contents/Resources" "$contents/PlugIns"
cp "$binary" "$contents/MacOS/warp-oss"
chmod 755 "$contents/MacOS/warp-oss"
cp -R "$(dirname "$binary")/WarpDockTilePlugin.docktileplugin" "$contents/PlugIns/"
plutil -insert MainAppBundleIdentifier -string dev.warp.WarpOss "$plugin/Contents/Info.plist"

python3 - "$contents/Info.plist" <<'PY'
import os
import plistlib
import re
import sys

tag = os.environ.get("GIT_RELEASE_TAG", "development")
match = re.fullmatch(r"lean-v(\d+\.\d+\.\d+)(?:[-+].+)?", tag)
if os.environ.get("GITHUB_REF_TYPE") == "tag" and match is None:
    raise SystemExit(f"Invalid lean release tag: {tag}")
version = match[1] if match else "0.1.0"
with open(sys.argv[1], "wb") as stream:
    plistlib.dump({
        "CFBundleDevelopmentRegion": "English",
        "CFBundleName": "Warper",
        "CFBundleDisplayName": "Warper",
        "CFBundleExecutable": "warp-oss",
        "CFBundleIdentifier": "dev.warp.WarpOss",
        "CFBundleInfoDictionaryVersion": "6.0",
        "CFBundlePackageType": "APPL",
        "CFBundleVersion": version,
        "CFBundleShortVersionString": version,
        "CFBundleIconFile": "WarpOss.icns",
        "LSApplicationCategoryType": "public.app-category.developer-tools",
        "LSMinimumSystemVersion": "11.0",
        "NSHighResolutionCapable": True,
        "NSPrincipalClass": "NSApplication",
        "NSDockTilePlugIn": "WarpDockTilePlugin.docktileplugin",
        "LSBackgroundOnly": False,
        "SMAuthorizedClients": ["dev.warp.WarpOss"],
        "NSServices": [{
            "NSMenuItem": {"default": f"New Warper {kind} Here"},
            "NSMessage": message,
            "NSRequiredContext": {"NSTextContent": "FilePath"},
            "NSSendTypes": ["NSFilenamesPboardType", "public.plain-text"],
        } for kind, message in [("Tab", "openTab"), ("Window", "openWindow")]],
    }, stream)
PY
WARP_PLIST_PATH="$contents/Info.plist" WARP_SCHEME_NAME=warposs script/update_plist

iconset="$stage/WarpOss.iconset"
mkdir "$iconset"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" app/DockTilePlugin/Resources/cow.png \
    --out "$iconset/icon_${size}x${size}.png" >/dev/null
  sips -z "$((size * 2))" "$((size * 2))" app/DockTilePlugin/Resources/cow.png \
    --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$contents/Resources/WarpOss.icns"
SETTINGS_SCHEMA_EXECUTABLE="$contents/MacOS/warp-oss" \
  script/prepare_bundled_resources "$contents/Resources" oss
cp LICENSE-AGPL LICENSE-MIT "$contents/Resources/"
install -m755 lean/warper-update "$contents/Resources/warper-update"

codesign --force --sign "$identity" "${sign_options[@]}" "$plugin"
if [[ -n "$tag" ]]; then
  sign_options+=(--entitlements lean/ci/entitlements.plist)
fi
codesign --force --sign "$identity" "${sign_options[@]}" "$app"
codesign --verify --deep --strict --verbose=2 "$app"
codesign -dv --verbose=4 "$app" 2>&1
plutil -lint "$contents/Info.plist"
file "$contents/MacOS/warp-oss"
otool -L "$contents/MacOS/warp-oss"
python3 lean/ci/verify-bundle.py "$app"

if [[ -n "$tag" ]]; then
  developer_id='anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'
  codesign --verify "-R=identifier \"dev.warp.WarpOss\" and $developer_id" "$app"
fi
if [[ -n "$tag" && -n "$notary" ]]; then
  ditto -c -k --keepParent "$app" "$stage/notarize-app.zip"
  xcrun notarytool submit "$stage/notarize-app.zip" --keychain-profile "$notary" --wait
  xcrun stapler staple "$app"
fi

zip="$stage/warper-macos-arm64.zip"
dmg="$stage/warper-macos-arm64.dmg"
ditto -c -k --keepParent "$app" "$zip"
extracted="$stage/extracted"
mkdir "$extracted"
ditto -x -k "$zip" "$extracted"
python3 lean/ci/verify-bundle.py "$extracted/Warper.app"
codesign --verify --deep --strict --verbose=2 "$extracted/Warper.app"
if [[ -n "$tag" && -n "$notary" ]]; then
  xcrun stapler validate "$extracted/Warper.app"
fi

disk="$stage/disk"
mkdir "$disk"
ditto "$app" "$disk/Warper.app"
ln -s /Applications "$disk/Applications"
hdiutil create -volname Warper -srcfolder "$disk" -format UDZO "$dmg"
if [[ -n "$tag" ]]; then
  codesign --sign "$identity" --timestamp "$dmg"
fi
if [[ -n "$tag" && -n "$notary" ]]; then
  xcrun notarytool submit "$dmg" --keychain-profile "$notary" --wait
  xcrun stapler staple "$dmg"
  xcrun stapler validate "$dmg"
fi

(
  cd "$stage"
  shasum -a 256 warper-macos-arm64.zip warper-macos-arm64.dmg > SHA256SUMS
)
mv "$zip" "$dmg" "$stage/SHA256SUMS" "$output/"
