# Publishing

How osier goes public. Issue #28 tracks the first release as a checklist. Sending patches to U-Boot
and Linux, and the AI disclosure that goes with them, is in [upstream.md](upstream.md).

## Plan

- **Home**: the osier repo on the maintainer's own forge, mirrored to GitHub or Codeberg so phone
  owners find it. The GitHub account `osier` belongs to someone else, so the mirror needs another
  org name.
- **When**: public once milestone 1 passes and its guide is written.
- **Guides** open with the step that flashes nothing (`fastboot boot`), say which writes it may
  still need (the active slot, `dtbo`), and give the way back before the install.
- **Releases**: a build script that runs in a container, and prebuilt images with checksums, since
  most owners won't build U-Boot.
- **Reports**: a support table per phone model and a short report form, so owners of models we don't
  have can say what works.
- **Licence**: U-Boot is GPL-2.0, so anything built from it is too. The installer and docs need a
  licence chosen before release.
- **Distributions**: Nura (postmarketOS) bans AI-assisted contributions, so we can't package osier
  for Nura ourselves.

## Name check

Checked 2026-12-07:

- No package named `osier` in Alpine (edge), Arch (official or AUR) or Debian.
- PyPI's `osier` is an energy-system modelling tool; npm's is an empty package last changed in 2022.
  Neither is near this field. crates.io has none.
- Domains: `osier.io`, `osier.sh` and `osierboot.org` returned no registration through RDAP, so they
  look free; confirm at a registrar. `osier.dev`, `.org`, `.net` and `.app` are registered.
- Trademarks: not checked. Search the USPTO and EUIPO databases before the first public release.

