#!/bin/sh
# Build a U-Boot boot image for one device, with osier's Linux shell in its ramdisk
# section. Runs inside the osier-build container, with the repo at /src, a cache at
# /cache and output at /out.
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
# Builds of the same device take turns: each holds this lock from here until it exits,
# so no build removes or replaces files another is publishing. Another device's build
# doesn't wait.
exec 9> "/out/.$device.lock"
flock 9
# Remove this build's own image and records before anything else can fail, so a failed
# run never leaves an older image looking current. build.sh removes SHA256SUMS before
# the container is built. Everything is built in a staging folder inside the container
# and renamed into out/ once complete.
rm -f "$out/SHA256SUMS"
rm -f "$out/$img" "$out/u-boot-$device-recovery.img" "$out/BUILDINFO" \
	"$out/u-boot-nodtb.bin.gz" "$out/linux-$device.config"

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
export KBUILD_BUILD_TIMESTAMP=@0 KBUILD_BUILD_USER=osier KBUILD_BUILD_HOST=osier
export KBUILD_BUILD_VERSION=1
# The boot and recovery partitions of the phones osier supports are 96 MiB or more.
max_image_size=$((96 * 1024 * 1024))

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

# 1. Device tree, from Linux plus the device's patches. The whole tree, since step 3
# builds the kernel from it.
linux_git=/cache/linux-$LINUX_REF.git
fetch_bare https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git "$LINUX_REF" "$linux_git"
check_commit "$linux_git" "$LINUX_REF" "$LINUX_COMMIT"
linux=$work/linux
extract "$linux_git" "$LINUX_REF" "$linux"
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
# U-Boot imports environment variables from a /config/environment node, which the
# environment check below wouldn't see; the device tree must have no /config.
root_nodes=$(fdtget -l "$dtb" /)
case "
$root_nodes
" in
	*"
config
"*) echo "the device tree has a /config node" >&2; exit 1 ;;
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
	'# CONFIG_EFI_RUNTIME_UPDATE_CAPSULE is not set' \
	'# CONFIG_FASTBOOT_OEM_RUN is not set' \
	'# CONFIG_FASTBOOT_CMD_OEM_CONSOLE is not set' \
	'# CONFIG_FASTBOOT_UUU_SUPPORT is not set' \
	'# CONFIG_FASTBOOT_FLASH_BLOCK is not set' \
	'CONFIG_CMD_HASH=y' \
	'CONFIG_HASH_VERIFY=y'
do
	if ! grep -qxF "$line" "$build/.config"; then
		echo "U-Boot config lacks: $line" >&2
		exit 1
	fi
done
make -s -C "$uboot" O="$build" CROSS_COMPILE="$cross" -j"$jobs"
# Capsule support, by whatever selects it, makes board_late_init() probe UFS at every
# start (arch/arm/mach-snapdragon/capsule_update.c). It has no prompt, so kconfig may
# leave it out of .config when off: check the setting and the object it builds.
if grep -q '^CONFIG_EFI_HAVE_CAPSULE_SUPPORT=y$' "$build/.config" ||
	[ -e "$build/arch/arm/mach-snapdragon/capsule_update.o" ]; then
	echo "U-Boot has capsule support, which probes UFS at every start" >&2
	exit 1
fi

# check_config <.config> <fragment>...: every setting line of each fragment must be
# in the final .config, so a setting kconfig dropped stops the build.
check_config() {
	cfg=$1
	shift
	for frag in "$@"; do
		grep -E '^(CONFIG_|# CONFIG_)' "$frag" > "$work/frag.lines"
		while IFS= read -r line; do
			if ! grep -qxF "$line" "$cfg"; then
				echo "$(basename "$cfg") lacks, from $frag: $line" >&2
				exit 1
			fi
		done < "$work/frag.lines"
	done
}

# 3. Linux, for the menu's "Linux shell": arm64 defconfig with every module turned
# off, then osier's settings and the device's. Only Image is built, and the kernel
# can't load modules.
kbuild=$work/linux-build
kmake="make -s -C $linux O=$kbuild ARCH=arm64 CROSS_COMPILE=$cross"
$kmake defconfig </dev/null >/dev/null
$kmake mod2noconfig </dev/null >/dev/null
"$linux/scripts/kconfig/merge_config.sh" -m -O "$kbuild" "$kbuild/.config" \
	/src/build/linux/osier.config "$devdir/linux.config" >/dev/null
$kmake olddefconfig </dev/null >/dev/null
# Then shut the doors a root shell could use to reach hardware the kernel has no
# driver for: /dev/mem and /dev/port (raw device registers, the UFS controller's
# among them), module loading, and kexec, which would start another kernel with
# whatever drivers it likes (busybox's sed -i can write any file, executable
# included). Hibernation goes too: it writes memory to a disk. MODULES goes off
# only now, once no driver is left as a module: switched off earlier, kconfig
# would build every module in.
if grep -q '=m$' "$kbuild/.config"; then
	echo "kernel config still has modules:" >&2
	grep '=m$' "$kbuild/.config" >&2
	exit 1
fi
"$linux/scripts/config" --file "$kbuild/.config" -d MODULES -d DEVMEM -d DEVPORT \
	-d KEXEC -d KEXEC_FILE -d CRASH_DUMP -d HIBERNATION
$kmake olddefconfig </dev/null >/dev/null
check_config "$kbuild/.config" /src/build/linux/osier.config "$devdir/linux.config"
# Listed here, not read from a fragment, so an edited fragment can't drop them.
for line in \
	'# CONFIG_MODULES is not set' \
	'# CONFIG_DEVMEM is not set' \
	'# CONFIG_DEVPORT is not set' \
	'# CONFIG_KEXEC is not set' \
	'# CONFIG_KEXEC_FILE is not set' \
	'# CONFIG_HIBERNATION is not set' \
	'# CONFIG_SCSI_UFSHCD is not set' \
	'# CONFIG_MMC is not set' \
	'CONFIG_BLK_DEV_INITRD=y' \
	'CONFIG_CMDLINE=""' \
	'CONFIG_INITRAMFS_SOURCE=""'
do
	if ! grep -qxF "$line" "$kbuild/.config"; then
		echo "Linux config lacks: $line" >&2
		exit 1
	fi
done
# No UFS or MMC driver built in by any other name, and no command line built
# into the kernel that could add to or replace the menu's.
if grep -E '^CONFIG_((SCSI_UFS|MMC)[A-Z0-9_]*|CMDLINE_(FORCE|EXTEND))=y$' "$kbuild/.config"; then
	echo "Linux config has a setting it must not (above)" >&2
	exit 1
fi
$kmake -j"$jobs" Image
gzip -n -9 -c "$kbuild/arch/arm64/boot/Image" > "$work/Image.gz"
cp "$kbuild/.config" "$stage/linux-$device.config"

# 4. busybox, with only the applets in build/initramfs/busybox.config. The release
# tarball is cached once and checked against its SHA-256 on every build.
. /src/build/initramfs/busybox.env
busybox_tar=/cache/busybox-$BUSYBOX_VERSION.tar.bz2
if [ ! -f "$busybox_tar" ]; then
	tmp=$(mktemp "$busybox_tar.tmp.XXXXXX")
	python3 -c 'import sys, urllib.request; urllib.request.urlretrieve(sys.argv[1], sys.argv[2])' \
		"$BUSYBOX_URL" "$tmp"
	mv "$tmp" "$busybox_tar"
fi
echo "$BUSYBOX_SHA256  $busybox_tar" > "$work/busybox.sum"
sha256sum -c --quiet "$work/busybox.sum"
tar -xjf "$busybox_tar" -C "$work"
busybox=$work/busybox-$BUSYBOX_VERSION
bbmake="make -s -C $busybox CROSS_COMPILE=$cross"
# busybox's kconfig won't reassign a symbol already in .config, so the fragment's
# symbols are dropped from allnoconfig's output before the fragment is appended.
$bbmake allnoconfig </dev/null >/dev/null
sed -nE 's/^(# )?(CONFIG_[A-Za-z0-9_]+)( is not set|=.*)$/^(# )?\2( is not set|=)/p' \
	/src/build/initramfs/busybox.config > "$work/busybox.drop"
grep -vEf "$work/busybox.drop" "$busybox/.config" > "$work/busybox.config"
cat /src/build/initramfs/busybox.config >> "$work/busybox.config"
cp "$work/busybox.config" "$busybox/.config"
# oldconfig asks about nothing new here; the empty answers are only a guard, and
# check_config below catches any setting it changed.
yes '' | $bbmake oldconfig >/dev/null
check_config "$busybox/.config" /src/build/initramfs/busybox.config
$bbmake -j"$jobs" busybox busybox.links >/dev/null
"${cross}strip" "$busybox/busybox"

# 5. /init and the initramfs. The list names every entry with its owner and mode,
# and gen_init_cpio stamps each with time 0, so the archive is the same each build.
# Compiled to an object first, so the check reads the code that gets linked.
"${cross}gcc" -Os -Wall -Wextra -Werror -c -o "$work/init.o" /src/build/initramfs/init.c
"${cross}gcc" -static -o "$work/init" "$work/init.o"
"${cross}strip" "$work/init"
list=$work/initramfs.list
{
	echo "dir /bin 755 0 0"
	echo "dir /dev 755 0 0"
	echo "nod /dev/console 600 0 0 c 5 1"
	echo "dir /proc 555 0 0"
	echo "dir /sys 555 0 0"
	echo "file /init $work/init 755 0 0"
	echo "file /bin/busybox $busybox/busybox 755 0 0"
	sed 's|.*/||' "$busybox/busybox.links" | LC_ALL=C sort -u |
		sed 's|^\(.*\)$|slink /bin/\1 busybox 777 0 0|'
} > "$list"
CROSS_COMPILE=$cross /src/build/initramfs/check.sh "$list" /src/build/initramfs/init.c \
	"$work/init.o" "$work/init" "$busybox/busybox"
"$kbuild/usr/gen_init_cpio" -t 0 "$list" > "$work/initramfs.cpio"
gzip -n -9 -c "$work/initramfs.cpio" > "$work/initramfs.cpio.gz"

# 6. The FIT: kernel, initramfs and the device tree from step 1.
fit=$work/fit
mkdir -p "$fit"
cp "$work/Image.gz" "$work/initramfs.cpio.gz" "$fit/"
cp "$dtb" "$fit/device.dtb"
cp /src/build/linux/linux-shell.its "$fit/"
(cd "$fit" && "$build/tools/mkimage" -q -f linux-shell.its linux-shell.itb)
# bootm passes an image that has no hash node, so check the FIT has exactly these
# three images and one configuration, and that each image's SHA-256 node matches
# its data.
itb=$fit/linux-shell.itb
[ "$(fdtget -l "$itb" /images | tr '\n' ' ')" = "kernel ramdisk fdt " ] ||
	{ echo "FIT images aren't kernel, ramdisk, fdt" >&2; exit 1; }
[ "$(fdtget -l "$itb" /configurations | tr '\n' ' ')" = "shell " ] &&
	[ "$(fdtget "$itb" /configurations default)" = shell ] ||
	{ echo "FIT configurations aren't just the default 'shell'" >&2; exit 1; }
index=0
for part in kernel ramdisk fdt; do
	[ "$(fdtget "$itb" "/configurations/shell" "$part")" = "$part" ] ||
		{ echo "FIT configuration 'shell' doesn't use image $part" >&2; exit 1; }
	[ "$(fdtget -l "$itb" "/images/$part")" = hash ] &&
		[ "$(fdtget "$itb" "/images/$part/hash" algo)" = sha256 ] ||
		{ echo "FIT image $part has no single sha256 hash node" >&2; exit 1; }
	"$build/tools/dumpimage" -T flat_dt -p "$index" -o "$work/fit-part" "$itb" >/dev/null
	sha256sum "$work/fit-part" > "$work/fit-part.sum"
	read -r want _ < "$work/fit-part.sum"
	bytes=$(fdtget -t bx "$itb" "/images/$part/hash" value)
	got=
	for b in $bytes; do
		got=$got$(printf '%02x' "0x$b")
	done
	[ "$got" = "$want" ] ||
		{ echo "FIT image $part: hash node $got, data $want" >&2; exit 1; }
	index=$((index + 1))
done

# ABL loads the ramdisk section (this FIT) at the top of the region it reserves for
# the kernel, the device tree in the 2 MiB below it, and U-Boot from the bottom; in
# Qualcomm's SM8250 ABL that region is 86 MiB unless the firmware reports another
# size (RamdiskEndAddress, QcomModulePkg.dec; BootLinux.c, UpdateBootParams). The
# recovery_dtbo is read into a buffer of its own. Owners porting Linux to the 8 Pro
# report OnePlus's ABL refusing images over about 43 MiB, so the FIT stays under
# 40 MiB, which leaves U-Boot and the device tree room either way.
max_fit_size=$((40 * 1024 * 1024))
if [ "$(wc -c < "$fit/linux-shell.itb")" -gt "$max_fit_size" ]; then
	echo "the FIT is $(wc -c < "$fit/linux-shell.itb") bytes, over $max_fit_size" >&2
	exit 1
fi

# Pin the FIT in U-Boot's environment, so "Linux shell" boots only this FIT: the
# entry runs hash -v on the ramdisk section against these before bootm. U-Boot
# is built again with them; only the environment changes.
fit_size=$(wc -c < "$fit/linux-shell.itb")
sha256sum "$fit/linux-shell.itb" > "$work/fit.sum"
read -r fit_sha256 _ < "$work/fit.sum"
{
	echo
	echo "# Added by the build: the FIT in this image's ramdisk section."
	printf 'linux_fit_size=0x%x\n' "$fit_size"
	echo "linux_fit_sha256=$fit_sha256"
} >> "$uboot/board/osier/osier-phone.env"
make -s -C "$uboot" O="$build" CROSS_COMPILE="$cross" -j"$jobs"
# Check the environment as U-Boot will hold it: its generated header, decoded to
# one name=value per line.
python3 -c 'import re, sys
data = open(sys.argv[1]).read()
raw = bytes(int(x, 16) for x in re.findall(r"0x([0-9a-fA-F]{2})", data))
sys.stdout.write(raw.replace(b"\0", b"\n").decode())' \
	"$build/include/generated/defaultenv_autogenerated.h" > "$work/env.list"
/src/build/u-boot/check-env.sh "$work/env.list" "$(printf '0x%x' "$fit_size")" "$fit_sha256"

# 7. Boot image: gzipped U-Boot as the kernel, the device tree beside it, and the
# FIT as the ramdisk.
gzip -n -9 -c "$build/u-boot-nodtb.bin" > "$work/u-boot-nodtb.bin.gz"
# mkimg <arguments>: mkbootimg with everything the boot and recovery images share, so
# the two can differ only in what each call adds.
mkimg() {
	mkbootimg \
		--header_version "$BOOTIMG_HEADER_VERSION" --pagesize "$BOOTIMG_PAGESIZE" \
		--base "$BOOTIMG_BASE" --kernel_offset "$BOOTIMG_KERNEL_OFFSET" \
		--dtb_offset "$BOOTIMG_DTB_OFFSET" \
		--os_version "$BOOTIMG_OS_VERSION" --os_patch_level "$BOOTIMG_OS_PATCH_LEVEL" \
		--kernel "$work/u-boot-nodtb.bin.gz" --dtb "$dtb" \
		--ramdisk "$fit/linux-shell.itb" "$@"
}
mkimg --output "$stage/$img"
size=$(wc -c < "$stage/$img")
if [ "$size" -gt "$max_image_size" ]; then
	echo "$img is $size bytes, over the $max_image_size of a boot partition" >&2
	exit 1
fi
echo "boot image: $size bytes (FIT $(wc -c < "$fit/linux-shell.itb"), kernel $(wc -c < "$work/Image.gz"), initramfs $(wc -c < "$work/initramfs.cpio.gz"))"

# 8. Recovery image, for devices with a recovery-dtbo/ folder: the boot image, Linux
# shell included, plus a recovery_dtbo, a table of the overlays there in name order. In recovery mode ABL
# merges one of them into the device tree, and refuses to start the image if it can't.
products="$img $dtb_name linux-$device.config"
recovery_img=
# A device that pins its overlays (RECOVERY_DTBO_IDS in device.env) must have them,
# and overlays must come with their pin.
if ls "$devdir"/recovery-dtbo/*.dts >/dev/null 2>&1; then
	[ -n "${RECOVERY_DTBO_IDS:-}" ] ||
		{ echo "$device has recovery-dtbo/ but no RECOVERY_DTBO_IDS" >&2; exit 1; }
elif [ -n "${RECOVERY_DTBO_IDS:-}" ]; then
	echo "$device sets RECOVERY_DTBO_IDS but has no recovery-dtbo/*.dts" >&2
	exit 1
fi
if [ -n "${RECOVERY_DTBO_IDS:-}" ]; then
	mkdir -p "$work/recovery-dtbo"
	for f in "$devdir"/recovery-dtbo/*.dts; do
		o=$work/recovery-dtbo/$(basename "$f" .dts).dtbo
		dtc -q -I dts -O dtb -o "$o" "$f"
		# ABL's libufdt copies root properties the device tree already has, and refuses an
		# overlay without /__fixups__ or with a fixup the device tree has no symbol for.
		# Compared as bytes: as text, fdtget prints a list of strings and one string
		# holding the same words alike.
		if [ "$(fdtget -t bx "$o" / model)" != "$(fdtget -t bx "$dtb" / model)" ] ||
			[ "$(fdtget -t bx "$o" / compatible)" != "$(fdtget -t bx "$dtb" / compatible)" ]; then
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
		board_id=$(fdtget -t x "$o" / qcom,board-id)
		dtsi_no=$(fdtget -t x "$o" / oplus,dtsi_no)
		pcb_range=$(fdtget -t x "$o" / oplus,pcb_range)
		echo "$board_id;$dtsi_no;$pcb_range" >> "$work/recovery-dtbo.ids"
	done
	printf '%s\n' "$RECOVERY_DTBO_IDS" > "$work/recovery-dtbo.want"
	if ! cmp -s "$work/recovery-dtbo.ids" "$work/recovery-dtbo.want"; then
		echo "recovery-dtbo/ holds these entries:" >&2
		cat "$work/recovery-dtbo.ids" >&2
		echo "device.env's RECOVERY_DTBO_IDS names these:" >&2
		cat "$work/recovery-dtbo.want" >&2
		exit 1
	fi
	# Then apply each overlay to the device tree with ABL's own libufdt, as ABL does in
	# recovery mode. Only that library is fetched: a shallow clone without file contents,
	# whose LibUfdt files are fetched once, before the clone goes into the cache.
	. /src/build/ufdt/abl.env
	abl_git=/cache/abl-$ABL_REF.git
	if [ ! -d "$abl_git" ]; then
		tmp=$(mktemp -d "$abl_git.tmp.XXXXXX")
		git clone -q --bare --depth 1 --filter=blob:none --branch "$ABL_REF" "$ABL_URL" "$tmp"
		# Read only to fetch LibUfdt's files into the clone; extract below unpacks them.
		git -C "$tmp" archive -o /dev/null "$ABL_REF" EmbeddedPkg/Library/LibUfdt
		mv -T "$tmp" "$abl_git" 2>/dev/null || rm -rf "$tmp"
	fi
	check_commit "$abl_git" "$ABL_REF" "$ABL_COMMIT"
	ufdt=$work/abl/EmbeddedPkg/Library/LibUfdt
	extract "$abl_git" "$ABL_REF" "$work/abl" EmbeddedPkg/Library/LibUfdt
	libfdt=$uboot/scripts/dtc/libfdt
	gcc -O1 -w -include /src/build/ufdt/shim.h -I"$libfdt" -I"$ufdt" -I"$ufdt/include" \
		-I"$ufdt/sysdeps/include" -o "$work/ufdt-apply" /src/build/ufdt/apply.c \
		"$ufdt/ufdt_convert.c" "$ufdt/ufdt_node.c" "$ufdt/ufdt_node_dict.c" \
		"$ufdt/ufdt_overlay.c" "$ufdt/sysdeps/libufdt_sysdeps_posix.c" \
		"$libfdt/fdt.c" "$libfdt/fdt_ro.c" "$libfdt/fdt_rw.c" "$libfdt/fdt_wip.c" \
		"$libfdt/fdt_sw.c" "$libfdt/fdt_strerror.c" "$libfdt/fdt_addresses.c"
	# Each overlay must have one shape: osier's model and compatible, the three
	# selection ids, and one fragment on a label of the device tree that adds only the
	# marker osier,recovery-dtbo = "applied". Applied by ABL's libufdt, it must give
	# exactly the device tree with those root properties and that marker, and nothing
	# else; compared as sorted source, so order doesn't matter.
	dtc -q -s -I dtb -O dts -o "$work/base.dts" "$dtb"
	if grep -qF 'osier,recovery-dtbo' "$work/base.dts"; then
		echo "the device tree already has osier,recovery-dtbo" >&2
		exit 1
	fi
	for o in "$work"/recovery-dtbo/*.dtbo; do
		n=$(basename "$o" .dtbo)
		shape="$(fdtget -p "$o" / | tr '\n' ' ')/ $(fdtget -l "$o" / | tr '\n' ' ')/"
		shape="$shape $(fdtget -p "$o" /fragment@0 | tr '\n' ' ')/"
		shape="$shape $(fdtget -l "$o" /fragment@0 | tr '\n' ' ')/"
		shape="$shape $(fdtget -p "$o" /fragment@0/__overlay__ | tr '\n' ' ')/"
		shape="$shape $(fdtget -l "$o" /fragment@0/__overlay__ | tr '\n' ' ')/"
		shape="$shape $(fdtget -p "$o" /__fixups__ | wc -l | tr -d ' ') fixup/"
		want_shape="model compatible qcom,board-id oplus,dtsi_no oplus,pcb_range / fragment@0 __fixups__ / target / __overlay__ / osier,recovery-dtbo / / 1 fixup/"
		if [ "$shape" != "$want_shape" ] ||
			[ "$(fdtget "$o" /fragment@0/__overlay__ osier,recovery-dtbo)" != applied ]; then
			echo "$n: not the one shape osier's overlays have ($shape)" >&2
			exit 1
		fi
		label=$(fdtget -p "$o" /__fixups__)
		[ "$(fdtget "$o" /__fixups__ "$label")" = "/fragment@0:target:0" ] ||
			{ echo "$n: its fixup isn't its fragment's target" >&2; exit 1; }
		merged=$work/merged-$n.dtb
		if ! "$work/ufdt-apply" "$dtb" "$o" "$merged"; then
			echo "$n: ABL's libufdt refuses it" >&2
			exit 1
		fi
		expect=$work/expect-$n.dtb
		cp "$dtb" "$expect"
		for p in model compatible qcom,board-id oplus,dtsi_no oplus,pcb_range; do
			# shellcheck disable=SC2046 # one word per byte
			fdtput -t bx "$expect" / "$p" $(fdtget -t bx "$o" / "$p")
		done
		fdtput -t s "$expect" "$(fdtget "$dtb" /__symbols__ "$label")" \
			osier,recovery-dtbo applied
		dtc -q -s -I dtb -O dts -o "$merged.dts" "$merged"
		dtc -q -s -I dtb -O dts -o "$expect.dts" "$expect"
		if ! cmp -s "$merged.dts" "$expect.dts"; then
			echo "$n: applied, the tree differs from the device tree beyond its ids and marker:" >&2
			diff "$expect.dts" "$merged.dts" >&2 || true
			exit 1
		fi
		# ABL places the merged tree in the 2 MiB and one page below the ramdisk, and
		# refuses a larger one (ApplyOverlay, BootLinux.c).
		merged_size=$(python3 -I -c 'import struct, sys
print(struct.unpack(">I", open(sys.argv[1], "rb").read()[4:8])[0])' "$merged")
		if [ "$merged_size" -gt $((2 * 1024 * 1024 + BOOTIMG_PAGESIZE)) ]; then
			echo "$n: the merged tree is $merged_size bytes, over ABL's 2 MiB and a page" >&2
			exit 1
		fi
		echo "recovery overlay $n: ABL's libufdt applies it, adding only its ids and marker ($merged_size bytes)"
	done
	python3 -I /src/build/mkdtboimg.py "$work/recovery-dtbo.img" "$work"/recovery-dtbo/*.dtbo
	# ABL refuses a recovery_dtbo over 24 MiB, rounded up to a page (DTBO_MAX_SIZE_ALLOWED,
	# CheckImageHeader in BootLinux.c).
	dtbo_size=$(wc -c < "$work/recovery-dtbo.img")
	dtbo_pages=$(((dtbo_size + BOOTIMG_PAGESIZE - 1) / BOOTIMG_PAGESIZE))
	if [ $((dtbo_pages * BOOTIMG_PAGESIZE)) -gt $((24 * 1024 * 1024)) ]; then
		echo "the recovery_dtbo is $dtbo_size bytes, over ABL's 24 MiB" >&2
		exit 1
	fi
	recovery_img=u-boot-$device-recovery.img
	mkimg --recovery_dtbo "$work/recovery-dtbo.img" --output "$stage/$recovery_img"
	size=$(wc -c < "$stage/$recovery_img")
	if [ "$size" -gt "$max_image_size" ]; then
		echo "$recovery_img is $size bytes, over the $max_image_size of a recovery partition" >&2
		exit 1
	fi
	# The two images must differ only by the recovery_dtbo: same header fields, U-Boot,
	# device tree and FIT, so the FIT pin in U-Boot's environment holds for both. The
	# header, as unpack_bootimg prints it, may differ only in the recovery_dtbo's size
	# and offset.
	unpack_bootimg --boot_img "$stage/$img" --out "$work/unpack-boot" > "$work/header-boot.raw"
	unpack_bootimg --boot_img "$stage/$recovery_img" --out "$work/unpack-recovery" \
		> "$work/header-recovery.raw"
	for h in boot recovery; do
		grep -v '^recovery dtbo ' "$work/header-$h.raw" > "$work/header-$h.txt"
	done
	if ! cmp -s "$work/header-boot.txt" "$work/header-recovery.txt"; then
		echo "$recovery_img's header differs from $img's beyond the recovery_dtbo:" >&2
		diff "$work/header-boot.txt" "$work/header-recovery.txt" >&2 || true
		exit 1
	fi
	for part in kernel ramdisk dtb; do
		cmp -s "$work/unpack-boot/$part" "$work/unpack-recovery/$part" ||
			{ echo "$recovery_img: $part differs from $img's" >&2; exit 1; }
	done
	cmp -s "$work/unpack-recovery/recovery_dtbo" "$work/recovery-dtbo.img" ||
		{ echo "$recovery_img: recovery_dtbo isn't the table built" >&2; exit 1; }
	[ ! -e "$work/unpack-boot/recovery_dtbo" ] || [ ! -s "$work/unpack-boot/recovery_dtbo" ] ||
		{ echo "$img has a recovery_dtbo" >&2; exit 1; }
	echo "recovery image: $size bytes"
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
	echo "busybox=$BUSYBOX_VERSION $BUSYBOX_SHA256"
} > BUILDINFO
# One line per patch file, when the device has any.
for f in "$devdir"/linux-patches/[0-9]*; do
	[ -f "$f" ] || continue
	sha256sum "$f" > "$work/patch.sum"
	read -r sum _ < "$work/patch.sum"
	echo "patch=$(basename "$f") $sum" >> BUILDINFO
done
cat "$work/u-boot-patches.sum" >> BUILDINFO
# ABL's libufdt, when the build checked recovery overlays with it.
if [ -n "$recovery_img" ]; then
	echo "abl-libufdt=$ABL_REF $ABL_COMMIT" >> BUILDINFO
fi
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
# Every file is copied first and renamed only once all copies are whole; a failed
# copy removes this build's temporary files (only those: another build of the same
# device may be publishing beside it). SHA256SUMS is renamed last: out/ holds a
# SHA256SUMS only beside every file it names, so a set whose publishing stopped
# part way fails `sha256sum -c` rather than passing with a file missing.
files="BUILDINFO $dtb_name linux-$device.config $recovery_img $img SHA256SUMS"
: > "$work/publish.list"
trap 'while read -r t _; do rm -f "$t"; done < "$work/publish.list"' EXIT
# shellcheck disable=SC2086 # names without spaces; recovery_img may be empty
for f in $files; do
	tmp=$(mktemp "$out/.$f.XXXXXX")
	echo "$tmp $f" >> "$work/publish.list"
	cat "$f" > "$tmp"
	chmod 644 "$tmp"
done
while read -r tmp f; do
	# -T: rename onto the name itself, even if a link to a folder sits there.
	mv -fT "$tmp" "$out/$f"
done < "$work/publish.list"
trap - EXIT
cat SHA256SUMS BUILDINFO
cd /
rm -rf "$work"
