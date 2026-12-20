#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

# Upstream commit: 907437ed88aae927eb2c29b9aeeeb203b5ae40ef
version=0.64.8
sha256=0e72c4bbd35c795723fcb1d9baf672eecac1a9569fed1bd8afc2f79f0c0ce67b
cache_dir="${SWIFTFORMAT_CACHE_DIR:-$PWD/.build/swiftformat}/$version"
mkdir -p "$cache_dir"
archive="$cache_dir/swiftformat.zip"
temporary_dir=$(mktemp -d "$cache_dir/install.XXXXXX")
trap 'rm -rf "$temporary_dir"' EXIT

verify_archive() {
    echo "$sha256  $1" | shasum -a 256 -c -
}

if [[ ! -f "$archive" ]]; then
    curl --fail --location --silent --show-error --retry 3 \
        "https://github.com/nicklockwood/SwiftFormat/releases/download/$version/swiftformat.zip" \
        -o "$temporary_dir/swiftformat.zip"
    verify_archive "$temporary_dir/swiftformat.zip"
    mv "$temporary_dir/swiftformat.zip" "$archive"
fi
verify_archive "$archive"
unzip -q "$archive" -d "$temporary_dir"
binary="$temporary_dir/swiftformat"
actual_version=$("$binary" --version)
if [[ "$actual_version" != "$version" ]]; then
    echo "Expected SwiftFormat $version, got $actual_version" >&2
    exit 1
fi

echo "SwiftFormat $actual_version"
if [[ $# -eq 0 ]]; then
    set -- --lint
fi
"$binary" --cache ignore --config .swiftformat Sources Tests Examples Package.swift "$@"
