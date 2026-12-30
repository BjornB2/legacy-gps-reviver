# Initial development build validation

## Follow-up fixes

- Pre-build estimate is always visible with a density uncertainty range;
  actual compilation overrides it only for identical options and style version.
  Four new Swift tests cover area/detail/categories, held-out data, local history
  and invalidating stale results. Calibration uses six actual style-2 builds.
- Automatic download is explicit and on for new maps; local OSM is optional.
- Street labels were absent in style 1. Style 2 assigns OSM name/ref to Garmin
  labels. An actual compiler integration test checks road, cafe and lake names.
  The user's corrected region has a 6014-byte LBL, versus 284 bytes before,
  and contains real street names. Its new IMG is 288256 bytes.
- Circle/rectangle dragging now intercepts input in the selection overlay and
  disables map scrolling/rotation/pitch while drawing. The app self-test sends
  mouse-down/drag/up through its window, asserts a completed shape for both
  tools, and checks that map center movement stays below 0.5 m. Both passed.
- Current tests: 17 Python tests (including real label compilation locally)
  and 7 Swift tests. The new labeled map still needs sending to the GPS;
  no automatic device overwrite was performed during this repair.

30 December 2026. macOS 27, Apple Silicon, Swift 6.4 Command Line Tools;
deployment target macOS 26. Source builds with Swift 6 language mode.

## Passed

- 16 Python tests: clipping a line at the actual polygon boundary; circles;
  multipolygon holes; missing nodes; invalid/self-crossing geometry;
  antimeridian splitting; category filtering; early serial replies; matching
  ACKs; exact NAK retry; bounded failure; complete/incomplete/corrupt snapshots;
  path traversal rejection; previous verification cannot mask newer failed upload.
- Three Swift Testing tests: rectangle and date-line area; geodesic circle;
  category/profile defaults.
- UI-model self-test: recipe → real worker → clipped OSM → real mkgmap → IMG
  snapshot → history reload → restore original area/settings. Water fixture:
  32,256 bytes. Uses separate temporary storage and never writes GPS hardware.
- Live Overpass download and compilation: small Tokyo area (7,680 bytes),
  plus a Dutch test area with the optimized query (32,768 bytes).
- Real serial identification through the app worker and AppModel: eMap,
  firmware 2.90, product 111, 8,388,608 bytes. An initial timeout with the
  device powered off became a successful identification after power-on.
- Build both arm64 and x86_64; `lipo` confirms both in the app executable.
- Intel Python binary wheels verified available for Shapely 2.2.0,
  NumPy 2.6.0 and Pillow 13.0.0; this is availability, not Intel execution.
- Ad hoc signature verifies on the built and installed app, including after
  the worker runs. Python bytecode is disabled inside the signed bundle.
- Local import of the pre-UI verified eMap backup and a newly built water map;
  originals remain untouched. Data stays outside the Git repository.

The earlier transport experiment completed device backup A → distinct B →
restored A and byte-compared all five subfiles. This app reuses that transport;
the new UI has not repeated a destructive upload as part of this build.

## Visual review

Window snapshots were captured with separate temporary storage: compose,
history, device, circle, polygon, and all three Settings tabs, light and dark.
Only the app's own windows were captured. Images are QA artifacts, not bundled
or committed user data. The local session folders are named `reviver-shots-*`.

- Compose: map is dominant; inspector keeps region/content/category choices
  separate; actual compiled size is shown after building. Active light/dark
  states reviewed. Native bordered buttons avoid a low-contrast filled state.
- History: selectable versions with size, date, origin and transfer state;
  details remain readable in both appearances. A single initial row leaves
  ordinary empty list space, without fabricated history.
- Device: actual connected eMap and 8 MB capacity fit the form; backup action
  is available only for the tested profile. Disconnected state is explicit.
- Geometry: initial MapKit raster overlays retained the previous circle after
  switching to polygon. Replaced with an immediate, transparent AppKit drawing
  layer; its geometry follows the camera and clears the previous path.
- Settings: standard tabbed window; source/runtime fields and connection
  options remain readable, with per-tab sizing instead of a fixed empty area.

The system and shared Space tokens provide a 4 pt layout scale. No full
Accessibility Inspector/VoiceOver audit or automated pointer-event suite was
run; coordinate entry is available as a keyboard alternative.

## Current location follow-up

- Universal2 build and code signature verification passed; 19 Python and 8
  Swift tests passed.
- App smoke check confirms Core Location remains uninitialized at startup.
  A simulated location centers the map without changing the selected area or
  requesting location access. Actual macOS permission/fix is left to the user's
  first click on My Location.
- Ordinary device probing does not request GPS position; the separate explicit
  GPS position action is covered with a mocked serial receiver.
- Light/dark screenshots reviewed with the new toolbar location button.

The subsequent UI cleanup moves My Location to a crosshair above the map's
zoom controls and removes the redundant trailing toolbar tools. GPS position
remains in the Map menu. Incomplete selections render only while drawing,
avoiding a stray line when the inspector reports no usable area. Universal2
build and all 27 unit tests passed in the background. The final placement was
not checked by activating the app, in accordance with the user's preference.

## Build preview and download follow-up

- Reproduced the 505.331 km² selection failure: Overpass reported that its
  client-requested 128 MiB memory budget was exhausted. Requests now filter the
  selected categories, request 512 MiB and allow 120 seconds of query execution.
  Raw server remarks are retained in errors; failed responses never enter cache.
- Live download, exact clipping and real mkgmap compilation succeeded for the
  same selection at Fine detail without buildings: 3,875,840-byte IMG. The final
  snapshot, preview and reusable source cache were saved to app storage.
- A preview is generated from the clipped compiler input and actual style
  predicates/resolutions. It preserves multipolygon holes and split dateline
  boundaries. Coordinate quantization and labels are illustrative; this is not
  decoding the compiled IMG or emulating the GPS renderer.
- Preview automatically enables after build, loads outside the main thread and
  is hidden when options/selection no longer match. A visible switch restores
  the Apple background. History retains preview.json with each new build.
- 28 Python and 8 Swift tests passed. Universal2 build and strict signature
  validation passed. A headless render check decoded all 142,149 preview
  features and rendered overview/detail bitmaps with no windows or desktop
  interaction. These generated bitmaps were inspected. No GPS write or live
  UI takeover was performed; the user can reopen the updated app when ready.
- Detail-level guidance is back to one sentence for the selected level.

## Large-area regression and direct geometry editing

The earlier successful 505 km² build excluded buildings and did not verify the
user's building-enabled case. A later 852 km² selection also exceeded the
single-response download cap without buildings. Raising the Overpass budget
alone was insufficient; both cases are now explicit live regressions.

- Online requests split bounding boxes into approximately 100 km² parts.
  Successful parts survive later failures. Streaming response validation drops
  metadata/unrendered tags; SQLite-backed merging deduplicates IDs by version
  without cutting features at download seams. Existing per-response limits stay.
- Live **851.7556 km², Standard, buildings off**: 9 parts downloaded, merged,
  exactly clipped, compiled and previewed; IMG **3,367,936 bytes**. The verified
  snapshot and reusable merged source were added to app history/cache.
- Live **505.3313 km², Fine, buildings on**: 6 parts downloaded, merged,
  clipped and compiled; IMG **10,018,816 bytes**. The build correctly stops at
  the **8,388,608-byte** device-capacity check. No complete/sendable snapshot is
  advertised. The message now gives both sizes in MB and actionable options.
- Direct edge/corner dragging works without drawing mode for rectangles and
  polygons. Circle center/radius handles are separate. Map navigation is disabled
  for the active selection drag, restored afterwards and otherwise passes through.
- **32 Python + 13 Swift tests passed**. Coverage includes geometry constraints,
  date-line editing, tile coverage, seam references/ID deduplication, interrupted
  tile reuse and streaming metadata stripping.
- The installed app's headless AppKit test routed **12 synthetic mouse drags**
  through hit testing and actual handlers in an unordered, invisible window:
  all 4 rectangle edges/corners, circle center/radius, polygon vertex/edge. It
  checks valid changed geometry, stable map center, normal pan hit routing and
  disabled editing when busy. No app activation or desktop input is sent.
- The real 852 km² preview's **310,754 features** were decoded and rendered at
  overview/detail scales in memory. Universal2 build and strict signing passed.
- Real foreground trackpad/mouse gesture recognition was not exercised; the
  user requested background-only testing. The headless test covers synthetic
  hit routing/handlers rather than claiming an on-screen interaction test.

## HTTP 429 regression

The user encountered a real Overpass 429 after the large-area work. Sequential
parts alone did not respect host cooldown, and isolated live test stores did
not share a throttle. Live validation requests also contributed to server load.

- Added one file-locked host queue shared by app/CLI processes and data stores.
  Successful requests reserve at least 15 seconds or their processing duration
  before the next request. Rate/resource refusals (429/503/504) honor numeric
  or HTTP-date Retry-After; absent headers use exponential cooldown. At most
  three attempts are made and waits over five minutes pause with a clear error.
- Cooldown is persisted before waiting/retrying and retained on cancellation.
  Countdown messages use the existing asynchronous build status/Stop action.
  A rate-limited request never triggers the OSM API fallback.
- Completed parts are reused after a mid-job refusal and across retries; an
  interrupted explicit refresh now retains its completed parts as well.
- **42 Python + 13 Swift tests passed**. Mocked cases cover 429 then success,
  Retry-After seconds/date, missing/invalid headers, exhausted retries, process
  restart, shared-host locking, cancellation, long delay, mid-tile resume,
  cached builds, explicit-refresh resume and avoiding provider fallback.
- No further live map queries were sent for this fix. External server recovery
  has not been verified; the tests establish client waiting/resumption behavior.
  Universal2 build and installed code-signature verification passed, without
  opening or restarting the user's app.

The implementation follows the provider's [quota/cooldown guidance](https://dev.overpass-api.de/overpass-doc/en/preface/commons.html).

## Local-first regional extracts

Overpass is now an optional online mode. New automatic maps use local regional
PBF data. Legacy automatic drafts migrate to the local mode; explicit saved
source-mode choices are preserved. History recipes without a source-mode field
remain identifiable as Overpass builds, avoiding false exact-size/preview reuse.

- Geofabrik's worldwide region catalog selects the smallest covering extract
  or a complete set of smaller subregions (at most eight). It does not silently
  omit uncovered areas. Manual .osm.pbf, .osm and .xml inputs remain available.
- Downloads are streamed, checked by real Osmium fileinfo and hashed, with
  disk-space/3 GB per-file checks. Validated PBFs remain cached. Interrupted
  transfers resume using Range/If-Range when supported; complete old datasets
  are retained while a refresh is being downloaded/validated.
- Osmium smart extraction keeps complete ways and multipolygon members; local
  tag filtering precedes the existing exact clip and mkgmap compiler. Geometry
  cuts are cached independently of category/detail choices. Shared cache work
  is locked across processes. Source regions, dates and hashes stay in history.
- The actual **1,093.1899 km² water selection** downloaded Flevoland,
  Noord-Holland, Utrecht and Zuid-Holland once (**542,498,500 PBF bytes** total).
  Local extraction, merge, exact clip, compilation and preview succeeded:
  **1,999,872-byte IMG**. The verified snapshot is in the app history.
- A **different 12.0841 km² selection at Fine detail** was then built from that
  cache with urllib HTTP access deliberately blocked. Full build + preview
  succeeded in **2.0 seconds**, 66,048-byte IMG, **zero HTTP calls**. This timing
  is for the small changed selection, not the larger original region.
- The actual water preview's **158,067 styled features** were decoded and
  rendered in the headless check without showing windows.
- **48 Python + 14 Swift tests passed**, including a real Osmium/PBF fixture,
  regional coverage/refinement, missing coverage, trusted catalog URLs, cached
  downloads, interrupted Range resume, category changes and source-mode codec
  compatibility. The optional online mode now distinguishes normal client
  spacing from actual HTTP server cooldown in its status text.
- Universal2 Swift build and installed signature passed. Osmium Tool 1.19.1_1
  was installed through Homebrew on this Mac and remains an external dependency,
  alongside Python/Java; it is not yet a bundled portable runtime.

## Combined profile

- Added Combined beside Land/Water, with a native menu so the full Dutch label
  fits the inspector. Its defaults are the union of the land/water presets:
  roads, paths, nature/parks, place names, waterways, harbors, moorings,
  bridges/locks and seamarks. Buildings/food/shops/transport remain opt-in.
- Combined exposes all information switches, persists/restores the profile in
  history, and is accepted by the worker. Size estimates use the measured land
  reference scaled to the added categories rather than treating the new preset
  as though it had been the calibration build.
- 48 Python and 16 Swift tests passed. A real combined 12.0841 km² Standard map
  compiled from cached local PBFs with HTTP blocked: 75,776-byte IMG plus preview,
  zero network calls. The isolated test was not inserted into user history.
- Universal2 build and installed signature passed; app not activated/restarted.

## Independent Land/Water switches

- Removed the map-type picker and profile row in history. All information
  switches are always accessible, in independent Land and Water sections.
  Water/waterways now belongs to the Water section alongside nautical POIs.
- New maps enable only places, roads, paths and nature/parks. Water layers,
  buildings and other POIs start off. Existing drafts/history retain their
  explicit categories; a new map resets to the new base-land selection.
- Legacy profile fields remain readable for old snapshots but no longer affect
  content matching, worker validation or size estimates. Calibration references
  remain tied to their measured category sets, rather than the new defaults.
- 48 Python and 18 Swift tests passed, including full/disjoint toggle grouping,
  basic-land defaults and identical sizing/content for identical categories
  despite different legacy profile names. Universal2 build and installed
  signature passed. No app activation, screenshots or GPS writes were needed.

## eMap upload-initialization regression

- The user's second 4,153,344-byte upload failed with zero confirmed data bytes
  while the device displayed Transferring. After restart the device identified
  correctly at 9600; 115200 baud negotiation also succeeded. A read-only map
  directory request returned the device's missing-file response, indicating that
  write preparation may already have removed the detail-map directory.
- The serial library's normal timeout was one second. Restore now distinguishes
  synchronize, enable-write, select-region, wait-ready, data and finish phases.
  Preparation uses 5 seconds and readiness 10; data retains the original short
  timeout, finishing uses 5. GarminDev's comparable readiness wait uses 5 seconds.
  The earlier failure log lacked phase timing, so the precise original packet
  that timed out cannot be established retrospectively.
- Failure records include phase, confirmed/total bytes and link metrics; phase
  timestamps are included for future attempts. Previous attempt records are
  archived. A missing finish confirmation with all bytes ACKed is labeled
  finish-unconfirmed and requests restart/verification before another upload.
  Generic "GPS off" wording no longer replaces these phase-specific failures.
- Cached device recognition is cleared after restore. Cleanup failures do not
  mask the original transfer error. Firmware/basemap paths are unchanged.
- The same real selected map was retransmitted: all **4,153,344 bytes** and the
  closing packet were ACKed; **493.363 seconds** at 115200. One initial NAK/retry
  was recorded, no further data retries or receive errors. State is
  written_restart_required. After restart all five subfiles were read back and
  compared byte-for-byte successfully; final state verified. Full verification
  took 929.975 seconds, so read performance remains a limitation.
- An initial slow read was interrupted to test ACKs without UART drain, following
  the reference serial writer. The subsequent complete read used that variant;
  it showed no clear speed gain, and the change was reverted rather than shipped.
  The full stored-file comparison passed despite 456 recovered receive errors
  and 415 repeated data frames. This validates the on-device map contents; it
  does not establish improved read throughput. Additional read-progress metrics
  are retained for diagnosis. The validated upload itself used the normal ACK
  behavior retained in the app.
- **52 Python + 18 Swift tests passed**. A delayed synthetic GPS exercises the
  real framing/ACK link with a 6-second ready response and 3-second finish ACK;
  both succeed without receive errors/retransmission. Tests also cover failure
  phase/zero bytes, finish-unconfirmed/all bytes and retained attempt history.

## Release limits

Detail explanation/default follow-up: buildings are opt-in for new maps and
profile defaults. Existing saved recipes retain their choices. The inspector
compares Compact, Standard and Fine, including the independent category choice
and Fine-only buildings. Size calibration retains its original building-enabled
reference to avoid inflating estimates after changing defaults. Universal2 build
and all 27 unit tests passed in the background; no UI activation or restart.

- Intel binary is cross-compiled; execution on a physical Intel Mac is pending.
- GitHub Actions configuration targets both `macos-26` and `macos-26-intel`;
  it has not run remotely because the repository is still local.
- Source/developer app uses local Python, Java and Osmium; no relocatable, bundled
  dual-architecture runtime distribution or notarized release yet.
- Only eMap 2.90 tested; no claim that other serial models can upload maps.
- Full 8 MB map, cable/power-loss recovery and automatic resume remain untested.
- No official hydrographic data/depth guarantee, full-world
  extract download, routing or internal-basemap/firmware writes.

The current CLT's native SwiftPM engine emits its own deprecation warning;
the Swift sources build without source warnings. Swift Testing needs the
plugin-discovery workaround in scripts/test.sh on this toolchain.


## Standalone Universal 2 release validation

The standalone 0.1.0 candidate bundles CPython, Java, native Osmium and Python
packages for arm64 and x86_64. Both architecture-specific candidates and the
merged app pass native-file architecture/load-path checks, import/version checks,
actual offline synthetic OSM → PBF → worker → mkgmap → IMG builds and packaged
five-language resource checks. Intel execution was exercised under Rosetta;
physical Intel hardware testing remains outstanding. The DMG was mounted
read-only without Finder and its app passed the same offline arm64 check.
Developer-private build paths and Homebrew installation receipts are excluded.
The app is ad-hoc signed, with unsigned distribution explicitly chosen by the
maintainer; it is not Developer ID signed or notarized. The release includes
checksums and complete corresponding sources for copyleft components, with
runtime notices retained. No real GPS transfer or personal map was used in
release packaging. Existing eMap hardware verification above remains separate.
