# Third-party notices

Frameflow links libmpv and FFmpeg and redistributes their required dynamic libraries in candidate app bundles. Each dependency retains its own license and copyrights. See the adjacent package folders for the installed notices and exact Homebrew build recipes, and `dependencies.json` for the resolved versions, original binary hashes, notice hashes and minimum macOS versions. Entries without installed notices or recipes need to be reconciled against the corresponding source before distribution.

The development snapshot uses mpv 0.42.0_1 and FFmpeg 9.1_1 from Homebrew. The mpv recipe enables libmpv and uses the default GPL build. FFmpeg enables shared libraries, GPL, version 3 license terms, VideoToolbox and AudioToolbox. Its reported configuration omits the nonfree option. Applicable licenses also include LGPL, Apache, BSD, MIT and other component-specific terms.

The inventory and recipes are provenance records. Public distribution requires a reviewed, matching corresponding-source archive and complete notices. See `docs/dependencies-and-licensing.md` in the source repository for the distribution procedure.

The distribution review prepared matching upstream inputs from the exact bundled recipes and verified the shipped notice files against the binary inventory. The local review archive and outstanding provenance, notice and relinking work are documented in [Dependency licensing and source availability](docs/dependencies-and-licensing.md).

The v0.1.1 companion notices include the exact component inventory, preserved upstream and shipped notices, and any supplemental attributions identified during review. Include the companion notices with published copies of the binary. [v0.1.1 dependency review](docs/releases/v0.1.1-licensing.md)

This software is based in part on the work of the Independent JPEG Group.

This software is based in part on the work of the FreeType Team.
