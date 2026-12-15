# OnePlus 8T (`kebab`)

SM8250, the reference device. Tested on one KB2005 with LineageOS 24.0 (nightly of 2026-12-04);
other 8T models are untested. Since 2026-12-08 that phone keeps osier, built at `7e298e6`, in
`recovery_a`. Build with `./build.sh oneplus-kebab`.

## Files

- `device.env`: the device tree, Linux v7.3 and U-Boot v2026.10 pinned by commit, the boot image
  layout copied from LineageOS 24.0's kebab `boot.img` (header v2, 4096-byte pages), and
  `RECOVERY_DTBO_IDS`.
- `linux.config`: SM8250 display clocks (the simple-framebuffer node needs them), USB in device
  mode, and the watchdog U-Boot starts.
- `linux-patches/`: the device tree, below.
- `recovery-dtbo/`: the recovery overlays, below.

## Linux patches

| Patch | What it does |
|---|---|
| `0001-add-oneplus-8t-v6-resend.mbox` | The "Add OnePlus 8T" series by Frieder Hannenheim, v6 resend of 2026-12-07, as downloaded; `device.env` names its message-id and URL. Not yet in Linux |
| `0002-osier-splash-region-and-usb.patch` | Names the framebuffer region `cont_splash_region` (label `cont_splash_memory`), as U-Boot's phone guide asks, and turns on `usb_1` in USB 2.0 device mode for U-Boot's serial console and the Linux shell's gadget |
| `0003-osier-board-id-0x10008.patch` | `qcom,board-id = <0x10008 0>` (MTP v1.0) in place of the series' `<8 0>`; reasons below |
| `0004-osier-oplus-project-ids.patch` | `oplus,dtsi_no = <19805 19811 19821 19855 20809 20828>` and `oplus,pcb_range = <0 0x38>`, LineageOS's values; reasons below |

The patches osier wrote are its own and not sent upstream. U-Boot's patches apply to every device
(`build/u-boot/patches/`), but 0001 and 0002 were found on this phone: without them U-Boot read both
volume keys as held down, because the pins (PM8150 GPIO 6 and 7) lost their pull-up and power
source. 0003 to 0005 fix U-Boot's USB serial console.

## Board-id and OnePlus ids

- **`qcom,board-id <0x10008 0>`.** Every entry of LineageOS 24.0's kebab `dtbo` and `recovery_dtbo`
  carries it. On 2026-12-07, with the stock `dtbo` on the active slot, `<8 0>` stayed in fastboot
  and `<0x10008 0>` was back in fastboot about 10 seconds later; with `dtbo` erased both ran. So ABL
  does not need `0x10008`; osier keeps it so its ids match LineageOS's entries. Qualcomm's ABL
  source shows the stock-`dtbo` runs failed at the overlay step, before any handover to U-Boot;
  patch 0003's message still reads it as a handover (#13).
- **`oplus,dtsi_no` and `oplus,pcb_range`.** OnePlus's ABL refused the recovery overlays while
  osier's device tree lacked them, and merged them once it had them (2026-12-07). Qualcomm's ABL
  reads neither property, so OnePlus's must.

## Recovery overlays

`recovery-dtbo/` holds four overlays, one per entry of LineageOS 24.0's kebab `recovery_dtbo`, in
its order. Each carries that entry's three ids and adds `osier,recovery-dtbo = "applied"` under
`&soc`; the file name gives its index and OnePlus project numbers. `RECOVERY_DTBO_IDS` in
`device.env` pins them, and [docs/build.md](../../docs/build.md#the-recovery-image) says how the
build checks them.

| File | Projects | `oplus,dtsi_no` |
|---|---|---|
| `0-19821-19855.dts` | 19821, 19855 | `<0x4d6d 0x4d8f>` |
| `1-19811.dts` | 19811 | `<0x4d63>` |
| `2-19805-20809.dts` | 19805, 20809 | `<0x4d5d 0x5149>` |
| `3-20828.dts` | 20828 | `<0x515c>` |

On the KB2005, ABL picked entry 2. At U-Boot's prompt, `fdt addr ${fdtcontroladdr}` then `fdt print
/soc@0 osier,recovery-dtbo` prints `"applied"` when ABL merged an overlay, and `fdt print /
oplus,dtsi_no` shows which entry. LineageOS's own overlays don't apply to osier's tree: ABL's
overlay library refuses them ("Couldn't find 'clock_rpmh' symbol").

## How this phone behaves

- **Opening osier.** The bootloader menu's "Recovery mode" item, after `adb reboot bootloader`,
  opens it; the item sets a reboot reason rather than writing `misc` (Qualcomm's source), and a
  plain power-on afterwards starts LineageOS. LineageOS's Restart… → Recovery (with Advanced restart
  on: Settings → System → Power menu) opened it in every test, but every test began with
  `bootonce-bootloader` already in `misc`'s command field. Android's `init` writes `boot-recovery`
  there on a restart to recovery when that field is empty, as it is after LineageOS's recovery has
  run, and that would make ABL open osier at every power-on; `adb reboot recovery` takes the same
  path and is untested. Until a test settles it, the guide sends people through the bootloader menu.
- **`fastboot boot` takes the warm route.** Boot from memory only in a fastboot reached with `adb
  reboot bootloader` from running LineageOS. In a fastboot reached, most likely, after a failed boot
  of the other slot, `fastboot boot` failed twice with "Booting FAILED (usb_read failed with status
  e00002ed)"; why is open (#20). Flashing works in either. ABL merges the active slot's `dtbo` into
  an image booted from memory, so the boot image runs only with the other slot active and its `dtbo`
  erased, both undone after.
- **Fastboot without Android.** From power-off, hold Power, Volume Up and Volume Down together for
  about 15 seconds, even while the screen stays black, then let go of all three. Shorter holds
  showed fastboot for about a second, then LineageOS started (#19). In that fastboot, flash and
  reboot only.
- **A frozen screen.** With osier in recovery, holding Power and Volume Up together reset the
  phone at U-Boot's prompt and at a frozen menu. LineageOS started. Power alone and Power with
  Volume Down had no visible effect. The reset is untested during a trial and under Linux.
  [Trial instructions](../../README.md#undo-the-trial) cover the return to LineageOS.
- **`poweroff`, by slot.** With `_a` (LineageOS's slot) active, the phone stays off until Power is
  pressed, then starts LineageOS (seen from U-Boot's Power off). With `_b` active, holding nothing
  bootable and its `dtbo` erased, the phone came back in fastboot by itself about 5 seconds later,
  every time (from U-Boot and from Linux).
- **The Linux shell's screen** went dark once, a moment after it started from the boot image; from
  recovery it stayed lit. The panel is a Samsung AMB655X in command mode, which shows only frames
  the display controller pushes, so the controller's refresh is the lead (#29). CPU frequency
  scaling waits on interconnect paths (#24).

## LineageOS and `recovery`

- **Updates** (expected, not yet seen). A LineageOS update installs to the other slot, its
  `recovery` included, and switches to it: recovery then opens LineageOS's own, and osier sits
  unused in the old slot. The update after that installs to the old slot again and overwrites osier.
  Keeping osier across updates is #27.
- **The `misc` trap.** A factory reset from Settings, `adb reboot sideload` or an update through
  recovery writes `boot-recovery` into `misc`, and so does `fastboot reboot-recovery` on this ABL
  (Qualcomm's source), as may a restart to recovery from LineageOS when `misc`'s command field is
  empty (above). ABL then starts recovery at every power-on while that message stands, and only
  Android's recovery clears it; osier writes no storage, so it can't. The way out: Power off in
  osier, the 15-second hold into fastboot, and LineageOS's recovery flashed back, which then runs
  the pending job, a factory reset included (#10).
