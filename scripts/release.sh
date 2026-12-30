#!/bin/zsh
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
project=${0:A:h:h}
architecture=""
output=""
version=""
while (( $# )); do
    case "$1" in
        --arch) architecture=$2; shift 2;;
        --output) output=$2; shift 2;;
        --version) version=$2; shift 2;;
        *) echo "Unknown argument: $1" >&2; exit 2;;
    esac
done
[[ "$architecture" == arm64 || "$architecture" == x86_64 ]] || {echo 'Specify --arch arm64|x86_64';exit 2;}
[[ "$(uname -m)" == "$architecture" ]] || {echo 'Build runtimes on their native architecture';exit 2;}
[[ -n "$output" && "$version" =~ '^[0-9]+\.[0-9]+\.[0-9]+([-.][A-Za-z0-9.]+)?$' ]] || {echo 'Specify --output and a semantic --version';exit 2;}
[[ ! -e "$output/Legacy GPS Reviver.app" ]] || {echo 'Output app already exists';exit 2;}
[[ -x "$project/.venv/bin/python" && -f "$project/tools/mkgmap/mkgmap.jar" ]] || "$project/scripts/setup.sh"
"$project/scripts/build.sh" --release
buildroot=${REVIVER_BUILD_ROOT:-"$HOME/Library/Developer/LegacyGPSReviver"}
runtime="$buildroot/release-runtimes/$architecture"
"$project/.venv/bin/python" "$project/scripts/package-runtime.py" --arch "$architecture" --destination "$runtime"
mkdir -p "$output"
app="$output/Legacy GPS Reviver.app"
ditto "$buildroot/Products/Legacy GPS Reviver.app" "$app"
mkdir -p "$app/Contents/Resources/runtimes"
ditto "$runtime" "$app/Contents/Resources/runtimes/$architecture"
osmium_binary=${REVIVER_OSMIUM_BINARY:-$(command -v osmium)}
"$project/.venv/bin/python" "$project/scripts/bundle-osmium.py" --binary "$osmium_binary" --destination "$app/Contents/Resources/runtimes/$architecture/osmium" --arch "$architecture"
"$project/.venv/bin/python" - "$app" "$architecture" "$version" <<'PY'
import json,plistlib,sys
from pathlib import Path
app=Path(sys.argv[1]);arch,version=sys.argv[2:]
p=app/'Contents/Info.plist';info=plistlib.loads(p.read_bytes());info['CFBundleShortVersionString']=version;p.write_bytes(plistlib.dumps(info))
(app/'Contents/Resources/Runtime.json').write_text(json.dumps({'distribution':'standalone','architectures':[arch]}))
PY
# Sign a relocatable developer candidate. Distribution signing happens after merging.
xattr -cr "$app"
"$project/.venv/bin/python" "$project/scripts/relocate-runtimes.py" --app "$app"
/usr/bin/strip -S -x "$app/Contents/MacOS/LegacyGPSReviver"
"$project/.venv/bin/python" "$project/scripts/sign-release.py" --app "$app"
"$project/.venv/bin/python" "$project/scripts/validate-release.py" --app "$app" --arch "$architecture" --output "$output/validation-$architecture.json"
echo "Standalone candidate: $app"
