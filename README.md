# Osier

Osier is a multi-boot system for Snapdragon phones: a boot menu that starts Linux, LineageOS and,
later, other Android ROMs from one phone, each in its own partition. Until the first milestone
works, this README is the project brief: scope, milestones and publishing plan.

Scope decided on 2026-12-07.

## Why it can be general

A phone's signed bootloader (Qualcomm's ABL on Snapdragon) can't be replaced, but once unlocked it
loads whatever boot image sits in the active slot. Osier puts U-Boot there. U-Boot builds one image
for every Snapdragon board (`qcom_defconfig` plus `qcom-phone.config`) and takes each board's device
tree from Linux. So a phone's support rests mostly on its device tree, not on code of ours.

## Scope

**Built for any Snapdragon phone that U-Boot runs on; promised only for the OnePlus 8T at first.**
The 8T (`kebab`) is the reference device: we test it. Other phones join when an owner adds a device
profile and tests it. The OnePlus 8 (`instantnoodle`) and 8 Pro (`instantnoodlep`) come first, since
they share the 8T's chip and most of its device tree.

Out of scope: MediaTek, Exynos and Google Tensor phones, which boot differently, and any phone whose
bootloader can't be unlocked.

## What osier is

- **A boot menu**: a U-Boot setup driven by the volume and power keys. It lists the installed OSes
  and boots the one picked.
- **A partition layout**: a fixed convention for where each OS lives once `userdata` is shrunk, with
  labelled partitions (for example `osier_linux`) that the menu finds.
- **An installer**: a tool run from a computer that shrinks `userdata`, makes the partitions,
  installs the menu, and undoes all of it.
- **OS recipes**: how to put each Linux distro or Android ROM into its own partition. Linux first,
  more Android ROMs later.
- **Device profiles**: each phone's partition layout and quirks, such as the stock `dtbo` that
  breaks mainline device trees on the 8T.
- **Upstream patches**: booting Android properly from U-Boot (slot suffix, verified-boot state,
  `dtbo` overlay) and device-tree fixes. These go to U-Boot and Linux, not into osier's repo.

## What osier is not

- Not a ROM, a Linux distro or a kernel.
- Not a Linux port: it relies on device trees that Linux already has, or that are on their way there.
- Not a bootloader replacement: ABL still runs first, and fastboot stays as the way back.

## Build

Needs Docker (or Podman, with `CONTAINER_ENGINE=podman`) and about 400 MB of disk for the source
cache.

```sh
./build.sh oneplus-kebab
```

The script builds a pinned Debian container (base image by digest, packages from a fixed
snapshot.debian.org date), keeps Linux and U-Boot as shallow bare repositories in `cache/`, and
writes `out/oneplus-kebab/`:

- `u-boot-oneplus-kebab.img`: U-Boot as an Android boot image, for `fastboot boot`.
- `u-boot-oneplus-kebab-recovery.img`: the same image with a `recovery_dtbo`, for the
  `recovery` partition; see milestone 2.
- `sm8250-oneplus-kebab.dtb`: the device tree inside them.
- `SHA256SUMS` and `BUILDINFO`: checksums, and the sources, patches and toolchain used.

The same commit gives the same bytes on arm64 and amd64 hosts. Files appear in `out/` only when a
build completes. Each device lives in `devices/<name>/`: a `device.env` with its pinned versions and
boot image layout, and `linux-patches/` for device-tree patches not yet in Linux, applied in name
order with `git am`. A device with a `recovery-dtbo/` folder also gets a recovery image, whose
`recovery_dtbo` holds the overlays there in name order. U-Boot patches not yet in U-Boot sit in
`build/u-boot/patches/` and apply to every device's build, in name order with `git apply`.
`BUILDINFO` lists every patch and overlay source with its SHA-256.

The image boots straight to U-Boot's menu. On its own it never writes the phone's storage and
starts nothing found on it: UEFI variables stay in memory, capsule updates are off, fastboot can't
run U-Boot commands, and the menu has no boot, USB mass storage or fastboot entry (`build/u-boot/`).
Commands typed at U-Boot's serial console can still write, as they can in any U-Boot. Only someone
with the phone plugged into a computer can reach that console, and with the bootloader unlocked
fastboot already lets them erase anything. Osier's rule is that nothing changes unless a person asks
for it (decided 2026-12-07). Milestone 1 below records the first run on a phone.

## Milestones

1. **U-Boot runs from memory on the 8T.** `fastboot boot u-boot.img` with the kebab device tree;
   pass when the U-Boot menu shows on screen and `ufs init; scsi scan; part list scsi 0` (repeated
   for each LUN, `scsi 1` and on) lists the partitions. Booting from memory flashes nothing, but ABL
   still merges the active slot's `dtbo` into the image; if that breaks it, the test needs the other
   slot active with its `dtbo` erased, both undone after.
   **Passed on a KB2005 on 2026-12-07**, with board-id `<0x10008 0>` (patch 0003) and the other
   slot active with its `dtbo` erased. The menu showed on screen, the serial console worked over
   USB, and `scsi scan` and `part list` read all six UFS LUNs (121 partitions, none of the EFI
   system type). On the slot with the stock `dtbo`, board-id `<8 0>` stayed in fastboot, and
   `<0x10008 0>` dropped USB and was back in fastboot about 10 seconds later. A second run the same
   day booted `<8 0>` with `dtbo` erased, so ABL does not need `<0x10008 0>`. Most likely `<8 0>`
   stayed in fastboot because no stock `dtbo` entry matches it; the second run also used the other
   slot, so the slot is not ruled out. Whether the stock `dtbo` caused the reset is
   untested. In the menu, the volume keys move the highlight and Power selects, with U-Boot patches
   0001 and 0002 (`build/u-boot/patches/`; seen on a KB2005 on 2026-12-07). Without them, U-Boot
   read both volume keys as held down all the time, because their pins, PM8150 GPIO 6 and 7, read
   low whether pressed or not. U-Boot's generic PMIC GPIO driver turns their pull-up off; 0001 moves
   them to `qcom_spmi_gpio`. And U-Boot's SPMI driver wrote two bytes for each one-byte write, so
   each write also put 0x00 in the next register: writing a pin's mode register (0x40) cleared its
   power source (0x41) to VIN0, and the pulled-up pins read low from there. 0002 sends one byte.
   Boot images from memory after `adb reboot bootloader`: in the 2026-12-07 runs, `fastboot boot`
   failed twice when fastboot had been entered from power-off by holding Volume Up, Volume Down and
   Power, and the phone fell back to LineageOS on its usual slot, `_a`.
2. **The menu boots Linux and LineageOS on the 8T.** First public release.
   The plan puts osier in the active slot's `recovery` partition, so a normal power-on still starts
   Android and restarting into recovery opens the menu. U-Boot has run only with the `dtbo` partition
   erased, and LineageOS needs `dtbo_a`, so this needs ABL to merge the recovery image's own
   `recovery_dtbo` instead. First try, on a KB2005 on 2026-12-07: osier's
   image repacked with a `recovery_dtbo` of one overlay (the device tree's `qcom,msm-id` and
   `qcom,board-id`, no fragments), flashed to `recovery_a`. ABL went straight back to fastboot,
   both through `fastboot reboot-recovery` and through the bootloader's Recovery item; with
   LineageOS's recovery back in place, `fastboot reboot-recovery` started it. Qualcomm's ABL source
   for this chip explains it: ABL applies overlays with Android's libufdt, which refuses an
   overlay without a `/__fixups__` node, and a refused overlay sends ABL back to fastboot. A
   fragment-less overlay has none. The build now makes `u-boot-oneplus-kebab-recovery.img`, whose
   four overlays copy the matching properties of LineageOS's (`qcom,board-id`, `oplus,dtsi_no`,
   `oplus,pcb_range`) and each change one property under `&soc`. That libufdt code applies them
   to osier's device tree. On the KB2005 on 2026-12-07 these overlays alone were refused too;
   with `oplus,dtsi_no` and `oplus,pcb_range` also in osier's device tree (Linux patch 0004),
   osier started from `recovery_a`, both through the bootloader's Recovery item and through
   LineageOS's "Restart, Recovery", and U-Boot read the overlay's marker in its device tree.
   That restart leaves `misc` alone, so the next power-on starts LineageOS again.
3. **The layout and installer**: three or more OSes on one phone.
4. **A second Android ROM** with its own data partition, by editing that ROM's `fstab`.
5. **More phones**: the OnePlus 8 and 8 Pro first, tested by their owners.

## Where the work goes

| Piece | Home |
|---|---|
| Device trees | Linux, through the kernel lists. For the 8T, start by testing and reviewing the "Add OnePlus 8T" series (v6, 2026-11-20) |
| U-Boot changes | U-Boot's Snapdragon tree, https://source.denx.de/u-boot/custodians/u-boot-snapdragon.git, list `u-boot-qcom@groups.io` (maintainers Casey Connolly and Neil Armstrong) |
| Menu setup, layout, installer, recipes, device profiles, guides, release images | The osier repo |

## Publishing

- **Home**: the osier repo on the maintainer's own forge, mirrored to GitHub or Codeberg so phone
  owners find it.
  The GitHub account `osier` belongs to someone else, so the mirror needs another org name.
- **When**: public once milestone 1 passes and its guide is written.
- **Guides** open with the step that flashes nothing (`fastboot boot`), say which writes it may still
  need (the active slot, `dtbo`), and give the way back before the install.
- **Releases**: a build script that runs in a container, and prebuilt images with checksums, since
  most owners won't build U-Boot.
- **Reports**: a support table per phone model and a short report form, so owners of models we
  don't have can say what works.
- **Licence**: U-Boot is GPL-2.0, so anything built from it is too. The installer and docs need a
  licence chosen before release.
- **AI disclosure**: Linux accepts AI-assisted patches with disclosure and the submitter's own
  `Signed-off-by`. U-Boot's `process.rst` and `sending_patches.rst` say nothing on AI (checked
  2026-12-07); disclose anyway and ask the Snapdragon list before the first large series. Nura
  (postmarketOS) bans AI-assisted contributions, so we can't package osier for Nura ourselves.

## Name check

Checked 2026-12-07:

- No package named `osier` in Alpine (edge), Arch (official or AUR) or Debian.
- PyPI's `osier` is an energy-system modelling tool; npm's is an empty package last changed in 2022.
  Neither is near this field. crates.io has none.
- Domains: `osier.io`, `osier.sh` and `osierboot.org` returned no registration through RDAP, so
  they look free; confirm at a registrar. `osier.dev`, `.org`, `.net` and `.app` are registered.
- Trademarks: not checked. Search the USPTO and EUIPO databases before the first public release.
