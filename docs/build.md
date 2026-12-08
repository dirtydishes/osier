# The build

Needs Docker (or Podman, with `CONTAINER_ENGINE=podman`), about 400 MB of disk for the source cache,
plus temporary space inside the container for a Linux kernel build.

```sh
./build.sh oneplus-kebab
cd out/oneplus-kebab && sha256sum -c SHA256SUMS     # shasum -a 256 -c on macOS
```

`build.sh` builds the container and runs `build/build-in-container.sh` in it, which does the work
and runs every check below. A build that fails a check publishes nothing.

## Outputs

The script keeps Linux and U-Boot as shallow bare repositories in `cache/` beside busybox's release
tarball (checked against its SHA-256), and writes `out/<device>/`:

- `u-boot-oneplus-kebab.img`: U-Boot as an Android boot image, for `fastboot boot`, with the Linux
  shell in its ramdisk section.
- `u-boot-oneplus-kebab-recovery.img`: the same image with a `recovery_dtbo`, for the `recovery`
  partition; see [the recovery image](#the-recovery-image).
- `sm8250-oneplus-kebab.dtb`: the device tree inside them.
- `linux-oneplus-kebab.config`: the Linux kernel's configuration.
- `SHA256SUMS` and `BUILDINFO`: checksums, and the sources, patches and toolchain used.

The same commit gives the same bytes on arm64 and amd64 hosts, so a rebuild checks an image: its
`SHA256SUMS` must match. Files appear in `out/` only when a build completes, `SHA256SUMS` last:
check a set with `sha256sum -c SHA256SUMS`, which fails if publishing stopped part way. Two builds
of the same device take turns on its folder in `out/`.

## Pins

Every input is pinned, so that sameness holds:

- the container: `build/Containerfile` pins the Debian base image by digest and its packages to a
  snapshot.debian.org date; change both together;
- busybox: `build/initramfs/busybox.env`, by version, URL on the same snapshot date, and SHA-256;
- Linux and U-Boot: each device's `device.env`, by tag (`LINUX_REF`, `UBOOT_REF`) and the commit the
  tag must resolve to (`LINUX_COMMIT`, `UBOOT_COMMIT`); the build stops if a tag moves;
- Qualcomm's ABL, for its overlay library: `build/ufdt/abl.env`, by tag and commit.

## Devices

Each device lives in `devices/<name>/`, and `./build.sh <name>` builds it:

- `device.env`: its device tree (`DTS`, and the `compatible` the build checks for), pinned Linux and
  U-Boot versions, and boot image layout (header v2 only), copied from its LineageOS `boot.img`;
- `linux.config`: kernel settings the Linux shell needs on this device, merged after
  `build/linux/osier.config`;
- `linux-patches/`: device-tree patches not yet in Linux, applied in name order with `git am`;
- `recovery-dtbo/`, optional: recovery overlays, with `RECOVERY_DTBO_IDS` in `device.env`;
- `README.md`: the device's facts.

U-Boot patches not yet in U-Boot sit in `build/u-boot/patches/` and apply to every device's build,
in name order with `git apply`. `BUILDINFO` lists every patch and overlay source with its SHA-256.
[upstream.md](upstream.md) says how patches are numbered and sent.

## Checks

The build fails unless:

- U-Boot's final `.config` holds every safety setting in `build/u-boot/osier.config` (listed again
  in `build/build-in-container.sh`), and U-Boot has no capsule support;
- U-Boot's built-in environment passes `build/u-boot/check-env.sh`; see [menu.md](menu.md);
- the Linux shell's kernel config, initramfs and FIT pass their checks; see
  [linux-shell.md](linux-shell.md);
- each recovery overlay applies as ABL would apply it; see below;
- each image fits a 96 MiB `boot` or `recovery` partition.

## The recovery image

A device with a `recovery-dtbo/` folder also gets a recovery image: the boot image, Linux shell
included, plus a `recovery_dtbo` that holds the overlays there in name order. In recovery mode ABL
merges the entry it picks into the device tree before it starts U-Boot, and goes back to fastboot if
that fails.

The build checks each overlay with ABL's own overlay code: it fetches `LibUfdt` from Qualcomm's
SM8250 ABL (`build/ufdt/abl.env`), builds it for the build host, and applies each overlay to the
image's device tree as ABL does. The overlays must carry exactly the ids `device.env` pins
(`RECOVERY_DTBO_IDS`), in table order, and each must have one shape: osier's `model` and
`compatible`, the three ids (`qcom,board-id`, `oplus,dtsi_no`, `oplus,pcb_range`), and one fragment
that adds the marker `osier,recovery-dtbo = "applied"` under `/soc@0`. Applied, each must give
exactly the device tree plus its ids and that marker, within the 2 MiB and one page ABL leaves for
the merged tree. The build also checks the two images have the same header, U-Boot, device tree and
FIT, apart from the `recovery_dtbo`.

Use the boot image for `fastboot boot`: ABL boots an image sent that way as a boot image, so it
ignores the `recovery_dtbo` and merges the active slot's `dtbo` partition. The 8T's overlays, and
why they carry OnePlus's ids, are in
[devices/oneplus-kebab/README.md](../devices/oneplus-kebab/README.md).

