#!/bin/bash
# Builds the release download for Apple silicon and Intel: scripts/package.sh 1.2.3
set -euo pipefail
cd "$(dirname "$0")/.."

version="${1:-}"
if ! [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "usage: scripts/package.sh 1.2.3" >&2
    exit 64
fi

ARCHS="arm64 x86_64" VERSION="$version" ./scripts/build.sh

cd dist
archive="CMF-Buds-Bar-$version.zip"
ditto -c -k --keepParent "CMF Buds Bar.app" "$archive"
shasum -a 256 "$archive" > "$archive.sha256"
echo "Packaged dist/$archive"
