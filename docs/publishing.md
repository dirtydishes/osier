# Publishing

[Issue #28](https://git.dirtydishes.dev/dirtydishes/osier/issues/28) tracks the first public
preview. The first step is to share the source for the experimental OnePlus 8T menu. The
[guide](../README.md) covers the tested model, backups, trial, installation, removal and
[test reports](../README.md#report-a-test). See the [licence](../README.md#licence) for terms.

The GitHub account `osier` belongs to someone else. The mirror uses `dirtydishes/osier`.

## Before opening the source

- Finish the name check below. A custom domain is optional.
- Check what each forge will expose, including every branch, tag and commit, author addresses,
  issues, pull requests, comments and attachments. Keep personal data and phone backups private.
- Confirm that both repositories open on `main` at the same commit. Run the
  [build and checksum checks](build.md) on that revision and compare the results with the
  tested build. Recheck the guide against the [phone tests](milestones.md).
- Get the maintainer's approval before changing visibility on either forge. Keep the primary
  repository and the GitHub mirror private until then. After approval and publication, verify
  that a signed-out reader can find the guide and clone the right branch. Follow the
  [contribution steps](../README.md#contributing) without a forge account. Check that GitHub
  Issues on the mirror accepts reports and links to patches without posting a test issue.

## Later releases

Treat prebuilt images as a separate release. Before distributing them, verify the exact images
on hardware, publish checksums and build records, and provide the corresponding source for the
binaries, including upstream sources, patches, configuration and build scripts. Review the
licences and notices for every included component first.

[Upstream contributions](upstream.md) have their own approval and AI disclosure rules. Nura
(postmarketOS) bans AI-assisted contributions.

## Name check

On 2026-12-15 a [USPTO search](https://tmsearch.uspto.gov/) for the word `OSIER` returned
12 records. Five had exactly that name. Three of those were live, covering bags and clothing,
skin care, and accessories and stationery. None of the results listed boot software. The
accessories mark, [US registration 6087643](https://tsdr.uspto.gov/statusview/sn79262111), includes
phone and laptop cases in class 9. WIPO also lists Benelux application 1392828 in its
[international record](https://www.wipo.int/madrid/monitor/en/showData.jsp?ID=ROM.1474988).

**Open** — check EU trade marks through [TMview](https://www.tmdn.org/tmview/) or EUIPO.
The search request failed. The US word search alone cannot establish clearance.

Checked 2026-12-07:

- No package named `osier` in Alpine (edge), Arch (official or AUR) or Debian.
- PyPI's `osier` is an energy-system modelling tool; npm's is an empty package last changed in 2022.
  Neither is near this field. crates.io has none.
- Domains: `osier.io`, `osier.sh` and `osierboot.org` returned no registration through RDAP, so they
  look free; confirm at a registrar. `osier.dev`, `.org`, `.net` and `.app` are registered.
