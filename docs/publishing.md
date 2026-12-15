# Publishing

[GitHub](https://github.com/dirtydishes/osier) hosts the source, issues and pull requests.
[Issue #18](https://github.com/dirtydishes/osier/issues/18) tracks the first public preview.
The [guide](../README.md) covers the OnePlus 8T, backups, trial, installation, removal and
[test reports](../README.md#report-a-test). See the [licence](../README.md#licence) for terms.

## Source preview

- Check the [name search](#name-check) and record any gaps. A custom domain is optional.
- Review all branches, tags, commits, author addresses, issues, pull requests, comments
  and attachments before publication. Keep personal data and phone backups private.
- Run the [build and checksum checks](build.md) and compare the results with the tested build.
  Check the guide against the [phone tests](milestones.md).
- Get the maintainer's approval before publishing. Verify a signed-out reader can read the
  guide, clone `main` and open the issue links. Check that GitHub Issues and pull requests
  are available as described in [Contributing](../README.md#contributing).

## Later releases

Treat prebuilt images as a separate release. Before distributing them, verify the exact images
on hardware, publish checksums and build records, and provide the corresponding source for the
binaries, including upstream sources, patches, configuration and build scripts. Review the
licences and notices for every included component first.

[Upstream contributions](upstream.md) have their own approval and AI disclosure rules. Nura
(postmarketOS) bans AI-assisted contributions.

## Name check

The GitHub account `osier` belongs to someone else. The project uses `dirtydishes/osier`.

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
