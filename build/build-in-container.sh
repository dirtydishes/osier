#!/bin/sh
# Build a U-Boot boot image for one device. Runs inside the osier-build container,
# with the repo at /src, a cache at /cache and output at /out.
# Usage: build-in-container.sh <device>
set -eu

device=$1
devdir=/src/devices/$device
[ -f "$devdir/device.env" ] || { echo "no such device: $device" >&2; exit 1; }

out=/out/$device
img=u-boot-$device.img
mkdir -p "$out"
if [ -L "$out" ]; then
	echo "$out is a symlink" >&2
	exit 1
fi
# Remove this build's own image and records before anything else can fail, so a failed
# run never leaves an older image looking current. build.sh does the same before the
# container is built. Everything is built in a staging folder inside the container and
# renamed into out/ once complete.
rm -f "$out/$img" "$out/u-boot-$device-recovery.img" "$out/SHA256SUMS" "$out/BUILDINFO" \
	"$out/u-boot-nodtb.bin.gz"

. "$devdir/device.env"

# Header v2 carries the device tree in its own section. v0 and v1 need it appended to
# the kernel, which this script does not do yet, so refuse rather than drop it.
if [ "$BOOTIMG_HEADER_VERSION" != 2 ]; then
	echo "$device: boot image header v$BOOTIMG_HEADER_VERSION is not supported yet (only v2)" >&2
	exit 1
fi

dtb_name=$(basename "$DTS").dtb
rm -f "$out/$dtb_name"
jobs=$(nproc)
# Always the cross compiler, on arm64 hosts too: one compiler for every host, so the
# same commit gives the same bytes, and U-Boot embeds the compiler's version string.
cross=aarch64-linux-gnu-
export GIT_AUTHOR_NAME=osier GIT_AUTHOR_EMAIL=build@osier.invalid
export GIT_COMMITTER_NAME=osier GIT_COMMITTER_EMAIL=build@osier.invalid
export SOURCE_DATE_EPOCH=0

# Sources live in the cache as shallow bare repositories, shared by builds and only
# ever added to. Each build extracts what it needs into its own folder inside the
# container: case-sensitive, and private to this build.
work=$(mktemp -d)
stage=$work/stage
mkdir -p "$stage"
git config --global --add safe.directory '*'

# fetch_bare <url> <ref> <cache dir>: clone once, into a temporary folder named for this
# build alone (the script runs as PID 1, so $$ would be the same in every container), then
# rename it into place. A concurrent build that loses the race discards its copy; an
# interrupted clone leaves a stray .tmp folder that blocks nothing.
fetch_bare() {
	[ -d "$3" ] && return 0
	tmp=$(mktemp -d "$3.tmp.XXXXXX")
	git clone -q --bare --depth 1 --branch "$2" "$1" "$tmp"
	mv -T "$tmp" "$3" 2>/dev/null || rm -rf "$tmp"
}

# check_commit <bare repo> <ref> <commit>: the tag must still name the pinned commit, so
# a warm cache and a fresh clone can never build from different sources.
check_commit() {
	got=$(git -C "$1" rev-parse "$2^{commit}")
	if [ "$got" != "$3" ]; then
		echo "$1: $2 is $got, expected $3" >&2
		exit 1
	fi
}

# extract <bare repo> <ref> <dest> [paths...]: no pipe, so a failed archive stops the build.
extract() {
	repo=$1 ref=$2 dest=$3
	shift 3
	git -C "$repo" archive -o "$work/archive.tar" "$ref" "$@"
	mkdir -p "$dest"
	tar -xf "$work/archive.tar" -C "$dest"
	rm -f "$work/archive.tar"
}

# 1. Device tree, from Linux plus the device's patches.
linux_git=/cache/linux-$LINUX_REF.git
fetch_bare https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git "$LINUX_REF" "$linux_git"
check_commit "$linux_git" "$LINUX_REF" "$LINUX_COMMIT"
linux=$work/linux
# Only the files a device tree build reads. input-event-codes.h is the header
# include/dt-bindings/input links to.
extract "$linux_git" "$LINUX_REF" "$linux" arch/arm64/boot/dts/qcom include/dt-bindings \
	include/uapi/linux/input-event-codes.h scripts/dtc/include-prefixes \
	Documentation/devicetree/bindings/arm/qcom.yaml
git -C "$linux" init -q
git -C "$linux" add -A
git -C "$linux" commit -q -m "$LINUX_REF"
if ls "$devdir"/linux-patches/[0-9]* >/dev/null 2>&1; then
	git -C "$linux" am -q "$devdir"/linux-patches/[0-9]*
fi

dtb=$stage/$dtb_name
# Two steps, not a pipe: sh has no pipefail, so a failed cpp would go unnoticed.
cpp -nostdinc -undef -D__DTS__ -x assembler-with-cpp \
	-I "$linux/include" -I "$linux/arch/arm64/boot/dts" -I "$linux/scripts/dtc/include-prefixes" \
	-o "$work/device.dts" "$linux/arch/arm64/boot/dts/$DTS.dts"
dtc -q -@ -I dts -O dtb -o "$dtb" "$work/device.dts"
# The board's compatible string must come through, or the device tree is not this board.
compatible=$(fdtget "$dtb" / compatible)
echo "device tree: $compatible, $(wc -c < "$dtb") bytes"
case "$compatible" in
	*"$DTB_COMPATIBLE"*) ;;
	*) echo "device tree compatible '$compatible' lacks '$DTB_COMPATIBLE'" >&2; exit 1 ;;
esac

# 2. U-Boot, with the generic Snapdragon config and the phone fragment.
uboot_git=/cache/u-boot-$UBOOT_REF.git
fetch_bare https://source.denx.de/u-boot/u-boot.git "$UBOOT_REF" "$uboot_git"
check_commit "$uboot_git" "$UBOOT_REF" "$UBOOT_COMMIT"
uboot=$work/u-boot
extract "$uboot_git" "$UBOOT_REF" "$uboot"
# osier's U-Boot patches (build/u-boot/patches/*.patch), for every device, in name
# order. Each is copied into the build first, and that copy is hashed for BUILDINFO
# and applied, so the record names the bytes the image was built from. The extracted
# tree is no git repository, so git apply works as patch does, but applies each file
# whole or not at all and stops on any line that doesn't match.
: > "$work/u-boot-patches.sum"
mkdir -p "$work/u-boot-patches"
for f in /src/build/u-boot/patches/*.patch; do
	[ -f "$f" ] || continue
	copy=$work/u-boot-patches/$(basename "$f")
	cp "$f" "$copy"
	sha256sum "$copy" > "$work/patch.sum"
	read -r sum _ < "$work/patch.sum"
	echo "u-boot-patch=$(basename "$f") $sum" >> "$work/u-boot-patches.sum"
	git -C "$uboot" apply "$copy"
done
# osier's fragment and environment (build/u-boot/) go where kconfig finds fragments.
mkdir -p "$uboot/board/osier"
cp /src/build/u-boot/osier.config /src/build/u-boot/osier-phone.env "$uboot/board/osier/"
build=$work/u-boot-build
make -s -C "$uboot" O="$build" CROSS_COMPILE="$cross" \
	qcom_defconfig qcom-phone.config osier.config </dev/null >/dev/null
make -s -C "$uboot" O="$build" CROSS_COMPILE="$cross" olddefconfig >/dev/null
# The safety settings are listed here, not read from osier.config, so an emptied or
# edited fragment can't make the check pass. Each must be in the final .config.
for line in \
	'CONFIG_ENV_DEFAULT_ENV_TEXT_FILE="board/osier/osier-phone.env"' \
	'CONFIG_EFI_VARIABLE_NO_STORE=y' \
	'# CONFIG_EFI_VARIABLE_FILE_STORE is not set' \
	'# CONFIG_EFI_CAPSULE_ON_DISK is not set' \
	'# CONFIG_FASTBOOT_OEM_RUN is not set' \
	'# CONFIG_FASTBOOT_CMD_OEM_CONSOLE is not set' \
	'# CONFIG_FASTBOOT_UUU_SUPPORT is not set' \
	'# CONFIG_FASTBOOT_FLASH_BLOCK is not set'
do
	if ! grep -qxF "$line" "$build/.config"; then
		echo "U-Boot config lacks: $line" >&2
		exit 1
	fi
done
make -s -C "$uboot" O="$build" CROSS_COMPILE="$cross" -j"$jobs"

# 3. Boot image: gzipped U-Boot as the kernel, the device tree beside it.
gzip -n -9 -c "$build/u-boot-nodtb.bin" > "$work/u-boot-nodtb.bin.gz"
mkbootimg \
	--header_version "$BOOTIMG_HEADER_VERSION" --pagesize "$BOOTIMG_PAGESIZE" \
	--base "$BOOTIMG_BASE" --kernel_offset "$BOOTIMG_KERNEL_OFFSET" \
	--dtb_offset "$BOOTIMG_DTB_OFFSET" \
	--os_version "$BOOTIMG_OS_VERSION" --os_patch_level "$BOOTIMG_OS_PATCH_LEVEL" \
	--kernel "$work/u-boot-nodtb.bin.gz" --dtb "$dtb" --output "$stage/$img"

# 4. Recovery image, for devices with a recovery-dtbo/ folder: the boot image plus a
# recovery_dtbo, a table of the overlays there in name order. In recovery mode ABL
# merges one of them into the device tree, and refuses to start the image if it can't.
products="$img $dtb_name"
recovery_img=
if ls "$devdir"/recovery-dtbo/*.dts >/dev/null 2>&1; then
	mkdir -p "$work/recovery-dtbo"
	model=$(fdtget "$dtb" / model)
	for f in "$devdir"/recovery-dtbo/*.dts; do
		o=$work/recovery-dtbo/$(basename "$f" .dts).dtbo
		dtc -q -I dts -O dtb -o "$o" "$f"
		# ABL's libufdt copies root properties the device tree already has, and refuses an
		# overlay without /__fixups__ or with a fixup the device tree has no symbol for.
		if [ "$(fdtget "$o" / model)" != "$model" ] ||
			[ "$(fdtget "$o" / compatible)" != "$compatible" ]; then
			echo "$f: model or compatible differs from the device tree's" >&2
			exit 1
		fi
		fixups=$(fdtget -p "$o" /__fixups__ 2>/dev/null) || fixups=
		if [ -z "$fixups" ]; then
			echo "$f: no /__fixups__; ABL would refuse it" >&2
			exit 1
		fi
		for s in $fixups; do
			if [ "$(fdtget -d '' "$dtb" /__symbols__ "$s")" = "" ]; then
				echo "$f: the device tree has no symbol $s; ABL would refuse it" >&2
				exit 1
			fi
		done
	done
	python3 -I /src/build/mkdtboimg.py "$work/recovery-dtbo.img" "$work"/recovery-dtbo/*.dtbo
	recovery_img=u-boot-$device-recovery.img
	mkbootimg \
		--header_version "$BOOTIMG_HEADER_VERSION" --pagesize "$BOOTIMG_PAGESIZE" \
		--base "$BOOTIMG_BASE" --kernel_offset "$BOOTIMG_KERNEL_OFFSET" \
		--dtb_offset "$BOOTIMG_DTB_OFFSET" \
		--os_version "$BOOTIMG_OS_VERSION" --os_patch_level "$BOOTIMG_OS_PATCH_LEVEL" \
		--kernel "$work/u-boot-nodtb.bin.gz" --dtb "$dtb" \
		--recovery_dtbo "$work/recovery-dtbo.img" --output "$stage/$recovery_img"
	products="$products $recovery_img"
fi

cd "$stage"
# shellcheck disable=SC2086 # file names without spaces
sha256sum $products > SHA256SUMS
# Each value is taken in its own assignment first, so set -e stops the build if any
# command fails; inside echo or a pipe, a failure would be hidden.
gcc_version=$("${cross}gcc" -dumpfullversion)
gcc_package=$(dpkg-query -W -f '${Version}' gcc-aarch64-linux-gnu)
dtc_package=$(dpkg-query -W -f '${Version}' device-tree-compiler)
mkbootimg_package=$(dpkg-query -W -f '${Version}' mkbootimg)
{
	echo "device=$device"
	echo "linux=$LINUX_REF $LINUX_COMMIT"
	echo "u-boot=$UBOOT_REF $UBOOT_COMMIT"
	echo "debian-snapshot=$OSIER_SNAPSHOT"
	echo "compiler=$gcc_version ($gcc_package)"
	echo "dtc=$dtc_package"
	echo "mkbootimg=$mkbootimg_package"
} > BUILDINFO
# One line per patch file, when the device has any.
for f in "$devdir"/linux-patches/[0-9]*; do
	[ -f "$f" ] || continue
	sha256sum "$f" > "$work/patch.sum"
	read -r sum _ < "$work/patch.sum"
	echo "patch=$(basename "$f") $sum" >> BUILDINFO
done
cat "$work/u-boot-patches.sum" >> BUILDINFO
# One line per recovery overlay source, when the device has any.
for f in "$devdir"/recovery-dtbo/*.dts; do
	[ -f "$f" ] || continue
	sha256sum "$f" > "$work/patch.sum"
	read -r sum _ < "$work/patch.sum"
	echo "recovery-dtbo=$(basename "$f") $sum" >> BUILDINFO
done

# Publish each file through a temporary file only this build can have created
# (mktemp opens it exclusively, so a link planted in out/ is never followed), then
# rename it over the final name, which replaces a link there rather than its target.
# out/ only ever holds whole files under their final names. The boot image goes last.
# shellcheck disable=SC2086 # recovery_img is empty or one name without spaces
for f in BUILDINFO "$dtb_name" SHA256SUMS $recovery_img "$img"; do
	tmp=$(mktemp "$out/.$f.XXXXXX")
	cat "$f" > "$tmp"
	chmod 644 "$tmp"
	# -T: rename onto the name itself, even if a link to a folder sits there.
	mv -fT "$tmp" "$out/$f"
done
cat SHA256SUMS BUILDINFO
cd /
rm -rf "$work"
