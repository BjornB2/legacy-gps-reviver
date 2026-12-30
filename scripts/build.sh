#!/bin/zsh
# Native Universal 2 app. Build products stay local; no automatic installation.
set -euo pipefail
project=${0:A:h:h}
configuration=debug
[[ " $* " == *" --release "* ]] && configuration=release
mkdir -p "$project/build"
buildroot=${REVIVER_BUILD_ROOT:-"$HOME/Library/Developer/LegacyGPSReviver"}
for architecture in arm64 x86_64; do
    swift build --build-system native --package-path "$project" --scratch-path "$buildroot/build-$architecture" \
        --arch "$architecture" -c "$configuration"
done
app="$buildroot/Products/Legacy GPS Reviver.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/backend" "$app/Contents/Resources/tools/mkgmap"
lipo -create "$buildroot/build-arm64/$configuration/LegacyGPSReviver" \
    "$buildroot/build-x86_64/$configuration/LegacyGPSReviver" \
    -output "$app/Contents/MacOS/LegacyGPSReviver"
ditto "$buildroot/build-arm64/$configuration/LegacyGPSReviver_LegacyGPSReviverKit.bundle" "$app/Contents/Resources/LegacyGPSReviver_LegacyGPSReviverKit.bundle"
cp "$project"/backend/*.py "$app/Contents/Resources/backend/"
# Worker bytecode must not be generated inside a signed app bundle.
if [[ -d "$app/Contents/Resources/backend/__pycache__" ]]; then
    rm -rf "$app/Contents/Resources/backend/__pycache__"
fi
for localization in "$project"/Resources/Localizations/*.lproj; do
    ditto "$localization" "$app/Contents/Resources/${localization:t}"
done
cp "$project/LICENSE" "$project/THIRD-PARTY-NOTICES.md" "$app/Contents/Resources/"
cp "$project/docs/BAMA-LICENSE.txt" "$app/Contents/Resources/"
rsync -a "$project/tools/mkgmap/" "$app/Contents/Resources/tools/mkgmap/"
"$project/.venv/bin/python" - "$project" "$app" <<'PY'
import json, plistlib, sys
from pathlib import Path
project, app = map(Path, sys.argv[1:])
(app/'Contents/Resources/Runtime.json').write_text(json.dumps({'python':str(project/'.venv/bin/python')}))
plist = {'CFBundleIdentifier':'org.legacygpsreviver.app', 'CFBundleName':'Legacy GPS Reviver',
         'CFBundleDisplayName':'Legacy GPS Reviver','CFBundleExecutable':'LegacyGPSReviver',
         'CFBundleShortVersionString':'0.1.0','CFBundleVersion':'1','CFBundlePackageType':'APPL',
         'CFBundleDevelopmentRegion':'nl','CFBundleLocalizations':['nl','en','fr','de','es'],
         'LSMinimumSystemVersion':'26.0','NSHighResolutionCapable':True,
         'NSLocationUsageDescription':'Je locatie gebruiken om de kaart naar je huidige positie te verplaatsen. Alleen wanneer je op Mijn locatie klikt.',
         'NSHumanReadableCopyright':'Legacy GPS Reviver contributors · GPL-2.0-or-later',
         'CFBundleIconFile':'AppIcon'}
(app/'Contents/Info.plist').write_bytes(plistlib.dumps(plist))
PY
if [[ -f "$project/Resources/AppIcon.icns" ]]; then
    cp "$project/Resources/AppIcon.icns" "$app/Contents/Resources/"
fi
# Cloud-backed Documents folders can attach FinderInfo to generated bundles.
# Remove only metadata on this generated app before signing it.
xattr -cr "$app"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
lipo -info "$app/Contents/MacOS/LegacyGPSReviver"
echo "$app" > "$project/build/APP-PATH.txt"
echo "Built $app"
if [[ " $* " == *" --install "* ]]; then
    installed="$HOME/Applications/Legacy GPS Reviver.app"
    if [[ -d "$installed" ]]; then
        oldid=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$installed/Contents/Info.plist" 2>/dev/null || true)
        [[ "$oldid" == org.legacygpsreviver.app ]] || {echo "Refusing to replace unknown $installed";exit 1;}
    fi
    mkdir -p "$HOME/Applications"
    ditto --noextattr "$app" "$installed"
    codesign --verify --deep --strict "$installed"
    app="$installed"
    echo "Installed $app"
fi
if [[ " $* " == *" --open "* ]]; then open "$app"; fi
