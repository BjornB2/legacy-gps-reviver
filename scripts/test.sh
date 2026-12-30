#!/bin/zsh
set -euo pipefail
project=${0:A:h:h}
"$project/.venv/bin/python" -m unittest discover -s "$project/backend" -p 'test_*.py'
# Swift 6.4 CLT's swiftbuild currently does not discover TestingMacros itself.
# Normal Xcode/Swift toolchains need no special flag; locate rather than pin a path.
developer=$(xcode-select -p)
extra=()
for plugin in "$developer/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib" \
              "$developer/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"; do
    if [[ -f "$plugin" ]]; then extra=(-Xswiftc -load-plugin-library -Xswiftc "$plugin"); break; fi
done
swift test --package-path "$project" --scratch-path "${TMPDIR:-/tmp}/LegacyGPSReviver-tests" "${extra[@]}"
