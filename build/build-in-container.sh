#!/bin/sh
# Build a U-Boot boot image for one device. Runs inside the osier-build container,
# with the repo at /src, a cache at /cache and output at /out.
# Usage: build-in-container.sh <device>
set -eu

device=$1
devdir=/src/devices/$device
[ -f "$devdir/device.env" ] || { echo "no such device: $device" >&2; exit 1; }
. "$devdir/device.env"

out=/out/$device
mkdir -p "$out"
jobs=$(nproc)
export GIT_AUTHOR_NAME=osier GIT_AUTHOR_EMAIL=build@osier.invalid
export GIT_COMMITTER_NAME=osier GIT_COMMITTER_EMAIL=build@osier.invalid
export SOURCE_DATE_EPOCH=0

# 1. Device tree, from Linux plus the device's patches.
linux=/cache/linux-$LINUX_REF
if [ ! -d "$linux/.git" ]; then
	git -c advice.detachedHead=false clone -q --depth 1 --sparse --branch "$LINUX_REF" \
		https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git "$linux"
fi
# Only the files a device tree build reads. include/uapi/linux holds headers that
# include/dt-bindings links to, such as input-event-codes.h.
git -C "$linux" sparse-checkout set arch/arm64/boot/dts/qcom include/dt-bindings \
	include/uapi/linux scripts/dtc/include-prefixes Documentation/devicetree/bindings/arm
git -C "$linux" am --abort >/dev/null 2>&1 || true
git -C "$linux" checkout -q -f --detach "$LINUX_REF"
if ls "$devdir"/linux-patches/*.patch >/dev/null 2>&1; then
	git -C "$linux" am -q "$devdir"/linux-patches/*.patch
fi

dtb=$out/$(basename "$DTS").dtb
rm -f "$dtb" "$out"/*.img "$out/SHA256SUMS" "$out/BUILDINFO"
# Two steps, not a pipe: sh has no pipefail, so a failed cpp would go unnoticed.
cpp -nostdinc -undef -D__DTS__ -x assembler-with-cpp \
	-I "$linux/include" -I "$linux/arch/arm64/boot/dts" -I "$linux/scripts/dtc/include-prefixes" \
	-o /tmp/device.dts "$linux/arch/arm64/boot/dts/$DTS.dts"
dtc -q -@ -I dts -O dtb -o "$dtb" /tmp/device.dts
# The board's compatible string must come through, or the device tree is not this board.
compatible=$(fdtget "$dtb" / compatible)
echo "device tree: $compatible, $(wc -c < "$dtb") bytes"
case "$compatible" in
	*"$DTB_COMPATIBLE"*) ;;
	*) echo "device tree compatible '$compatible' lacks '$DTB_COMPATIBLE'" >&2; exit 1 ;;
esac

# 2. U-Boot, with the generic Snapdragon config and the phone fragment.
uboot=/cache/u-boot-$UBOOT_REF
if [ ! -d "$uboot/.git" ]; then
	git -c advice.detachedHead=false clone -q --depth 1 --branch "$UBOOT_REF" \
		https://source.denx.de/u-boot/u-boot.git "$uboot"
fi
git -C "$uboot" checkout -q -f --detach "$UBOOT_REF"
build=/tmp/u-boot-build
rm -rf "$build"
make -s -C "$uboot" O="$build" qcom_defconfig qcom-phone.config </dev/null >/dev/null
make -s -C "$uboot" O="$build" olddefconfig >/dev/null
make -s -C "$uboot" O="$build" -j"$jobs"

# 3. Boot image: gzipped U-Boot as the kernel, the device tree beside it.
gzip -n -9 -c "$build/u-boot-nodtb.bin" > "$out/u-boot-nodtb.bin.gz"
img=$out/u-boot-$device.img
mkbootimg \
	--header_version "$BOOTIMG_HEADER_VERSION" --pagesize "$BOOTIMG_PAGESIZE" \
	--base "$BOOTIMG_BASE" --kernel_offset "$BOOTIMG_KERNEL_OFFSET" \
	--dtb_offset "$BOOTIMG_DTB_OFFSET" \
	--os_version "$BOOTIMG_OS_VERSION" --os_patch_level "$BOOTIMG_OS_PATCH_LEVEL" \
	--kernel "$out/u-boot-nodtb.bin.gz" --dtb "$dtb" --output "$img"

cd "$out"
sha256sum "$(basename "$img")" "$(basename "$dtb")" > SHA256SUMS
{
	echo "device=$device"
	echo "linux=$LINUX_REF $(git -C "$linux" rev-parse "$LINUX_REF^{commit}")"
	echo "linux-patches=$(cat "$devdir"/linux-patches/*.patch | sha256sum | cut -d' ' -f1)"
	echo "u-boot=$UBOOT_REF $(git -C "$uboot" rev-parse HEAD)"
} > BUILDINFO
cat SHA256SUMS BUILDINFO
