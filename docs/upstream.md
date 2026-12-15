# Patches and upstream

Osier carries patches to U-Boot and Linux only until they land upstream. This file says where each
kind of work belongs, how osier carries a patch meanwhile, and how one is sent.

## Where the work goes

| Piece | Home |
|---|---|
| Device trees | Linux, through the kernel lists. For the 8T, start by testing and reviewing the "Add OnePlus 8T" series (v6, 2026-11-20) |
| U-Boot changes | U-Boot's Snapdragon tree, https://source.denx.de/u-boot/custodians/u-boot-snapdragon.git, list `u-boot-qcom@groups.io` (maintainers Casey Connolly and Neil Armstrong) |
| Menu setup, layout, installer, recipes, device profiles, guides, release images | The osier repo |

## Carrying a patch

| Kind | Where | Applied |
|---|---|---|
| U-Boot | `build/u-boot/patches/NNNN-<subject>.patch` | to every device's build, in name order, with `git apply`, which takes each file whole or not at all |
| Linux, one device | `devices/<name>/linux-patches/NNNN-<subject>.patch` (or `.mbox` for a series) | to that device's Linux tree, in name order, with `git am` |

- **Numbering.** A new patch takes the next free four-digit number in its folder. Numbers never
  change once merged: issues, commit messages, docs and `BUILDINFO` cite patches by number.
- **Provenance.** `BUILDINFO` records each patch file with its SHA-256, so editing a patch's message
  changes the record as well as the review.
  - A patch from elsewhere, such as Linux `0001`, the "Add OnePlus 8T" series, is kept as
    downloaded; `device.env` names its author, version, message-id and download URL.
  - Osier's own patches carry `From: osier <build@osier.invalid>` and a message that says what was
    seen, on which phone and date, and why the change fixes it. Linux ones end their subject in
    "(osier)" and open with "Local osier patch on top of the ... series; not sent upstream." U-Boot
    ones say "Not yet sent upstream; carried by osier against U-Boot v2026.10." or describe a
    general U-Boot bug in upstream's form.
- **Removal.** When upstream takes a patch and osier's pin moves past it, delete the file; leave the
  gap in the numbers.

## Sending upstream

Get the maintainer's approval before each send and link the outcome from its GitHub issue.
The patch numbers below refer to U-Boot patches in `build/u-boot/patches/`.

- [SPMI byte count](https://github.com/dirtydishes/osier/issues/6) (0002) needs the
  [wording fixes](https://github.com/dirtydishes/osier/issues/1) first.
- [PM8150 GPIO](https://github.com/dirtydishes/osier/issues/7) (0001) remains untested alone.
- [USB serial disconnect](https://github.com/dirtydishes/osier/issues/8) covers 0004 and 0005.
- [USB serial host wait](https://github.com/dirtydishes/osier/issues/9) covers 0003.

**AI disclosure.** Linux accepts AI-assisted patches with disclosure and the submitter's own
`Signed-off-by`. U-Boot's `process.rst` and `sending_patches.rst` say nothing on AI (checked
2026-12-07); disclose anyway and ask the Snapdragon list before the first large series. Nura
(postmarketOS) bans AI-assisted contributions, so nothing from osier goes to Nura.

