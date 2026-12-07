// SPDX-License-Identifier: GPL-2.0-only
/*
 * osier's /init for the Linux shell: set up the kernel's own filesystems, offer a
 * USB serial gadget, and keep a busybox shell running on the screen and on USB.
 *
 * It mounts nothing from the phone's storage. Each filesystem it mounts is in the
 * table below, and build/initramfs/check.sh fails the build if that table changes
 * or if anything else here mounts. busybox here has no applet that mounts, so this
 * is the only code that does.
 */
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/klog.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <dirent.h>
#include <time.h>
#include <unistd.h>

static const struct {
	const char *source, *target, *type;
} mounts[] = {
	{ "proc", "/proc", "proc" },
	{ "sysfs", "/sys", "sysfs" },
	{ "devtmpfs", "/dev", "devtmpfs" },
	{ "configfs", "/sys/kernel/config", "configfs" },
};

#define GADGET "/sys/kernel/config/usb_gadget/osier"

/* The shells /init keeps running: one per terminal, once that terminal is on. */
static struct shell {
	const char *tty, *term;
	pid_t pid;
	time_t started;
	int on;
} shells[] = {
	{ "/dev/tty1", "linux", 0, 0, 0 },
	{ "/dev/ttyGS0", "vt100", 0, 0, 0 },
};

#define N(a) (sizeof(a) / sizeof((a)[0]))

/* Seconds since boot: setting the date from a shell doesn't move it. */
static time_t now(void)
{
	struct timespec t;

	clock_gettime(CLOCK_MONOTONIC, &t);
	return t.tv_sec;
}

static void say(const char *fmt, ...)
{
	va_list ap;

	fputs("osier init: ", stderr);
	va_start(ap, fmt);
	vfprintf(stderr, fmt, ap);
	va_end(ap);
	fputc('\n', stderr);
}

static void mount_all(void)
{
	for (size_t i = 0; i < N(mounts); i++) {
		mkdir(mounts[i].target, 0755);
		if (mount(mounts[i].source, mounts[i].target, mounts[i].type,
			  MS_NOSUID | MS_NOEXEC, NULL) && errno != EBUSY)
			say("mounting %s on %s: %s", mounts[i].type,
			    mounts[i].target, strerror(errno));
	}
}

/* Write one value to a configfs or sysfs file, saying why if it fails and
 * report is set. */
static int put_report(const char *path, const char *value, int report)
{
	int fd = open(path, O_WRONLY | O_CLOEXEC);
	ssize_t n;

	if (fd < 0) {
		if (report)
			say("open %s: %s", path, strerror(errno));
		return -1;
	}
	n = write(fd, value, strlen(value));
	close(fd);
	if (n < 0) {
		if (report)
			say("write %s: %s", path, strerror(errno));
		return -1;
	}
	return 0;
}

static int put(const char *path, const char *value)
{
	return put_report(path, value, 1);
}

/* The first USB device controller, if its driver has probed yet. */
static int find_udc(char *name, size_t size)
{
	DIR *d = opendir("/sys/class/udc");
	struct dirent *e;
	int ret = -1;

	while (d && (e = readdir(d))) {
		if (e->d_name[0] == '.')
			continue;
		snprintf(name, size, "%s", e->d_name);
		ret = 0;
		break;
	}
	if (d)
		closedir(d);
	return ret;
}

/* A CDC ACM gadget, which macOS and Linux hosts drive with no extra software.
 * Returns 0 once it is set up; bind_gadget() then puts it on a controller. */
static int usb_gadget(void)
{
	if (mkdir(GADGET, 0755) && errno != EEXIST) {
		say("no USB gadget support: %s", strerror(errno));
		return -1;
	}
	mkdir(GADGET "/strings/0x409", 0755);
	mkdir(GADGET "/configs/c.1", 0755);
	mkdir(GADGET "/configs/c.1/strings/0x409", 0755);
	mkdir(GADGET "/functions/acm.usb0", 0755);
	/* Linux Foundation, multifunction composite gadget. */
	put(GADGET "/idVendor", "0x1d6b");
	put(GADGET "/idProduct", "0x0104");
	put(GADGET "/bcdUSB", "0x0200");
	put(GADGET "/strings/0x409/manufacturer", "osier");
	put(GADGET "/strings/0x409/product", "osier Linux shell");
	put(GADGET "/strings/0x409/serialnumber", "osier");
	put(GADGET "/configs/c.1/strings/0x409/configuration", "serial shell");
	put(GADGET "/configs/c.1/MaxPower", "100");
	if (symlink(GADGET "/functions/acm.usb0", GADGET "/configs/c.1/acm.usb0") &&
	    errno != EEXIST)
		say("link acm.usb0: %s", strerror(errno));
	return 0;
}

/* Returns 0 once the gadget is on a USB device controller. Retried once a
 * second, so a failing write is reported the first time only. */
static int bind_gadget(void)
{
	static int failed;
	char udc[256];

	if (find_udc(udc, sizeof(udc)))
		return -1;
	if (put_report(GADGET "/UDC", udc, !failed)) {
		failed = 1;
		return -1;
	}
	say("USB serial shell on %s", udc);
	return 0;
}

static pid_t start_shell(struct shell *s)
{
	pid_t pid = fork();

	if (pid != 0)
		return pid;

	/* Child: a new session with the terminal as its controlling tty. */
	sigset_t none;
	sigemptyset(&none);
	sigprocmask(SIG_SETMASK, &none, NULL);
	setsid();
	int fd = open(s->tty, O_RDWR);
	if (fd < 0)
		_exit(127);
	ioctl(fd, TIOCSCTTY, 1);
	dup2(fd, 0);
	dup2(fd, 1);
	dup2(fd, 2);
	if (fd > 2)
		close(fd);
	char term[32];
	snprintf(term, sizeof(term), "TERM=%s", s->term);
	char *const argv[] = { "-sh", NULL };
	char *const envp[] = { "PATH=/bin", "HOME=/", "PS1=osier:\\w# ", term, NULL };
	printf("\nosier Linux shell on %s. Nothing from the phone's storage is "
	       "mounted.\nRead-only commands only; leave with poweroff.\n\n",
	       s->tty);
	execve("/bin/sh", argv, envp);
	_exit(127);
}

static void run_shell(struct shell *s)
{
	s->on = 1;
	s->pid = start_shell(s);
	s->started = now();
}

static void finish(int how)
{
	say("%s", how == RB_POWER_OFF ? "powering off" : "rebooting");
	kill(-1, SIGTERM);
	sleep(1);
	kill(-1, SIGKILL);
	reboot(how);
}

int main(void)
{
	sigset_t set;
	int sig;

	if (getpid() != 1)
		return 1;

	/* busybox poweroff, reboot and halt signal PID 1; they wait in the
	 * queue until the loop below, and the shells unblock them. */
	sigemptyset(&set);
	sigaddset(&set, SIGCHLD);
	sigaddset(&set, SIGUSR1);
	sigaddset(&set, SIGUSR2);
	sigaddset(&set, SIGTERM);
	sigaddset(&set, SIGINT);
	sigprocmask(SIG_BLOCK, &set, NULL);

	mount_all();
	/* Kernel messages to the screen only when they're errors or worse (console
	 * level 4 prints levels 0 to 3), so late driver messages don't bury the
	 * prompt. dmesg shows them all. */
	klogctl(8, NULL, 4);
	say("Linux shell starting");
	run_shell(&shells[0]);

	/* The USB controller's driver may probe late, or never: look for it once
	 * a second for 30 s, between signals, so poweroff never waits on it. */
	int usb_waiting = !usb_gadget();
	time_t usb_deadline = now() + 30;

	for (;;) {
		if (usb_waiting) {
			if (!bind_gadget()) {
				usb_waiting = 0;
				run_shell(&shells[1]);
			} else if (now() >= usb_deadline) {
				usb_waiting = 0;
				say("no USB device controller after 30 s; USB shell off");
			}
		}
		if (usb_waiting) {
			struct timespec second = { 1, 0 };

			sig = sigtimedwait(&set, NULL, &second);
			if (sig < 0)
				continue;
		} else if (sigwait(&set, &sig)) {
			continue;
		}
		if (sig == SIGUSR2 || sig == SIGUSR1)
			finish(RB_POWER_OFF);
		if (sig == SIGTERM || sig == SIGINT)
			finish(RB_AUTOBOOT);

		/* SIGCHLD: reap, and start again any shell that ended. */
		pid_t pid;
		while ((pid = waitpid(-1, NULL, WNOHANG)) > 0) {
			for (size_t i = 0; i < N(shells); i++) {
				if (!shells[i].on || shells[i].pid != pid)
					continue;
				/* A shell that dies at once (its terminal gone) waits
				 * a moment before the next try. */
				if (now() - shells[i].started < 2)
					sleep(2);
				run_shell(&shells[i]);
			}
		}
	}
}
