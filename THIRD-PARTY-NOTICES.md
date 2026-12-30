# Third-party components

Legacy GPS Reviver source: GPL-2.0-or-later (see LICENSE).

- Pygarmin 2.0.3 — GPL-2.0-or-later, https://github.com/quentinsf/pygarmin
- mkgmap r4924 — upstream GPL-2.0-only OR GPL-3.0-only; the GPL-3.0 option is
  used with its LGPL-3.0 OSMPBF dependency in this release. It is a separate Java executable with its
  upstream license and libraries. Source: https://www.mkgmap.org.uk/download/mkgmap.html
- Osmium Tool — GPL-3.0-or-later, bundled as a separate command-line program.
  Source and licenses: https://github.com/osmcode/osmium-tool
- Geofabrik supplies regional OpenStreetMap extracts (ODbL): https://download.geofabrik.de/
- Shapely — BSD-3-Clause, https://github.com/shapely/shapely
- GEOS 3.14.1 — LGPL-2.1-or-later; library source and LGPL notice accompany releases.
- Shapely's NumPy and GEOS dependencies retain their own licenses in the
  installed Python distribution. All transitive Python notices are retained
  by pip; list versions with `python -m pip freeze`.
- OpenStreetMap data, including OpenSeaMap seamark tags — ODbL 1.0,
  © OpenStreetMap contributors, https://www.openstreetmap.org/copyright
- Apple MapKit supplies the preview and place search under Apple's terms;
  its imagery is never exported into the generated Garmin map.

BAMA by Dave Ebbelaar (MIT) informed the Swift package, native UI and validation
workflow. https://github.com/daveebbelaar/bama
The app is implemented for this project; no BAMA runtime is required.

Garmin is a trademark of Garmin Ltd. or its subsidiaries. This independent
project is not affiliated with, endorsed by or sponsored by Garmin.

## Standalone release runtimes

- CPython 3.14.11, Python Build Standalone 20261215 — PSF and component licenses;
  original runtime license files remain in each Python directory.
- Eclipse Temurin JRE 17.0.21.1+2 — GPL-2.0 with Classpath Exception;
  original `legal/` files remain in each Java directory.
- Boost 1.92.0 — BSL-1.0; Osmium uses the bundled native libraries.
- LZ4 — BSD-2-Clause and upstream notices, retained with each native build.
- mkgmap's Fastutil 6.5.15 subset — Apache-2.0 and retained CERN permissive
  notices; all included classes match the untrimmed upstream binary.
- OSMPBF 1.3.3 — LGPL-3.0-or-later, including original schema notices.
- Protobuf Java 2.5.0 — upstream BSD-3-Clause notice.

`packaging/source-lock.json` records exact source archives and hashes.
`packaging/notices/` contains the additional verbatim notices copied into
`Contents/Resources/Licenses/third-party`. Release downloads include
`Sources.tar.gz` with the exact application source, upstream component sources,
patches and build instructions. No written source offer is substituted.
