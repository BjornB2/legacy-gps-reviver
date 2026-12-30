# Third-party components

Legacy GPS Reviver source: GPL-2.0-or-later (see LICENSE).

- Pygarmin 2.0.3 — GPL-2.0-or-later, https://github.com/quentinsf/pygarmin
- mkgmap r4924 — GPL-2.0; distributed as a separate Java executable with its
  upstream license and libraries. Source: https://www.mkgmap.org.uk/download/mkgmap.html
- Osmium Tool — GPL-3.0-or-later, external command-line dependency.
  Source and licenses: https://github.com/osmcode/osmium-tool
- Geofabrik supplies regional OpenStreetMap extracts (ODbL): https://download.geofabrik.de/
- Shapely — BSD-3-Clause, https://github.com/shapely/shapely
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
