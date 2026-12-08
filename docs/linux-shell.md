# The Linux shell

The menu's "Linux shell" entry boots mainline Linux, the release `device.env` pins, with a busybox
shell in RAM. The boot image's ramdisk section holds one FIT image (`build/linux/linux-shell.its`):
the gzipped kernel, the initramfs and the same device tree U-Boot runs on, each with a SHA-256 that
U-Boot's `bootm` checks before starting it. ABL loads the ramdisk section and passes its address on;
U-Boot saves it as `prevbl_initrd_start_addr`, and the entry runs `bootm` on it.

- **Kernel:** arm64 `defconfig`, then `mod2noconfig` to turn off every driver it builds as a module,
  then `build/linux/osier.config` (display console, USB gadget, initramfs, and no UFS or MMC
  drivers, since Linux's UFS driver writes device settings as it starts) and the device's
  `linux.config` (for the 8T: SM8250 display clocks, USB, watchdog). Only `Image` is built. Last,
  the build turns off module loading, kexec, hibernation, `/dev/mem` and `/dev/port`, so a root
  shell can't load a driver, start another kernel, or reach device registers the kernel has none
  for.
- **Display:** simpledrm takes over the framebuffer the bootloader lit, and fbcon shows the shell on
  it in a 16×32 font.
- **USB:** the shell also runs on a CDC ACM serial gadget, which macOS and Linux hosts use with no
  extra driver (`/dev/cu.usbmodem*` on a Mac, `/dev/ttyACM*` on Linux).
- **Initramfs** (`build/initramfs/`): a static `/init` in C that mounts proc, sysfs, devtmpfs and
  configfs, sets up the gadget, and keeps a shell running on the screen and on USB; and busybox with
  reading applets only, plus `poweroff` and `reboot`. It has no `mount`, `dd`, `mknod`, disk or
  module tools.
- **Pinned boot:** the build writes the FIT's size and SHA-256 into U-Boot's environment, and the
  entry runs `hash -v` on the ramdisk section before `bootm`, so it starts only the FIT built with
  that U-Boot. Each step of the entry must succeed before the next runs.
- **Checks:** `build/initramfs/check.sh` fails the build if the initramfs holds anything but
  `/init`, busybox, the allowed applets and `/dev/console`; if `/init`'s source or object code
  mounts anything but proc, sysfs, devtmpfs and configfs, or calls a function not on its list; or if
  a packed program names a disk device. `build/u-boot/check-env.sh` reads the environment U-Boot
  builds and fails unless the menu opens with no timeout and shows again after each entry, nothing
  runs before it, its two pages, every command they run and the console devices are exactly the ones
  it holds, no path leaves a prompt for good, and Linux boots only from the first page with exactly
  the command line and FIT pin it holds. The build also fails if the kernel config allows modules,
  kexec, `/dev/mem`, a UFS or MMC driver or a built-in command line, if the FIT lacks a matching
  SHA-256 for any part, if the FIT outgrows 40 MiB (ABL loads it into a fixed region with U-Boot and
  the device tree), or if either image outgrows 96 MiB, the size of the 8T's `boot` partition.



## Changing the kernel or initramfs

- Kernel settings: `build/linux/osier.config` for every device, a device's `linux.config` for one.
  The build checks that every line of both reaches the final `.config`, and keeps its own list of
  the settings no fragment may undo (modules, kexec, hibernation, `/dev/mem`, `/dev/port`, UFS, MMC,
  a built-in command line) in `build/build-in-container.sh`.
- Initramfs: `build/initramfs/init.c`, `busybox.config` and `busybox.env`. `check.sh` holds the
  allowed applets, mounts and functions apart from them, so a new applet or call means changing its
  list too, on purpose.
- The kernel version is the device's Linux pin; see [build.md](build.md#pins).
- The command line and FIT pin are fixed in `build/u-boot/check-env.sh`; see [menu.md](menu.md).

