#!/bin/sh
# Build a U-Boot boot image for a device in a container.
# Usage: ./build.sh <device>        e.g. ./build.sh oneplus-kebab
# Output: out/<device>/u-boot-<device>.img, its device tree, SHA256SUMS and BUILDINFO.
set -eu

[ $# -eq 1 ] || { echo "usage: $0 <device>" >&2; ls devices >&2; exit 2; }
cd "$(dirname "$0")"
engine=${CONTAINER_ENGINE:-docker}

mkdir -p cache out
"$engine" build -q -t osier-build -f build/Containerfile build >/dev/null
"$engine" run --rm \
	-v "$PWD:/src:ro" -v "$PWD/cache:/cache" -v "$PWD/out:/out" \
	osier-build /src/build/build-in-container.sh "$1"
