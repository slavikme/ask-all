#!/bin/zsh
# Builds the app for Apple silicon and Intel and packs it into build/<name>-<version>.dmg.
# Signs with the certificate SIGN_IDENTITY names, and ad-hoc without one. For a release, use a Developer ID
# Application certificate and set NOTARY_PROFILE to a login saved with `notarytool store-credentials`.
set -euo pipefail
source "${0:A:h}/common.sh"
# Has Apple check a file, then attaches the approval so it also counts offline. Stapling fails if Apple refused.
notarize() { xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait; xcrun stapler staple -q "${2:-$1}"; }
work=build/dmg
rm -rf $work; mkdir -p $work
# Stripping also removes the linker's list of source paths.
build dmg build -configuration Release -destination 'generic/platform=macOS' -derivedDataPath build/DmgData \
  DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES STRIP_STYLE=all CODE_SIGN_IDENTITY="${SIGN_IDENTITY:--}" \
  CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO ${SIGN_IDENTITY:+OTHER_CODE_SIGN_FLAGS=--timestamp} &
xcrun swiftc -swift-version 5 -o $work/background Scripts/dmg/background.swift
$work/background $work/background.tiff
xcrun clang -framework CoreServices -o $work/alias Scripts/dmg/alias.c
wait $!

app=(build/DmgData/Build/Products/Release/*.app); app="$app[1]"
name="${app:t:r}"
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
dmg="build/$name-$version.dmg"
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  ditto -c -k --keepParent "$app" $work/notarize.zip
  notarize $work/notarize.zip "$app"
fi

# Finder's records keep the path of the draft image, so it is made in a neutral place, not in the home folder.
draft=$(mktemp -d /private/tmp/dmg.XXXXXX)
mount="/Volumes/$name"
trap 'hdiutil detach -quiet -force "$mount" 2>/dev/null || true; rm -rf "$draft"' EXIT
if [[ -e "$mount" ]]; then trap - EXIT; rm -rf "$draft"; echo "Eject $mount first."; exit 1; fi

# A writable image first, because the background's alias has to point into the volume itself.
hdiutil create -quiet -size 40m -fs HFS+ -volname "$name" -type UDIF $draft/draft.dmg
hdiutil attach -quiet -nobrowse -noautoopen $draft/draft.dmg
ditto "$app" "$mount/${app:t}"
ln -s /Applications "$mount/Applications"
cp $work/background.tiff "$mount/.background.tiff"
cp "$app/Contents/Resources/AppIcon.icns" "$mount/.VolumeIcon.icns"
xcrun SetFile -a C "$mount"
$work/alias "$mount/.background.tiff" > $work/background.alias
python3 Scripts/dmg/layout.py "$mount" $work/background.alias "${app:t}"
rm -rf "$mount/.fseventsd"

# Nothing about the Mac that built it may leave with it.
if LC_ALL=C /usr/bin/grep -raqiE "/Users/|$HOME" "$mount" 2>/dev/null; then
  echo "The disk image contains a path from this Mac:"; LC_ALL=C /usr/bin/grep -raliE "/Users/|$HOME" "$mount"; exit 1
fi
sync
hdiutil detach -quiet "$mount"
hdiutil convert -quiet $draft/draft.dmg -format ULFO -ov -o "$dmg"
hdiutil verify -quiet "$dmg"
[[ -z "${SIGN_IDENTITY:-}" ]] || codesign --sign "$SIGN_IDENTITY" --timestamp "$dmg"
[[ -z "${NOTARY_PROFILE:-}" ]] || notarize "$dmg"
(cd build && shasum -a 256 "${dmg:t}" > "${dmg:t}.sha256")
echo "$dmg ($(du -h "$dmg" | cut -f1 | tr -d ' '), $(lipo -archs "$app/Contents/MacOS/"*))"
