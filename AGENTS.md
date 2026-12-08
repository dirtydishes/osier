# osier

Osier builds U-Boot images that give Snapdragon phones a multi-boot menu. Work here is the build,
its U-Boot and Linux patches, device profiles, and the docs for them. Experiments run on one phone
belong in the lab repo that owns that phone (for the reference 8T, juniper-labs).

## Check

```sh
./build.sh oneplus-kebab
cd out/oneplus-kebab && sha256sum -c SHA256SUMS     # shasum -a 256 -c on macOS
```

The build runs every safety check and publishes nothing when one fails. It gives the same bytes for
the same inputs, so a docs-only change leaves `SHA256SUMS` as it was.

## Rules

- **Safety.** On its own, the image never writes the phone's storage and never boots anything it
  finds there. Only commands a person types may write. The menu has no auto-boot, no timeout into
  an OS and no remembered choice. U-Boot never starts UFS by itself, and the Linux shell has no
  storage driver. A change that needs an exception waits for Kell's decision.
- **In step.** A menu or config change updates, in one commit, every copy the build checks:
  `build/u-boot/osier-phone.env` with the expected values in `build/u-boot/check-env.sh`, and a
  config fragment with the list `build/build-in-container.sh` holds for it.
- **Pins.** The Debian snapshot and base image digest, Linux and U-Boot tags with their commits,
  busybox and ABL change only when that is the task, in their own commit with the reason.
- **Patches.** A new patch takes the next free number in its folder, and numbers never change. Its
  message records provenance: where it came from, or what was seen, on which phone and date.
- **Phone.** Any test on a phone runs through juniper-labs' multiboot procedure, one thread on the
  phone at a time, with Kell's go-ahead for each write. Facts in the docs cite the run or issue that
  showed them, and say "untested" where none did.
- **Upstream.** Each send discloses AI help and waits for Kell's go-ahead. Nothing goes to Nura
  (postmarketOS), whose policy bans AI-assisted contributions.
- **User guide.** A change people see on the phone updates `README.md` in the same PR.
- Markdown wraps at 100 columns.

## Where things are

- `README.md` is the user guide: what osier does, install, use, remove, troubleshoot. Read it before
  changing anything a phone owner sees.
- Each device has a directory in `devices/`; read its `README.md` before working on that device. A
  new device goes in `devices/<name>/`; read `docs/build.md`, "Devices", first.
- `docs/build.md`: outputs, pins, device layout, checks, the recovery image. Read before changing
  the build or verifying an image.
- `docs/menu.md`: the menu and its safety settings. Read before changing either.
- `docs/linux-shell.md`: the Linux shell's kernel, initramfs and checks. Read before changing them.
- `docs/upstream.md`: carrying and sending patches. Read before adding or sending one.
- `docs/brief.md`: scope; read when a task's fit is unclear.
- `docs/milestones.md`: progress and what each milestone needs.
- `docs/publishing.md`: the release plan and name check.
