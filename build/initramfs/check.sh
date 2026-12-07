#!/bin/sh
# Fail the build if the Linux shell's initramfs could reach the phone's storage.
# Run by build-in-container.sh on what it packs.
# Usage: check.sh <gen_init_cpio list> <init.c> <init.o> <program>...
# The program list must include /init and busybox as packed. CROSS_COMPILE names
# the binutils for init.o (default aarch64-linux-gnu-).
#
# The allowed lists live here, not in the files they check, so editing busybox's
# config or the init can't make the check pass. What it enforces:
# - the initramfs holds /init, /bin/busybox, links to busybox applets on the list
#   below, four empty directories and /dev/console: no other file, no block
#   device node, no fstab;
# - busybox has only the listed applets: none that mounts, writes a disk (dd,
#   mkfs, fdisk, blkdiscard), makes device nodes or loads modules;
# - /init mounts only proc, sysfs, devtmpfs and configfs: its source has the one
#   table and the one call written below, and its object code calls mount once,
#   calls only the listed functions, and makes no system call of its own;
# - no packed program names a disk device (/dev/sd*, /dev/block, ...).
# A search that fails to run stops the check; it never counts as a pass.
set -eu

list=$1 init=$2 init_o=$3
shift 3
cross=${CROSS_COMPILE:-aarch64-linux-gnu-}

fail() {
	echo "initramfs check: $*" >&2
	exit 1
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# search <grep arguments>: grep, returning 0 on a match and 1 on none; a grep
# error (status 2 or more) stops the check. Not for use inside $( ).
search() {
	status=0
	grep "$@" || status=$?
	[ $status -le 1 ] || fail "grep $* failed with status $status"
	return $status
}

# count <grep arguments>: how many lines match, in $count.
count() {
	search -c "$@" > "$tmp/count" || true
	read -r count < "$tmp/count"
}

applets='ash basename cat clear cut date dirname dmesg echo env false find free grep
halt head hexdump id kill less ls lsusb more nproc od pidof poweroff printf ps pwd
readlink reboot reset sed seq sh sleep sort stat tail test top tr true uname uniq
uptime watch wc which'

# Everything init.o may call. A new call means adding it here, after review.
init_calls='__errno_location _exit clock_gettime close closedir dup2 execve fork
fputc fputs getpid ioctl kill klogctl mkdir mount open opendir printf readdir reboot
setsid sigaddset sigemptyset sigprocmask sigtimedwait sigwait sleep snprintf stderr
strerror strlen symlink vfprintf waitpid write'

[ -s "$list" ] || fail "no cpio list at $list"
[ -s "$init" ] || fail "no init source at $init"
[ -s "$init_o" ] || fail "no init object at $init_o"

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

# 2a. /init's source: no line joins, no macros or headers beyond these, the one
# table and the one call below. Changing any of them means changing this check.
if search -q '\\$' "$init"; then
	fail "init.c continues a line with a backslash"
fi
# A comment counts as space to the preprocessor, so "/**/ #define" is a directive the
# scan below would miss: refuse a # anywhere after a comment's end on its line.
if search -qE '\*/.*#' "$init"; then
	fail "init.c has a # after a comment on the same line"
fi
search -E '^[[:space:]]*#' "$init" > "$tmp/directives" || true
while IFS= read -r line; do
	case "$line" in
	'#include <'*'>') ;;
	'#define GADGET "/sys/kernel/config/usb_gadget/osier"') ;;
	'#define N(a) (sizeof(a) / sizeof((a)[0]))') ;;
	*) fail "init.c has a preprocessor line this check doesn't know: $line" ;;
	esac
done < "$tmp/directives"
# %: and ??= are C's other spellings of #, which the directive scan above misses.
for word in umount pivot_root chroot mknod syscall SYS_ __NR_ fsopen fsmount fsconfig \
	move_mount open_tree asm '##' '%:' '??=' BLK /dev/sd /dev/block /dev/mmc; do
	if search -qF -- "$word" "$init"; then
		fail "init.c contains $word"
	fi
done
count 'mounts\[\] = {$' "$init"
[ "$count" = 1 ] || fail "init.c has $count mounts[] tables, expected 1"
sed -n '/mounts\[\] = {$/,/^};$/p' "$init" | sed '1d;$d' > "$tmp/table"
printf '%s\n' \
	'	{ "proc", "/proc", "proc" },' \
	'	{ "sysfs", "/sys", "sysfs" },' \
	'	{ "devtmpfs", "/dev", "devtmpfs" },' \
	'	{ "configfs", "/sys/kernel/config", "configfs" },' > "$tmp/table.want"
cmp -s "$tmp/table" "$tmp/table.want" ||
	fail "init.c's mount table isn't proc, sysfs, devtmpfs and configfs: $(cat "$tmp/table")"
# The call is these two lines, one after the other: a copy of either elsewhere,
# in a comment say, doesn't count.
call1='		if (mount(mounts[i].source, mounts[i].target, mounts[i].type,'
call2='			  MS_NOSUID | MS_NOEXEC, NULL) && errno != EBUSY)'
count -xF -- "$call1" "$init"
[ "$count" = 1 ] || fail "init.c's mount call doesn't start with the line this check holds"
next=$(awk -v first="$call1" 'found { print; exit } $0 == first { found = 1 }' "$init")
[ "$next" = "$call2" ] || fail "init.c's mount call doesn't go on with the line this check holds: $next"
# Outside #include lines the word mount appears once: that call.
search -v '^#include' "$init" > "$tmp/body" || true
search -oE '(^|[^A-Za-z0-9_])mount([^A-Za-z0-9_]|$)' "$tmp/body" > "$tmp/mounts" || true
count '' "$tmp/mounts"
[ "$count" = 1 ] || fail "init.c names mount $count times, expected once"

# 2b. /init's object code, which macros and odd spellings can't hide from.
"${cross}objdump" -r "$init_o" > "$tmp/relocs"
search -E '[[:space:]]mount$' "$tmp/relocs" > "$tmp/mount-relocs" || true
count 'R_AARCH64_CALL26[[:space:]]*mount$' "$tmp/mount-relocs"
calls=$count
count '' "$tmp/mount-relocs"
[ "$calls" = 1 ] && [ "$count" = 1 ] ||
	fail "init.o refers to mount $count times ($calls calls), expected one call"
"${cross}nm" -u "$init_o" > "$tmp/undefined"
while read -r _ symbol; do
	ok=no
	for allowed in $init_calls; do
		[ "$symbol" = "$allowed" ] && ok=yes
	done
	[ $ok = yes ] || fail "init.o calls $symbol, which is not on the allowed list"
done < "$tmp/undefined"
"${cross}objdump" -d "$init_o" > "$tmp/disasm"
if search -qE '[[:space:]](svc|hvc|smc)[[:space:]]' "$tmp/disasm"; then
	fail "init.o makes a system call of its own"
fi

# 3. No packed program names a disk device.
[ $# -gt 0 ] || fail "no programs given to scan"
for bin in "$@"; do
	[ -f "$bin" ] || fail "no such program to scan: $bin"
	if search -aqE '/dev/(sd[a-z]|block|mmcblk|nvme|disk|loop|mtd|ubi|dm-|ram[0-9]|vd[a-z]|hd[a-z])' "$bin"; then
		fail "$(basename "$bin") names a disk device"
	fi
done
echo "initramfs check: passed"
