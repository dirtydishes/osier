# Osier

**Boot mainline Linux on your OnePlus 8T. Keep LineageOS as your everyday OS.**

**Early experimental preview** · Source only · Tested on one OnePlus 8T (KB2005)

Osier is a U-Boot menu that lives in the phone's recovery partition. After installation,
a normal power-on still starts LineageOS. To open osier, use the bootloader's
[Recovery mode](#opening-the-menu). Highlight **Linux shell** with the volume keys and press
Power. The phone boots Linux from RAM.

The kernel log scrolls past on the phone. Plug in a computer and you can type at the BusyBox
prompt over [USB serial](#the-linux-shell). Here's an example from the 8T build.

```console
osier:~# uname -r
7.3.0-osier+
```

You can explore the kernel's view of the hardware in `/proc` and `/sys`. Even the root shell
can't see the phone's disks because this kernel has no driver for them.

This is the first step toward running several operating systems on one phone. Today, Linux
boots to a shell with no desktop, touch input or Wi-Fi. On an installed system, the **LineageOS**
entry restarts the phone into its active slot. The phone's own bootloader (ABL) still starts
Android. You can use fastboot to put LineageOS recovery back.

[Build without a phone](#building-the-image) · [Roadmap](#milestones-and-roadmap) ·
[Contribute](#contributing) · [Troubleshooting](#troubleshooting)

> **Before you touch the phone**
>
> Installation replaces LineageOS recovery. Even the optional trial erases a partition.
> Start with [requirements and backups](#before-you-start). Read how to
> [undo the trial](#undo-the-trial) or [remove osier](#removing-osier) and
> [what to avoid](#limits-while-osier-is-installed). Keep your backups off the phone.

## Milestones and roadmap

The goal is to choose between LineageOS, a full Linux system and another Android ROM on one
phone. The first two milestones show what works on our test device. The rest are plans.

| Milestone | Status | What it means |
|---|---|---|
| 1. U-Boot | Tested | Screen, keys and USB work. The [trial][trial] erases `dtbo`. |
| 2. Recovery menu | Early preview | Start Linux from RAM or restart into LineageOS. |
| 3. Installer | Planned | Make space for three or more operating systems on one phone. |
| 4. Second Android ROM | Planned | Give each Android system its own data partition. |
| 5. More phones | Planned | Start with the OnePlus 8 and 8 Pro. |

A full Linux system needs [somewhere to keep its files][linux-root]. Even starting the phone's
storage driver writes device settings. [How should Linux access storage?][linux-storage] That's
an open design question for anyone interested in the [safety rules](#the-safety-promise).

Read the [milestone test results](docs/milestones.md) or the [project brief](docs/brief.md)
for the longer-term design.

[trial]: #trying-osier-without-installing-optional
[linux-root]: https://git.dirtydishes.dev/dirtydishes/osier/issues/23
[linux-storage]: https://git.dirtydishes.dev/dirtydishes/osier/issues/22

## Supported hardware

| Phone | Status |
|---|---|
| OnePlus 8T (`kebab`), KB2005 | Tested on one phone with LineageOS 24.0, nightly 2026-12-04 |
| Other OnePlus 8T models | Untested |
| OnePlus 8 and 8 Pro | Planned. No builds yet |

## Before you start

These requirements apply to using osier on a phone. To build on a computer, skip to
[Building the image](#building-the-image).

You need all of the following:

- A OnePlus 8T with an unlocked bootloader. Check in fastboot mode: `fastboot getvar unlocked` must
  print `unlocked: yes`.
- LineageOS installed. Tested with LineageOS 24.0, the nightly of 2026-12-04
  (`24.0-20261204-NIGHTLY`). Other versions are untested.
- Root through Magisk, for the backups below. Osier itself does not need root.
- USB debugging turned on in LineageOS, so `adb` works.
- A computer with `adb` and `fastboot` (Android's platform tools) and a USB cable.
- Docker or Podman on the computer, to build the image.

### Back up the phone

Save your personal data separately. The partition backups below do not include it. Create a
fresh folder on the computer outside the repo for each backup session. Use `cd` to enter it
before running these commands. They overwrite files of the same name. Keep this session's
backups together for the restore.

1. Find the active slot:

   ```sh
   adb shell getprop ro.boot.slot_suffix
   ```

   This prints `_a` or `_b`. The commands in this guide use `_a` as the example; use your own slot's
   letter for the active slot and the opposite letter for the other slot throughout.

2. Back up the active slot's `recovery` partition. Installing osier overwrites it, and this copy is
   how you remove osier later. Magisk asks on the phone to grant root to the shell; allow it.

   ```sh
   adb exec-out "su -c 'dd if=/dev/block/by-name/recovery_a bs=4194304 2>/dev/null'" >recovery_a.img
   ```

3. Compare the backup with the partition. Both commands print a SHA-256 hash; they must match:

   ```sh
   adb shell "su -c 'sha256sum /dev/block/by-name/recovery_a'"
   shasum -a 256 recovery_a.img      # macOS; on Linux: sha256sum recovery_a.img
   ```

   Write the hash down beside the backup. Before you ever flash a backup back, hash the file again
   and check it still matches.

4. If you plan to try osier without installing it, also back up the other slot's `dtbo` (`dtbo_b`
   when `_a` is active) using the same method and SHA-256 check.

5. Back up the partitions nothing can replace, one partition at a time, using the same command:
   `persist` (sensor and fingerprint calibration) and the modem partitions `modemst1`, `modemst2`,
   `fsg`, and `fsc` (which hold the phone's IMEI). Osier does not write these partitions. They are
   the only copies of your phone's own calibration and modem data, and a full restore tool puts back
   stock images, not these. The modem can rewrite its partitions while the phone runs, so if a modem
   partition's two hashes differ, pull it again.

   **Warning:** The modem backups identify your phone. Keep them private.

## Building the image

You can build and check both images with the phone disconnected. You need Git and a running
Docker or Podman installation. For a fresh checkout, run these commands.

```sh
git clone https://git.dirtydishes.dev/dirtydishes/osier.git
cd osier
```

If you already have a checkout, start at its root. Run this command with Docker.

```sh
./build.sh oneplus-kebab
```

With Podman instead of Docker:

```sh
CONTAINER_ENGINE=podman ./build.sh oneplus-kebab
```

The build needs about 400 MB of disk for its source cache (`cache/`), plus room inside the container
to build a Linux kernel. The first build downloads Linux, U-Boot, busybox, and part of Qualcomm's
bootloader source, so it takes a while.

The build runs in a pinned container, so the same osier commit produces the same bytes on arm64 and
amd64 computers. If any of the build's safety checks fail, the build stops with an error and
publishes no images.

The build writes these files to `out/oneplus-kebab/`:

- `u-boot-oneplus-kebab-recovery.img`: the image to install into the `recovery` partition.
- `u-boot-oneplus-kebab.img`: the same image without the recovery parts, for `fastboot boot` only.
- `sm8250-oneplus-kebab.dtb`: the device tree inside both images.
- `linux-oneplus-kebab.config`: the Linux kernel's configuration.
- `SHA256SUMS`: checksums of the files above.
- `BUILDINFO`: the sources, patches, and tools the build used.

Check the files before you use them, then go back to the repo's top folder, where the later commands
run:

```sh
cd out/oneplus-kebab
sha256sum -c SHA256SUMS            # Linux
shasum -a 256 -c SHA256SUMS        # macOS
cd ../..
```

The build writes `SHA256SUMS` last. If a build stopped part way, this check fails; build again.

If you only wanted to build, you're done. To use an image on the phone, complete the
[backup steps](#back-up-the-phone) first.

## Trying osier without installing (optional)

You can run osier once from the phone's memory with `fastboot boot`. This installs nothing, but it
is not write-free: it makes two changes to the slot you are not using, and you undo both at the end.
ABL merges the active slot's `dtbo` partition into any image it boots from memory, and LineageOS's
`dtbo` stops osier from starting. The trial switches to the other slot and erases that slot's
`dtbo`.

Skip the trial unless you know the other slot has no working system. A previous LineageOS build
may still live there after an update. In tests the other slot held nothing bootable.
A trial can leave that slot marked unbootable.

In this session's [backup folder](#back-up-the-phone), confirm you have the other slot's
`dtbo` backup and check its hash against the partition now. If you skipped that backup, make
it there first. Return to the repo root for the trial. These steps assume LineageOS runs from
`_a`. Swap the letters if it runs from `_b`.
Read [how to undo the trial](#undo-the-trial) first. Run one command at a time and check the
result before continuing.

**During the trial, exit only with Power off or the Linux shell's `poweroff` over USB.** The menu
starts on **LineageOS**. Move the highlight before pressing Power. That entry and `reboot` would
restart into the trial slot with no `dtbo`, an untested path. If you can't use a USB serial
terminal, stay out of the Linux shell. The keys can't exit it. Skip the trial if you can't
accept the risk of a freeze with no tested exit.

**Warning:** Use the warm route into fastboot (`adb reboot bootloader` from running LineageOS).
Never run `fastboot boot` in a fastboot mode reached after a failed boot: in tests, the phone
reached fastboot by itself, most likely after a failed boot, `fastboot boot` there failed with
`Booting FAILED (usb_read failed ...)`, and the phone went on to LineageOS. The cause is unknown
(issue #20). `fastboot boot` in a fastboot reached from power-off with the keys is untested; avoid
it there too, as a precaution. Flashing works in either kind of fastboot.

From LineageOS, enter fastboot and confirm the current slot and unlocked state.

```sh
adb reboot bootloader
fastboot getvar current-slot          # must print current-slot: a in this example
fastboot getvar unlocked              # must print unlocked: yes
```

Stop if either check fails. Switch to the trial slot, erase its `dtbo` and boot the image from
memory. Use the image without `-recovery`.

```sh
fastboot --set-active=b
fastboot getvar current-slot
```

Continue only if the trial slot is active (`b` here). If the switch, erase or boot fails,
[undo the trial](#undo-the-trial). Run the boot command only after the erase succeeds.

```sh
fastboot erase dtbo_b && fastboot boot out/oneplus-kebab/u-boot-oneplus-kebab.img
```

On success, fastboot prints `Booting OKAY` and the menu appears. When finished, pick **Power off**
or type `poweroff` in Linux. With USB connected, the test phone returned to fastboot on its own
after about five seconds. If neither fastboot nor Android returns, stop and
[ask for help](#report-a-test). The three-key hold from power-off is untested on the trial slot.
A short hold can start the active slot instead of staying in fastboot (issue #19).

### Undo the trial

Do this even if the boot failed or Android started on its own. If Android is running, use
`adb reboot bootloader` to get back to fastboot. Don't retry `fastboot boot` here.

If the erase never started, skip the flash below and go straight to the slot check. Otherwise,
from the backup folder, compare the hash of `dtbo_b.img` with the one you saved before the trial.

- **If the backup is missing or the hash differs**, skip the flash. Never flash an unverified
  file. Continue to the slot check even though the trial slot still needs repair.
- If the hash matches, restore the trial slot's overlay. If the flash fails, continue to the
  slot check with the repair incomplete.

```sh
fastboot flash dtbo_b dtbo_b.img
```

**Slot check.** Select the original LineageOS slot, even if you could not restore the overlay.

```sh
fastboot --set-active=a
fastboot getvar current-slot
```

If the switch fails or you cannot confirm the original slot (`a` here), do not reboot. Stop
and [ask for help](#report-a-test). Otherwise, use `fastboot reboot` to start LineageOS.

**Incomplete repair.** Starting the original slot with the other slot's overlay missing is an
untested fallback. The original slot has its own intact `dtbo`. Keep the trial slot inactive.
Before another trial or a system update, recover the verified backup and complete the restore.
If you have no verified copy, leave the trial slot inactive and [ask for help](#report-a-test).
Switching back does not clear an unbootable flag on the trial slot.

## Installing osier

Osier goes into the active slot's `recovery` partition. Make sure you backed up `recovery_a` first.

### Limits while osier is installed

**Warning:** Do not run a factory reset from Settings, `adb reboot sideload`, or any update that
goes through recovery. Android hands those jobs to recovery by writing a `boot-recovery` message
into the `misc` partition. Only LineageOS's own recovery clears that message, so the phone would
open osier at every power-on and LineageOS could not start. Remove osier first if you need any of
these. If you are already in that state, see [Troubleshooting](#troubleshooting).

**Warning:** Do not use `fastboot reboot-recovery` to open osier. Qualcomm's bootloader source shows
that this command writes the same `boot-recovery` message into `misc`, with the same result. Use the
bootloader menu's **Recovery mode** instead ([Opening the menu](#opening-the-menu)).

LineageOS's normal updates do not use recovery, but they do move osier aside (see
[Troubleshooting](#troubleshooting)).

### Flash the recovery image

Start with LineageOS running and your terminal at the root of the osier repository.

```sh
adb reboot bootloader
fastboot getvar current-slot
```

Stop unless this is the slot you just backed up. Use its letter below (`a` in this example).
Run `fastboot reboot` only if the flash succeeds.

```sh
fastboot flash recovery_a out/oneplus-kebab/u-boot-oneplus-kebab-recovery.img && fastboot reboot
```

LineageOS starts as usual because a normal start never reads `recovery`.

### Verify the flash (optional, needs root)

The `recovery` partition is larger than the image, so hash only the image's length. Get the length
in bytes:

```sh
wc -c < out/oneplus-kebab/u-boot-oneplus-kebab-recovery.img
```

Replace `<length>` with that number and hash that many bytes from the partition.

```sh
adb shell "su -c 'head -c <length> /dev/block/by-name/recovery_a | sha256sum'"
```

The output must match the recovery image's line in `SHA256SUMS`.

## Using osier

### Opening the menu

These steps assume you installed osier and finished any trial.

1. From a computer, with LineageOS running:

   ```sh
   adb reboot bootloader
   ```

2. In the bootloader menu, move to **Recovery mode** with the volume keys and press Power.

This route opened osier on an earlier recovery build. We haven't repeated that test on the
[current test build](docs/milestones.md). Use the bootloader menu because restarting to
recovery from Android can leave a pending recovery command.

After osier, a plain power-on starts LineageOS (tested).

**Warning:** Restarting to recovery from LineageOS (**Restart…** → **Recovery** in the power menu,
with Settings → System → Power menu → Advanced restart turned on) is under test. It opened osier in
every test so far, but it may leave the phone opening osier at every power-on (see
[Troubleshooting](#troubleshooting)). `adb reboot recovery` takes the same path and is untested.
Until that is settled, use the bootloader menu.

### Keys and navigation

- **Volume Up** and **Volume Down** move the highlight.
- **Power** picks the highlighted entry.
- The highlight starts on **LineageOS**. During a trial, move it before pressing Power.
- Every entry that returns shows the menu again. Nothing in the menu picks by itself.

### First page

**During a trial**, skip **LineageOS**. Pick **Power off** and [undo the trial](#undo-the-trial).
The LineageOS startup and power-on results below apply to an installed image.

- **LineageOS** restarts the phone. It started LineageOS after Restart… → Recovery in tests.
- **Linux shell**: starts the Linux kernel packed in the image.
- **Power off**: switches the phone off. With LineageOS's slot active, it stays off until you press
  Power, and Power then starts LineageOS (tested).
- **Tools**: opens the second page.
- **Exit**: added by U-Boot at the end of each page. Here it shows the menu again.

### Tools page

- **Back**: returns to the first page.
- **Enable serial console gadget**: turns on a serial console over USB. It waits up to 20 seconds
  for a computer on USB, then says whether one answered. On success the Tools page comes back at
  once, so the "Enabled" line only flashes by (issue #12).
- **U-Boot shell (serial console)**: opens U-Boot's command prompt on that USB console. It only
  works after the serial console started; otherwise it says so and returns. The prompt returns to
  the menu after 60 seconds without a command (`setenv bootretry -1` at the prompt keeps it open).
  This is for developers.
- **Board info**, **Dump environment**, **Dump clocks**, **Dump bootargs**: show information; any
  key returns.

### The Linux shell

The **Linux shell** entry boots mainline Linux (v7.3) with a busybox shell from memory. The screen
shows the kernel log in a large font, then a prompt: `osier:~#`.

To type in the shell, connect a computer by USB. The shell appears on the computer as a serial
device:

- macOS: `/dev/cu.usbmodemosier1`
- Linux: `/dev/ttyACM0` or similar

Open that device with a serial terminal program. No extra driver is needed. (The project tested it
with its own small script and names no specific terminal program.)

The keys cannot type in the shell or exit it. Use the USB terminal.

- **During a trial**, type `poweroff` only, then [undo the trial](#undo-the-trial).
- **After installation**, type `poweroff` or `reboot`. The latter started LineageOS in tests
  after opening osier through Restart… → Recovery.

This is a look-around shell, not a full Linux system:

- It has no storage drivers, so it sees none of the phone's disks.
- Its tools only read; it has no `mount`, `dd`, or disk tools, and it cannot load drivers.
- It has no Wi-Fi, touch, battery, or charging drivers.
- The CPUs stay at the speed the bootloader set (issue #24).
- The screen may go dark (see [Troubleshooting](#troubleshooting), issue #29).

### Returning to LineageOS

- **During a trial**, pick **Power off** or type `poweroff`, then [undo the trial](#undo-the-trial).
- **After installation**, pick **LineageOS**, or pick **Power off** and then press Power.

## Removing osier

**Warning:** If a LineageOS update has run since you installed osier, don't use the commands below
on the active slot. Osier then sits in the inactive slot, and the active slot already has
LineageOS's own recovery (see [Troubleshooting](#troubleshooting)): leave it alone. The next update
writes over osier. If you installed osier again after an update, flash the backup of that slot's
`recovery`, taken just before that install.

Otherwise, flash the `recovery` backup you took from the active slot before you installed osier back
to that slot. In the backup folder, check the file's hash against the one you wrote down. Stop
if it differs. Check which slot is active before flashing.

```sh
adb reboot bootloader
fastboot getvar current-slot
```

Stop unless the slot matches your backup. Use its letter in both names.

```sh
fastboot flash recovery_a recovery_a.img && fastboot reboot
```

**Recovery mode** then opens LineageOS's recovery again.

## Troubleshooting

### LineageOS will not start; osier opens at every power-on

This can happen if a factory reset, `adb reboot sideload`, a recovery update or `fastboot
reboot-recovery` was started while osier was installed, and possibly after a restart to recovery
from LineageOS (under test).

1. In osier, pick **Power off**. The phone stays off.
2. Hold Power, Volume Up, and Volume Down together for about 15 seconds, even while the screen stays
   black. Then let go of all three. Fastboot mode appears.
3. Shorter holds showed fastboot for about a second and then started LineageOS (issue #19). If
   LineageOS starts, switch off from its power menu and hold longer. If osier opens again, pick
   Power off and hold longer.
4. **Warning:** In this fastboot, only flash and reboot. Never run `fastboot boot` here (issue #20).
5. **Warning: read this before you flash.** A recovery job is likely waiting in `misc`. Once
   LineageOS's recovery is back, the phone starts it at the restart after the flash, and it runs
   that job. If the job is a factory reset, it erases the phone's data then.
6. Stop unless you are prepared for the pending job to run. In fastboot, check the slot with
   `fastboot getvar current-slot`. In the backup folder, check that the recovery backup matches
   that slot and build and that its hash matches your record. Stop if unsure. Use the correct
   slot letter in both names.

   ```sh
   fastboot flash recovery_a recovery_a.img && fastboot reboot
   ```

### The screen froze in osier's menu or at U-Boot's prompt

**During a trial**, use **Power off** if the menu responds. If U-Boot stays frozen, stop and
[ask for help](#report-a-test). There is no tested way out of a frozen trial. A key reset
with the trial slot active and its `dtbo` missing is untested. If fastboot or Android returns,
[undo the trial](#undo-the-trial).

**After installation**, Power and Volume Up together reset a frozen U-Boot. This key combination
is untested in the Linux shell. Use the USB terminal for Linux.

### The Linux shell's screen went dark (issue #29)

This happened once during a trial. The USB shell kept working. The cause is unknown.

- **During the trial**, type `poweroff` over USB, then [undo the trial](#undo-the-trial).
  Do not use `reboot`.
- **After installation**, use `poweroff` or `reboot` over USB.

### After a LineageOS update, Recovery mode opens LineageOS's recovery

This is expected, though not yet seen on a phone. A LineageOS update installs to the other slot,
including its `recovery`, and switches to it. Osier then sits unused in the old slot. The next
update installs to that old slot again and overwrites osier.

To keep osier, back up the new active slot's `recovery` and install osier into it after each update.
Keeping osier across updates automatically is planned (issue #27).

### "Enable serial console gadget" says the console is on after you pulled the cable (issue #11)

Read from U-Boot's source, not yet seen on a phone: after the cable is pulled, the entry still says
the console is on, and **U-Boot shell** then opens a prompt with no computer attached. The prompt
returns to the menu after 60 seconds.

### Pulling the USB cable while the serial console is on

The menu keeps answering the keys, and the console comes back when you plug the cable in again
(tested).

## The safety promise

- On its own, osier never writes the phone's storage and never starts anything it finds on the
  phone.
- The menu has no timeout into an OS, picks nothing by itself, and remembers no choice (remembering
  would mean writing to the phone).
- U-Boot does not start the phone's storage (UFS) at all on its own, because starting it writes
  device settings. The menu has no USB mass storage entry and no fastboot entry.
- The **LineageOS** entry is a plain restart: it writes no reboot reason and nothing into `misc`.
- The Linux shell starts only the kernel packed in the image, and only when picked. U-Boot checks
  that kernel against a SHA-256 stored at build time before starting it. That kernel has no storage
  drivers and cannot load any.
- Only commands a person types can write, at U-Boot's prompt over the USB serial console, as in any
  U-Boot. Reaching that prompt needs a computer on USB, and with an unlocked bootloader fastboot
  already lets such a person erase anything.
- The build checks U-Boot's config and menu, the Linux config, and the shell's contents, and fails
  if these safety settings are missing from the image.
- Installing and removing osier are writes you make yourself, with fastboot.

## Contributing

The [project forge][forge] hosts development and the [original issues][issues] linked in this
guide. If you don't have a forge account, use [GitHub Issues][reports] on the
[GitHub mirror][mirror] for questions, bugs and proposals. The forge doesn't offer public
sign-up. When referring to a forge issue on GitHub, paste its full link so the number points
to the right place.

**No phone required.** [Build the images](#building-the-image), check the hashes and report
anything you had to work out for yourself. A guide fix that saves the next person a guess
makes a good first contribution.

**Want to work on the menu?** Follow **Linux shell** from the [menu entries][menu] to the
[Linux boot sequence](docs/linux-shell.md). For a small change, look at
[how long the serial console message stays visible][console]. The [menu checks](docs/menu.md)
show which files must change together.

**Already tried osier?** [Report what happened](#report-a-test). If the screen went dark,
[issue #29][screen] tracks that problem. Say whether the USB shell still answered.

**Sending a patch**

1. Fork [the mirror][mirror] or, if you have a forge account, [the main repository][forge].
   Create a branch for your change.
2. [Build and check the images](#building-the-image). Update this guide if the phone behaves
   differently. For a port, start with [device profiles](docs/build.md#devices). For kernel
   or U-Boot patches, read the [upstream policy](docs/upstream.md) first.
3. On GitHub, open an [issue][reports] with a link to the commit in your fork. On the project
   forge, open a pull request against `main`. Choose one route. Describe the change, what you
   verified and what remains untested. Keep logs, dumps and device identifiers private.

[forge]: https://git.dirtydishes.dev/dirtydishes/osier
[issues]: https://git.dirtydishes.dev/dirtydishes/osier/issues
[mirror]: https://github.com/dirtydishes/osier
[reports]: https://github.com/dirtydishes/osier/issues
[menu]: build/u-boot/osier-phone.env
[console]: https://git.dirtydishes.dev/dirtydishes/osier/issues/12
[screen]: https://git.dirtydishes.dev/dirtydishes/osier/issues/29

## Report a test

If you already ran osier, copy this form into [GitHub Issues][reports] or the
[project tracker][issues]. Keep logs, dumps, backups, serial numbers and IMEIs private.

```text
- Phone model code
- OS build
- Osier commit (git rev-parse HEAD)
- Route used (boot from memory or recovery)
- What you expected
- What happened
- Did you get back to LineageOS?
```

## Where to read more

- [`docs/`](docs/): the project brief and scope, milestones, how the build works, the menu's design,
  the Linux shell, patches and upstream work, and the publishing plan.
- [`devices/oneplus-kebab/README.md`](devices/oneplus-kebab/README.md): the OnePlus 8T's facts,
  including its device-tree ids, patches, recovery overlays, key combinations, and behavior.
- Issues on the project's forge: the issue numbers cited above.

The repo holds:

```text
build.sh         builds a device's images: ./build.sh <device>
build/           what every device's build shares: container, U-Boot config, menu and patches,
                 the Linux shell's kernel config and initramfs, and the build's checks
devices/<name>/  one folder per phone: pinned versions, device-tree patches, recovery overlays
docs/            the project brief, milestones, design notes, patches and publishing
```

## Licence

Osier's own code and documentation use the [GNU General Public License version 2 only](LICENSE)
(`GPL-2.0-only`). Third-party code and patches keep their original licences and notices. See the
[patch sources](docs/upstream.md#carrying-a-patch) and [build inputs](docs/build.md#pins).
