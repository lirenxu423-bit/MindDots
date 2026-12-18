#!/bin/bash
# Run from the repository root. Only a distribution build requires Sparkle.
set -euo pipefail
archive=build/Sparkle-2.11.0.tar.xz
digest=34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e
mkdir -p build
if [[ ! -f "$archive" ]]; then
    curl --fail --location --proto '=https' --proto-redir '=https' --retry 2 \
        https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-2.11.0.tar.xz -o "$archive.part"
    mv "$archive.part" "$archive"
fi
echo "$digest  $archive" | shasum -a 256 -c -
rm -rf build/sparkle
mkdir -p build/sparkle
tar -xJf "$archive" -C build/sparkle Sparkle.framework bin LICENSE
codesign --verify --strict --deep build/sparkle/Sparkle.framework
