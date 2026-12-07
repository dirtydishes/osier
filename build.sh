#!/bin/sh
# Build a U-Boot boot image for a device in a container, with osier's Linux shell
# in its ramdisk section.
# Usage: ./build.sh <device>        e.g. ./build.sh oneplus-kebab
# Output: out/<device>/u-boot-<device>.img, its device tree, the Linux kernel's
# .config, SHA256SUMS and BUILDINFO, and u-boot-<device>-recovery.img for devices
# with a recovery-dtbo/ folder.
set -eu
cd "$(dirname "$0")"

usage() {
	echo "usage: $0 <device>" >&2
	echo "devices: $(ls devices | tr '\n' ' ')" >&2
	exit 2
}
[ $# -eq 1 ] || usage
case $1 in '' | *[!a-z0-9-]*) usage ;; esac
[ -f "devices/$1/device.env" ] || usage
engine=${CONTAINER_ENGINE:-docker}

# The container may write only cache/ and out/, and this script deletes only inside
# out/<device>/. A symlink at any of them would send writes or deletes wherever it
# points, so each must be a real directory or not exist yet.
for d in cache out "out/$1"; do
	if [ -L "$d" ]; then
		echo "$d is a symlink; make it a real directory" >&2
		exit 1
	fi
done

# Remove this device's image and records before anything else can fail, so a failed
# run never leaves an older image looking current. SHA256SUMS goes first: a run cut
# short here leaves images without it, never a SHA256SUMS naming missing images.
if [ -d "out/$1" ]; then
	rm -f "out/$1/SHA256SUMS"
	rm -f "out/$1/u-boot-$1.img" "out/$1/u-boot-$1-recovery.img" "out/$1/BUILDINFO" \
		"out/$1/linux-$1.config"
fi
mkdir -p cache out
"$engine" build -q -t osier-build -f build/Containerfile build >/dev/null
# Run as the calling user, so files in cache/ and out/ stay theirs. Rootless Podman
# already maps the caller to the container's root; keep-id maps them to their own UID
# instead, where --user would pick an unprivileged subordinate UID.
case $(basename "$engine") in
	podman) user_opt=--userns=keep-id ;;
	*) user_opt=--user=$(id -u):$(id -g) ;;
esac
"$engine" run --rm "$user_opt" -e HOME=/tmp \
	-v "$PWD:/src:ro" -v "$PWD/cache:/cache" -v "$PWD/out:/out" \
	osier-build /src/build/build-in-container.sh "$1"
