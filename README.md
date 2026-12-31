# Legacy GPS Reviver

**New maps for legacy Garmin GPS devices.**

A native macOS mapset editor, builder and uploader. Give an old GPS
current OpenStreetMap data instead of leaving useful hardware in a drawer.

Early development release. Downloadable builds are provided through GitHub Releases. Independent project;
not affiliated with, endorsed by or sponsored by Garmin.

![The native macOS app with a real built OpenStreetMap preview of central Lisbon](website/assets/compose.png)

*Actual app capture using an isolated Lisbon demo. No current-location marker or
personal map history. The previews show the built map content; GPS display may differ.*

[View the graphical website proposal](docs/website-preview.png) · [Serial connection](#serial-connection)

## Features

- Native SwiftUI/AppKit interface with MapKit preview and worldwide place search.
- Select a rectangle and drag its edges or corners to resize it. Coordinate
  entry is optional. Rectangles match the opaque footprint of eMap detail maps.
- Independent information/POI switches grouped into Land and Water, plus three detail levels.
- Exact clipping of vector lines and areas to the selected shape, including holes.
- International OpenStreetMap data, including OpenSeaMap seamark tags.
- Build old-format, non-routable Garmin IMG maps with standard monochrome symbols.
- Preview all built maps together, with one switch to show or hide their content.
- Estimate the complete mapset before building, combining unchanged compiled maps
  with estimates for new or edited maps. See the exact total after building.
- Save each compiled IMG together with selection, options, source date and hashes.
- Serial device identification; eMap map upload, full used-map backup and restore.
- Read loaded map names, space usage and rectangular extents directly from the GPS.
- Edit a complete local mapset with several named rectangles and independent layers.
- Read existing GPS maps into the editor; keep unchanged maps without rebuilding.
- Rename, resize, move or remove maps locally, with undo, redo and saved drafts.
- Review the total capacity and estimated transfer time, then write the complete set once.
- Separate written and restart-required states; packet checksums and acknowledgments
  protect the transfer without a second full-content download.
- Dutch, English, French, German and Spanish; follows macOS or choose a language in Settings.
- Universal 2 Swift executable: arm64 and x86_64 in one `.app`.

The Apple background is an orientation map. After a successful build, local
vector previews automatically cover the built rectangles; **Map Preview**
switches them off/on together. It uses the actual clipped compiler input and generated
style rules, with illustrative resolution quantization and labels. It does not
decode the IMG or emulate Garmin's exact simplification, symbols or text layout.
Changing a map’s area or options hides its stale preview until another build;
unchanged maps keep their previews.
Older maps and imported backups without preview data can be rebuilt to add one.
Only OSM vector data is exported. The optional water layers are not an official nautical chart and
do not provide assured bathymetry, clearances or complete navigation aids.

## Device support

Other map-capable Garmin models using the same serial map-transfer protocol are
likely to be compatible, but this has not been verified. Only the eMap has been
tested on physical hardware. The current release keeps map upload, backup and
restore disabled for other models until a device profile is implemented and tested.

| Device | Identify | Map upload / backup / restore |
| --- | --- | --- |
| Garmin eMap, product 111, firmware 2.90 | Tested | Tested transport; 8 MB supplementary data card |
| Other serial Garmin models | General protocol discovery | Blocked until a model profile is implemented and tested |

The eMap transport completed a real A → different B → restored A experiment:
all five restored map subfiles were byte-identical to the device backup.
That transport predates this UI. A full 8 MB map and recovery after cable/power
loss have not been tested. There is no automatic upload resume.

Only supplementary map region 10 is written. Firmware and the internal basemap
are never written. Backup means all files in the active supplementary map set,
not a raw dump of unused card space; it does not include settings or waypoints.

![Saved Lisbon demo map versions with their real compiled sizes in Map History](website/assets/history.png)

*Real local demo builds at Compact, Standard and Fine detail. These maps have not
been sent to a GPS; transfer and verification remain separate steps.*

## Download and install

Get the Universal 2 `.dmg` or `.zip` from [GitHub Releases](https://github.com/BjornB2/legacy-gps-reviver/releases).
It includes Python, Java, Osmium and the map compiler for Apple Silicon and Intel.
Users do **not** need Homebrew or a development environment. macOS 26 or later is required.

1. Open the disk image and drag **Legacy GPS Reviver** to **Applications**.
2. Open the app once. This early release is ad-hoc signed, without a verified
   Developer ID, and is **not notarized**.
3. If macOS blocks it, open **System Settings → Privacy & Security → Open Anyway**
   for Legacy GPS Reviver, then confirm. See [Apple's instructions](https://support.apple.com/en-us/102445).

Checksums and corresponding third-party sources accompany each release.
The USB-to-serial adapter can still need its manufacturer's macOS driver.

## Build on either Mac architecture

Requirements: macOS 26+, Swift 6.2+ command line tools, Python 3.14, Java 17 and Osmium Tool.
Homebrew has native packages for both Apple Silicon and Intel:

```sh
brew install python@3.14 openjdk@17 osmium-tool
xcode-select --install # only if command line tools are absent
./scripts/setup.sh
./scripts/build.sh --install --open
```

`setup.sh` creates a local virtual environment and downloads a pinned mkgmap
release after checking SHA-256. It doesn't install Python or Java globally.
`build.sh` cross-compiles both Swift architectures and merges them with `lipo`.
Build products live under `~/Library/Developer/LegacyGPSReviver/` to avoid
cloud-folder metadata invalidating signatures. `build/APP-PATH.txt` records
the result. `--install` additionally copies the app to `~/Applications`;
without that flag, nothing is installed into Applications.
For optimized builds add `--release`.

The developer build above uses its local `.venv` and host tools. Keep that source
folder in place. Distributed release packages instead bundle architecture-specific
runtimes inside the app. See [release packaging](docs/RELEASING.md) for the separate
portable build, validation and publication process. Intel execution is checked
under Rosetta during local packaging; additional physical Intel hardware testing
remains welcome.

## Serial connection

You need the original Garmin serial interface cable **and a USB-to-RS-232 adapter**:

**Mac (USB-C / USB-A) → USB-to-RS-232 adapter (DB9) → Garmin serial cable → GPS**

Use a real RS-232 adapter, not a TTL UART cable. Choose one with a macOS driver
compatible with your macOS version and Mac architecture; driver requirements
depend on the adapter manufacturer. A Mac with only USB-C may also need a
USB-C-to-USB-A adapter or hub. The app does not install adapter drivers.

1. Connect the adapter, original cable and powered-on GPS.
2. On the eMap, set its serial interface to **GARMIN**, rather than NMEA.
3. In **GPS Device**, select the detected `/dev/cu.*` port and read device info.
4. If the port is missing, check the adapter connection and its manufacturer's
   macOS driver instructions. Close other software using the same port.

No GPS connection is required to select areas, build maps or browse map history.
Choose **Read GPS** to load the existing supplementary maps into the local editor.
Unchanged files are reused from a matching local snapshot, or read once when
necessary. Editing the local set does not write to the GPS. The final **Write map
set to GPS** action replaces the complete supplementary set in one transfer; it
checks the total size against card capacity without reading free space or map
content again.

## Several maps, one data card

![Several named rectangles in the mapset editor, using an isolated Lisbon demo](website/assets/device-maps.png)

Build a set of named rectangular maps, each with its own detail level and layers.
The left column lists the complete local set; click a row or inside a rectangle to
select it. Rename, move, resize and remove maps locally, then build only those
that changed. One continuous progress bar covers the complete build, and all
available built previews appear together.

The eMap write path replaces its supplementary mapset. Prepare all your changes
first and send the complete set once, rather than retransmitting it after every
small edit. The editor shows the estimated total and transfer time before building,
then the exact total before writing. Changes must fit the total card capacity.

Existing maps whose original build settings can be matched locally are editable.
Other maps can be kept, renamed or removed; **Rebuild from OpenStreetMap** explicitly
replaces their content when you want editable layers and geometry.

*Screenshots use an isolated Lisbon demo, with no personal location or actual
connected-device data.*

## Use

1. In **GPS Device**, choose the USB serial port and read device info. The device’s
   serial interface must be set to **GARMIN**, not NMEA.
2. Choose **Read GPS** to load existing maps, or **New map** to draw a new rectangle.
3. Select each map in the left column or on the map. Give it a name, drag its edges
   or corners to resize it, or drag inside the selected rectangle to move it.
4. Choose independent detail and information switches under **Land** and **Water**.
   Add more rectangles as needed. Renames and removals are staged locally; undo,
   redo and **Save map set** remain available.
5. Review the total estimate, then choose **Build map set**. Unchanged maps are
   reused; changed maps are built locally. Inspect all previews and the exact size.
6. Choose **Write map set to GPS** to replace the complete supplementary set once.
   No free-space or full-content read is performed during this write.
7. Restart the GPS and choose **GPS restarted: read map details** to refresh names,
   rectangular coverage and free space without downloading all map content.

During a transfer the GPS can display **Transferring**. The app records the phase
and confirmed bytes in `restore-result.json`, retaining previous attempts under
the snapshot's `transfers/` folder. Preparing flash uses a longer timeout than
normal data packets. A failure during preparation can already have removed the
old detail map even when zero data bytes were confirmed. Restart before retrying.
If all bytes were confirmed but finishing was not, restart and inspect the map details before retrying.
After any upload the app clears cached device recognition; read device info
again after restarting. Serial transfers of several megabytes take minutes.

⌘N creates a map; ⇧⌘B builds; ⇧⌘H opens history; ⇧⌘D opens the GPS page;
⌃⌘I toggles the inspector. Standard macOS Settings uses ⌘,.

**Automatic Download** is enabled for new maps. You do not need an extract.
Turn it off only to select a local OSM file. The size estimate changes with the
area, detail and selected information without downloading or building. It is an
indicative range, not a capacity guarantee; only the compiled size is exact.
Changing options replaces that map’s exact result with an estimate. Unchanged
compiled maps contribute their known size to the set total.
Buildings default to off for new maps; existing saved recipes keep their choices.
New maps enable only place names, roads, and water/waterways.
Paths, nature/parks, buildings and other POIs start off. Switches are independent;
there are no map-type presets. Existing drafts/history keep their saved choices.
Resize an existing selection directly on the map: corner/edge handles work
without entering drawing mode. Drag away from the boundary to pan normally.
Old circular or polygonal recipes open as their enclosing rectangle for new builds.
Escape cancels an active edit. Editing is disabled while an operation is busy.

## Worldwide sources

The default is **Local Regional Extract**. The app uses Geofabrik's worldwide
region catalog to select the smallest covering dataset, or complete smaller
subregions where that reduces the download. PBF files are downloaded once into
`extracts/`, checked with Osmium and reused. Interrupted downloads use Range /
If-Range when the server supplies a validator. Failed updates retain the previous
complete dataset. Each automatic PBF download is bounded to 3 GB and checks
available disk space before starting.

Osmium's smart extraction keeps complete ways and multipolygon members; category
filtering happens locally. The existing exact clip then cuts vectors to the
selected rectangle. Selection cuts are cached independently of detail
and POI filters. Source regions, URLs, modification dates and SHA-256 values are
saved with each map. **Update extract** refreshes source data explicitly;
leave it off to reuse the saved datasets without another network request.

A manually selected `.osm.pbf` works directly, as do `.osm` / `.xml` extracts.
There is no Netherlands-only provider logic. The first download can be sizeable;
using the saved regional data for a new selection or different content requires
no Overpass calls. Missing automatic coverage produces an explicit local-file
choice, rather than silently dropping part of the selection. Extract cache
preparation is locked so multiple app/CLI instances cannot overwrite each other's
partial datasets or selection files.

**Online by Area** retains the optional Overpass route (maximum 2,500 km²),
with a bounded OSM API fallback for very small selections. Public services can
refuse or throttle requests. This mode requests only selected category filters
and descendant geometry, with a 120-second query budget and 512 MiB server
memory request; those are client requests, not guaranteed server capacity.

Large online bounding boxes are divided into roughly 100 km² parts and fetched
sequentially. Each completed part is cached, so a failed later part does not
force a full restart. Responses are validated/trimmed with streaming XML parsing;
a disk-backed merge deduplicates IDs and retains the newest element versions.
Complete ways and multipolygons are merged before exact clipping, preserving
geometry across download seams. Download size and compiled IMG size differ:
hundreds of megabytes of source XML can become a few megabytes on the GPS.

All workers share a host-level download queue, including independent test/CLI
stores. Requests are serialized with at least 15 seconds of cooldown (longer
after long requests). HTTP 429/503/504 responses honor `Retry-After`, with a
bounded 60/120/240-second backoff when it is absent. The UI shows the waiting
countdown; Stop remains available. At most three attempts are made; longer
server delays pause with a clear message. Cooldown survives app restart in
`~/Library/Caches/LegacyGPSReviver/download-queue/`. The app does not switch
providers when rate limited. Completed tiles survive interruption, including
when **Download Again** was enabled. `REVIVER_RATE_DIR` isolates queue state
for mocked tests; unit tests do not send live map requests.

The Overpass endpoint is configurable, including a self-hosted instance.
Use a private service/extract pipeline before distributing at scale:
[Overpass usage guidance](https://dev.overpass-api.de/overpass-doc/en/preface/commons.html).
Downloads are cached; choose **Download Again** to fetch again.
Data coverage varies. Missing relation members are not fabricated; incomplete
multipolygons from bounding-box APIs are skipped. Prefer complete local extracts.
Polar areas above 89° and selections spanning more than half the globe are
rejected. Small antimeridian-crossing selections are split for downloads/clipping.
Legacy Latin-1 labels use mkgmap's transliteration; non-Latin scripts cannot be
displayed natively on the eMap and need international field testing.

## Storage and privacy

All drafts, map history, source cache, hashes and logs stay in
`~/Library/Application Support/LegacyGPSReviver/`. Back up that directory yourself.
Snapshots are never implicitly deleted. Nothing in that directory belongs in
this source repository. Place search and the background map use Apple services;
the built-map preview is rendered locally from data saved with the build;
automatic regional downloading requests catalog/PBF files from Geofabrik;
local extraction keeps the selected geometry on the Mac. Only the optional
Overpass mode sends selected bounding boxes to its configured service.
No analytics, account or cloud sync is included.

**My Location** (crosshair on the map above the zoom controls, ⇧⌘L) requests one macOS
location fix and centers the map. Authorization is requested only after this
explicit action: no location manager or location tracking starts on launch.
The fix stays in memory and does not change the selected area. The marker is
clickable. With a supported GPS connected, **GPS-positie** can instead read its
last reported position; that may be older and is labeled accordingly. Ordinary
GPS identification does not fetch a position.

For isolated tests set `REVIVER_STORE=/tmp/reviver-test`.
`REVIVER_PYTHON=/path/to/python` overrides the build's interpreter location.
For an explicit read-only connection at launch, set
`REVIVER_CONNECT_PORT=/dev/cu.your-port`; ordinary launches wait for the user
to choose **Read Device Information**.

## Development

```sh
./scripts/test.sh
./scripts/build.sh
```

The JSON-lines worker can be used without the UI:

```sh
.venv/bin/python backend/worker.py list --root /tmp/reviver-example
.venv/bin/python backend/worker.py doctor --root /tmp/reviver-example
```

Tests use a temporary build directory and work around a missing TestingMacros
discovery in the current Swift 6.4 Command Line Tools. The app builds with the
native SwiftPM engine; Swift 6.4 prints a deprecation warning for that engine.
There are no Swift source warnings in that build.

`Sources/LegacyGPSReviverKit` contains pure geometry/settings models;
`Sources/LegacyGPSReviver` is the native UI. `backend/worker.py` orchestrates
source data, clipping, mkgmap and the Pygarmin-derived transport.

## Contributing and license

GPL-2.0-or-later for this project's source; see [LICENSE](LICENSE) and
[third-party notices](THIRD-PARTY-NOTICES.md). OpenStreetMap data is separately
licensed under ODbL 1.0; generated snapshots carry attribution and license text.

Device contributions should include product ID, firmware, adapter/OS, a small
synthetic or redistributable test map and a verified backup → replace → restore
result. Do not enable writing solely because a device advertises a protocol.
Do not post personal tracks, coordinates, serial-number logs or map backups in issues.
