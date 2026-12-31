#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
DEV_DIR="$(xcode-select -p)"
flags=()
for frameworks in "$DEV_DIR/Library/Developer/Frameworks" "$DEV_DIR/Platforms/MacOSX.platform/Developer/Library/Frameworks"; do
    if [[ -d "$frameworks/Testing.framework" ]]; then
        flags=(-Xswiftc -F -Xswiftc "$frameworks" -Xlinker -F -Xlinker "$frameworks" -Xlinker -rpath -Xlinker "$frameworks")
        # Some CLT releases advertise a Foundation overlay but ship only its binary.
        # Tests use plain Foundation values, not the optional Testing overlay APIs.
        if [[ -d "$frameworks/Testing.framework/Modules/Testing.swiftcrossimport" && ! -d "$frameworks/_Testing_Foundation.framework/Modules" ]]; then
            flags+=(-Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays)
        fi
        break
    fi
done
# Full Xcode can also resolve Testing through SwiftPM's platform defaults.
if ((${#flags[@]})); then set -- "${flags[@]}" "$@"; fi
exec swift test --disable-xctest --enable-swift-testing "$@"
