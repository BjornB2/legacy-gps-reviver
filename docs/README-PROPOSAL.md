# Legacy GPS Reviver

**New maps for legacy Garmin GPS devices.**

Choose an area, build a map from current OpenStreetMap data, and send it to your
old GPS from your Mac. Keep previous maps and their settings ready to restore.
Legacy GPS Reviver is a native macOS app in early development, currently
available as a source/developer build.

<!-- Add a genuine screenshot here only after the isolated Lisbon, Portugal,
     demo has been captured and reviewed. Keep map attribution visible. Exclude
     current location, personal history, local paths and device identifiers.
     Do not reuse personal screenshots or add a placeholder image. -->

## What you can do

- Select a rectangle, circle or straight-edged polygon, then drag its boundary
  to adjust the area.
- Choose Compact, Standard or Fine detail. Select independent layers under
  Land and Water; new maps include only place names and roads.
- Download regional OpenStreetMap extracts once and reuse them locally, or
  choose your own extract. Sources cover regions worldwide.
- See a size estimate before building, then the exact compiled size and a
  switchable preview inside your selected area.
- Keep built maps, source information and recipes in local history. Back up
  existing supplementary maps and restore an earlier version.
- Use the app in Dutch, English, French, German or Spanish.

The preview shows the map content used for compilation; it does not emulate
Garmin's screen. Output is a non-routable Garmin IMG map. Optional water layers
are supplementary information, not an official nautical chart.

## Compatibility

| Component | Current status |
| --- | --- |
| macOS | macOS 26 or later |
| Mac architecture | Universal 2 Swift executable for Apple Silicon and Intel; physical Intel testing is pending |
| Garmin eMap | Product 111, firmware 2.90: identification, upload, used-map backup, restore and read-back verification tested with an 8 MB card |
| Other serial Garmin devices | Protocol discovery may identify them; map writing requires an implemented and tested model profile |
| Connection | Serial cable and a compatible USB-to-serial adapter; GPS interface set to GARMIN |

Only the supplementary map set is replaced. Firmware and the internal basemap
are not written. Backups contain the files in the active supplementary map set,
not unused card space, settings, waypoints or routes. A complete 8 MB transfer,
cable/power-loss recovery and automatic upload resume have not been validated.
Transfers of several megabytes take minutes; verification requires a restart
and a complete read-back. See [validation and known limits](VALIDATION.md).

## Build from source

Requirements: macOS 26+, Swift 6.2+ command line tools, Python 3.14, Java 17 and
Osmium Tool.

```sh
brew install python@3.14 openjdk@17 osmium-tool
xcode-select --install # if command line tools are not installed
./scripts/setup.sh
./scripts/build.sh --install --open
```

Run these commands from the repository root. Setup creates a local Python
environment and downloads the pinned map compiler with a SHA-256 check. The
build script produces a Universal 2 executable; `--install` copies the app to
your user Applications folder. Add `--release` for an optimized build.

This developer app uses the source checkout's Python environment and local
Java/Osmium installations. Keep the checkout in place. A self-contained,
signed and notarized download is not available yet.

## Make your first map

1. Search for a place and draw an area.
2. Choose detail and the information you want to include.
3. Build the map, then inspect its preview and exact size.
4. Connect your GPS, set its interface to GARMIN and read its device information.
5. Back up the current map before replacing it if you have no saved copy.
6. Send the map, restart the GPS, then verify the saved version from map history.

Regional extracts are cached on your Mac by default; the first download can be
large. Reusing the same source for another selection or layer choice avoids a
new download. Optional Overpass requests can be throttled by public servers.
Size estimates are indicative; only the compiled size is exact.

## More detail

- [Current full documentation](../README.md): source setup, operation, regional
  extracts, optional Overpass, local storage and privacy.
- [Product scope](../PRODUCT.md) and [design](../DESIGN.md): application structure
  and interaction decisions.
- [Size estimation](SIZE-ESTIMATE.md): how pre-build estimates work.
- [Validation](VALIDATION.md): completed checks and remaining limits.
- [Roadmap](ROADMAP.md): packaging, device support and future work.

Map history, source caches and logs stay on your Mac. Apple services provide
place search and the background map; regional downloads use Geofabrik. Optional
Overpass mode sends selected bounding boxes to its configured service. There
is no account, analytics or cloud sync. Location permission is requested only
when you invoke the current-location action.

## Contributing and licenses

Contributions are welcome, especially tested device profiles. Include firmware,
adapter/OS details, a redistributable test map and a verified backup → replace →
restore result. Do not post personal locations, tracks, device identifiers or
map backups in public issues.

Project source is [GPL-2.0-or-later](../LICENSE). See
[third-party notices](../THIRD-PARTY-NOTICES.md) for dependencies. Map data:
© OpenStreetMap contributors, licensed under ODbL 1.0; generated maps carry
attribution and license information.

Legacy GPS Reviver is an independent project, not affiliated with, endorsed by
or sponsored by Garmin.
