# Project brief

Osier is a multi-boot system for Snapdragon phones: a boot menu that starts Linux, LineageOS and,
later, other Android ROMs from one phone, each in its own partition. This brief sets its scope;
[milestones.md](milestones.md) says how far it has come.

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
- Not a Linux port: it relies on device trees that Linux already has, or that are on their way
  there.
- Not a bootloader replacement: ABL still runs first, and fastboot stays as the way back.

