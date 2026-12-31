#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product OrbitRing
bin=$(swift build -c release --show-bin-path)
mkdir -p .build/dist
stage=$(mktemp -d .build/dist/stage.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT

app="$stage/OrbitRing.app"
icons="$stage/OrbitRing.iconset"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$icons"
install -m 755 "$bin/OrbitRing" "$app/Contents/MacOS/OrbitRing"
cp Packaging/Info.plist "$app/Contents/Info.plist"

for n in 16 32 128 256 512; do
    for scale in 1 2; do
        suffix=''
        if [[ $scale == 2 ]]; then suffix='@2x'; fi
        px=$((n * scale))
        sips -z "$px" "$px" Packaging/OrbitRing.png --out "$icons/icon_${n}x${n}${suffix}.png" >/dev/null
    done
done
iconutil -c icns "$icons" -o "$app/Contents/Resources/OrbitRing.icns"
cp "$app/Contents/Resources/OrbitRing.icns" Packaging/OrbitRing.icns
plutil -lint "$app/Contents/Info.plist"

# Prefer explicit env override, then first valid Apple Development identity, else ad-hoc.
identity="${ORBITRING_SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
    identity=$(security find-identity -v -p codesigning 2>/dev/null \
        | awk -F'"' '/Apple Development:/ {print $2; exit}' || true)
fi
if [[ -z "$identity" ]]; then
    identity="-"
fi

echo "Signing with: ${identity}"
codesign --force --sign "$identity" --options runtime --timestamp=none "$app"
codesign --verify --strict --verbose=2 "$app"

version=$(defaults read "$(pwd)/$app/Contents/Info.plist" CFBundleShortVersionString)
out=".build/dist/OrbitRing.app"
rm -rf "$out"
mv "$app" "$out"

exe="$out/Contents/MacOS/OrbitRing"
file "$exe"
lipo -archs "$exe"
lipo "$exe" -verify_arch "$(uname -m)"
otool -L "$exe"
plutil -lint "$out/Contents/Info.plist"
codesign --verify --strict --verbose=2 "$out"
codesign -dv --verbose=4 "$out"
codesign -dr - "$out"

# Build drag-to-Applications DMG installer.
dmg_stage="$stage/dmg"
mkdir -p "$dmg_stage"
ditto "$out" "$dmg_stage/OrbitRing.app"
ln -s /Applications "$dmg_stage/Applications"
dmg=".build/dist/OrbitRing-${version}.dmg"
rm -f "$dmg"
hdiutil create -volname "OrbitRing ${version}" -srcfolder "$dmg_stage" -ov -format UDZO "$dmg"
hdiutil verify "$dmg"
ls -lh "$dmg"
