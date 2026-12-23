#!/bin/bash
# Runs the unit tests. The extra paths are for machines with only the Command Line Tools,
# where SwiftPM does not find the Testing framework by itself.
set -euo pipefail
cd "$(dirname "$0")/.."

flags=(--triple "$(uname -m)-apple-macosx14.0")
developer="$(xcode-select -p)/Library/Developer"
if [ -d "$developer/Frameworks/Testing.framework" ]; then
    flags+=(-Xswiftc -F -Xswiftc "$developer/Frameworks"
        -Xlinker -F -Xlinker "$developer/Frameworks"
        -Xlinker -rpath -Xlinker "$developer/Frameworks"
        -Xlinker -rpath -Xlinker "$developer/usr/lib")
fi
swift test "${flags[@]}" "$@"
