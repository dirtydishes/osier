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
# - the menu passes Linux no root=, init= or rw.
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
calls=$(grep -o 'mount(' "$init" | wc -l | tr -d ' ')
[ "$calls" = 1 ] || fail "init.c calls mount( $calls times, expected once"
grep -q 'mount(mounts\[i\]\.source' "$init" || fail "init.c's mount call is not the table's"
for word in umount pivot_root chroot mknod 'syscall(' BLK '/dev/sd' '/dev/block' '/dev/mmc'; do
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

# 4. The menu's kernel command line mounts no root and asks for nothing writable.
args=$(sed -n 's/^linux_bootargs=//p' "$env")
[ -n "$args" ] || fail "the environment has no linux_bootargs"
for a in $args; do
	case "$a" in
	root=* | init=* | rw | rootwait | nfsroot=* | resume=*) fail "linux_bootargs has $a" ;;
	esac
done
# Outside comments, only linux_bootargs, the entry that passes it, and the menu's
# read-only "Dump bootargs" may mention bootargs or root=.
others=$(grep -vE '^(#|linux_bootargs=|linux_shell=setenv verify yes; setenv bootargs \$\{linux_bootargs\}; |bootmenu_[0-9]+=Dump bootargs=fdt addr)' "$env" |
	grep -E 'bootargs|root=' || true)
[ -z "$others" ] || fail "bootargs or root= outside linux_bootargs: $others"
echo "initramfs check: passed"
