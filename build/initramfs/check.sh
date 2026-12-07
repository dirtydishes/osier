#!/bin/sh
# Fail the build if the Linux shell's initramfs or kernel command line could
# reach the phone's storage. Run by build-in-container.sh on what it packs.
# Usage: check.sh <gen_init_cpio list> <init.c> <U-Boot env> <binary>...
#
# The allowed lists live here, not in the files they check, so editing busybox's
# config or the init can't make the check pass. What it enforces:
# - the initramfs holds /init, /bin/busybox, links to busybox applets on the list
#   below, four empty directories and /dev/console: no other file, no block
#   device node, no fstab;
# - busybox has only the listed applets: none that mounts, writes a disk (dd,
#   mkfs, fdisk, blkdiscard), makes device nodes or loads modules;
# - /init mounts only proc, sysfs, devtmpfs and configfs, through one call;
# - no packed program names a disk device (/dev/sd*, /dev/block, ...);
# - the menu's Linux entry and command line are exactly the ones listed below.
set -eu

list=$1 init=$2 env=$3
shift 3

fail() {
	echo "initramfs check: $*" >&2
	exit 1
}

applets='ash basename cat clear cut date dirname dmesg echo env false find free grep
halt head hexdump id kill less ls lsusb more nproc od pidof poweroff printf ps pwd
readlink reboot reset sed seq sh sleep sort stat tail test top tr true uname uniq
uptime watch wc which'

# 1. Every entry of the cpio list is one this check expects, in its exact form:
# gen_init_cpio reads extra words on a file line as hard links to it.
# words <args>: how many words, in a function so the script's own arguments stay.
words() {
	echo $#
}
seen_init=no seen_busybox=no seen_sh=no
while read -r kind path rest; do
	case "$kind" in
	'' | '#'*) continue ;;
	dir)
		case "$path $rest" in
		"/bin 755 0 0" | "/dev 755 0 0" | "/proc 555 0 0" | "/sys 555 0 0") ;;
		*) fail "unexpected directory entry: $path $rest" ;;
		esac
		;;
	nod)
		[ "$path $rest" = "/dev/console 600 0 0 c 5 1" ] ||
			fail "unexpected device node: $path $rest"
		;;
	file)
		[ "$(words $rest)" = 4 ] && [ "${rest#* }" = "755 0 0" ] ||
			fail "file entry not of the form 'file PATH SOURCE 755 0 0': $path $rest"
		case "$path" in
		/init) seen_init=yes ;;
		/bin/busybox) seen_busybox=yes ;;
		*) fail "unexpected file $path" ;;
		esac
		;;
	slink)
		[ "$rest" = "busybox 777 0 0" ] ||
			fail "link not of the form 'slink /bin/APPLET busybox 777 0 0': $path $rest"
		case "$path" in
		/bin/*) name=${path#/bin/} ;;
		*) fail "link outside /bin: $path" ;;
		esac
		ok=no
		for a in $applets; do
			[ "$name" = "$a" ] && ok=yes
		done
		[ $ok = yes ] || fail "applet $name is not on the allowed list"
		[ "$name" = sh ] && seen_sh=yes
		;;
	*) fail "unexpected entry type $kind ($path)" ;;
	esac
done < "$list"
[ $seen_init = yes ] || fail "no /init"
[ $seen_busybox = yes ] || fail "no /bin/busybox"
[ $seen_sh = yes ] || fail "no /bin/sh, so no console could start a shell"

# 2. /init mounts through one call, from a table of kernel filesystems.
# Outside #include lines the word mount appears once, however it is spaced or
# split: the table's call. Comments and messages in init.c avoid the bare word.
calls=$(grep -v '^#include' "$init" | grep -oE '(^|[^A-Za-z0-9_])mount([^A-Za-z0-9_]|$)' | wc -l | tr -d ' ')
[ "$calls" = 1 ] || fail "init.c names mount $calls times, expected once"
grep -q 'mount(mounts\[i\]\.source' "$init" || fail "init.c's mount call is not the table's"
for word in umount pivot_root chroot mknod syscall SYS_ __NR_ fsopen fsmount fsconfig \
	move_mount open_tree BLK '/dev/sd' '/dev/block' '/dev/mmc'; do
	if grep -qF "$word" "$init"; then
		fail "init.c contains $word"
	fi
done
# The table, from its opening line to its closing "};", must be exactly these
# four entries, one per line: anything else, however it is spelled, fails.
[ "$(grep -c 'mounts\[\] = {$' "$init")" = 1 ] || fail "init.c has no single mounts[] table"
table=$(sed -n '/mounts\[\] = {$/,/^};$/p' "$init" | sed '1d;$d')
expected='	{ "proc", "/proc", "proc" },
	{ "sysfs", "/sys", "sysfs" },
	{ "devtmpfs", "/dev", "devtmpfs" },
	{ "configfs", "/sys/kernel/config", "configfs" },'
[ "$table" = "$expected" ] || fail "init.c's mount table isn't proc, sysfs, devtmpfs and configfs: $table"

# 3. No packed program names a disk device.
[ $# -gt 0 ] || fail "no programs given to scan"
for bin in "$@"; do
	[ -f "$bin" ] || fail "no such program to scan: $bin"
	if grep -aqE '/dev/(sd[a-z]|block|mmcblk|nvme|disk|loop|mtd|ubi|dm-|ram[0-9]|vd[a-z]|hd[a-z])' "$bin"; then
		fail "$(basename "$bin") names a disk device"
	fi
done

# 4. The menu's Linux entry and command line are exactly these: no root=, init=,
# rdinit= or rw, the FIT's hashes always checked, and nothing set between them
# and bootm. Changing either means changing this check too.
expected_args='console=tty0 fbcon=font:TER16x32 clk_ignore_unused pd_ignore_unused'
expected_shell='if setenv verify yes && setenv bootargs ${linux_bootargs} && env exists prevbl_initrd_start_addr && hash -v sha256 ${prevbl_initrd_start_addr} ${linux_fit_size} ${linux_fit_sha256}; then bootm ${prevbl_initrd_start_addr}; else echo Linux shell not started: no FIT, or not the one built with this U-Boot; fi; pause'
[ "$(grep -c '^linux_bootargs=' "$env")" = 1 ] || fail "linux_bootargs is not set exactly once"
[ "$(grep -c '^linux_shell=' "$env")" = 1 ] || fail "linux_shell is not set exactly once"
args=$(sed -n 's/^linux_bootargs=//p' "$env")
shell=$(sed -n 's/^linux_shell=//p' "$env")
[ "$args" = "$expected_args" ] || fail "linux_bootargs is '$args', expected '$expected_args'"
[ "$shell" = "$expected_shell" ] || fail "linux_shell is '$shell', expected '$expected_shell'"
# Outside comments and those two lines, only the menu's read-only "Dump bootargs"
# may mention bootargs or root=, and nothing else may boot an OS.
others=$(grep -vE '^(#|linux_bootargs=|linux_shell=|bootmenu_[0-9]+=Dump bootargs=fdt addr \$fdt_addr_r; fdt print /chosen bootargs; pause$)' "$env" |
	grep -E 'bootargs|root=|(^|[^a-z_])(bootm|booti|bootz|bootefi|bootflow|boota|bootelf|bootvx|go|abootimg)([^a-z_]|$)' || true)
[ -z "$others" ] || fail "the environment sets bootargs or boots something outside linux_shell: $others"
echo "initramfs check: passed"
