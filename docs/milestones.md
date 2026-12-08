# Milestones

1. **U-Boot runs from memory on the 8T.** `fastboot boot u-boot.img` with the kebab device tree;
   pass when the U-Boot menu shows on screen and `ufs init; scsi scan; part list scsi 0` (repeated
   for each LUN, `scsi 1` and on) lists the partitions. Booting from memory flashes nothing, but ABL
   still merges the active slot's `dtbo` into the image; if that breaks it, the test needs the other
   slot active with its `dtbo` erased, both undone after. **Passed on a KB2005 on 2026-12-07**, with
   board-id `<0x10008 0>` (patch 0003) and the other slot active with its `dtbo` erased. The menu
   showed on screen, the serial console worked over USB, and `scsi scan` and `part list` read all
   six UFS LUNs (121 partitions, none of the EFI system type). On the slot with the stock `dtbo`,
   board-id `<8 0>` stayed in fastboot, and `<0x10008 0>` dropped USB and was back in fastboot about
   10 seconds later. A second run the same day booted `<8 0>` with `dtbo` erased, so ABL does not
   need `<0x10008 0>`. Most likely `<8 0>` stayed in fastboot because no stock `dtbo` entry matches
   it; the second run also used the other slot, so the slot is not ruled out. Whether the stock
   `dtbo` caused the reset is untested. In the menu, the volume keys move the highlight and Power
   selects, with U-Boot patches 0001 and 0002 (`build/u-boot/patches/`; seen on a KB2005 on
   2026-12-07). Without them, U-Boot read both volume keys as held down all the time, because their
   pins, PM8150 GPIO 6 and 7, read low whether pressed or not. U-Boot's generic PMIC GPIO driver
   turns their pull-up off; 0001 moves them to `qcom_spmi_gpio`. And U-Boot's SPMI driver wrote two
   bytes for each one-byte write, so each write also put 0x00 in the next register: writing a pin's
   mode register (0x40) cleared its power source (0x41) to VIN0, and the pulled-up pins read low
   from there. 0002 sends one byte. Boot images from memory after `adb reboot bootloader`: in the
   2026-12-07 runs, `fastboot boot` failed twice in a fastboot the phone reached by itself after a
   `poweroff` with slot `_b` active, most likely after a failed boot of `_b` (no keys were pressed),
   and the phone fell back to LineageOS on its usual slot, `_a` (#20).
2. **The menu boots Linux and LineageOS on the 8T.** First public release. The plan puts osier in
   the active slot's `recovery` partition, so a normal power-on still starts Android and restarting
   into recovery opens the menu. U-Boot has run only with the `dtbo` partition erased, and LineageOS
   needs `dtbo_a`, so this needs ABL to merge the recovery image's own `recovery_dtbo` instead.
   First try, on a KB2005 on 2026-12-07: osier's image repacked with a `recovery_dtbo` of one
   overlay (the device tree's `qcom,msm-id` and `qcom,board-id`, no fragments), flashed to
   `recovery_a`. ABL went straight back to fastboot, both through `fastboot reboot-recovery` and
   through the bootloader's Recovery item; with LineageOS's recovery back in place, `fastboot
   reboot-recovery` started it. Qualcomm's ABL source for this chip explains it: ABL applies
   overlays with Android's libufdt, which refuses an overlay without a `/__fixups__` node, and a
   refused overlay sends ABL back to fastboot. A fragment-less overlay has none. The build now makes
   `u-boot-oneplus-kebab-recovery.img`, whose four overlays copy the matching properties of
   LineageOS's (`qcom,board-id`, `oplus,dtsi_no`, `oplus,pcb_range`) and each change one property
   under `&soc`. That libufdt code applies them to osier's device tree. On the KB2005 on 2026-12-07
   these overlays alone were refused too; with `oplus,dtsi_no` and `oplus,pcb_range` also in osier's
   device tree (Linux patch 0004), osier started from `recovery_a`, both through the bootloader's
   Recovery item and through LineageOS's "Restart, Recovery", and U-Boot read the overlay's marker
   in its device tree. That restart left `misc` as it was, but `misc` already held
   `bootonce-bootloader`, and Android's `init` writes `boot-recovery` on a restart to recovery when
   that field is empty, so whether the route is safe is under test. The next start, a Power and
   Volume Up reset, went to LineageOS. **Linux: the menu's "Linux shell" booted on a KB2005 on
   2026-12-07**, from memory with the other slot active and its `dtbo` erased, as in milestone 1.
   Mainline Linux v7.3 came up with a busybox shell on the screen (simpledrm and fbcon) and over USB
   (`/dev/cu.usbmodemosier1` on a Mac), with no storage driver, so it saw none of the phone's disks.
   Two runs: before and after review added the FIT pin and took out kexec; `/dev/mem` was already
   gone in both. After `poweroff`, with USB connected, the phone came back in fastboot mode by
   itself. **The recovery image with the Linux shell ran on a KB2005 on 2026-12-07 and 2026-12-08**,
   in a test session and then an install session: osier opened only on LineageOS's Restart →
   Recovery (with `misc`'s command field already filled), and a plain power-on after it started
   LineageOS; the menu worked on the keys alone; the Linux shell started from both images; and
   Power, Volume Up and Volume Down held for about 15 seconds from power-off reached fastboot. Under
   the recovery design the "LineageOS" entry is a restart, and it started LineageOS; osier starting
   LineageOS itself is a later goal. Since 2026-12-08 the reference phone keeps osier, built at
   `7e298e6`, in `recovery_a`. Once, the Linux shell's screen went dark a moment after it started
   (#29).
3. **The layout and installer**: three or more OSes on one phone.
4. **A second Android ROM** with its own data partition, by editing that ROM's `fstab`.
5. **More phones**: the OnePlus 8 and 8 Pro first, tested by their owners.
