# Public presentation proposal

The public README and GitHub Pages site will be in English. The app itself offers
Dutch, English, French, German and Spanish. Project name: **Legacy GPS Reviver**.
Subtitle: **New maps for legacy Garmin GPS devices.**

## GitHub Pages

A calm, light page with a large real app screenshot and generous space. The
app stays the focus; no mock performance counters or invented device imagery.

**Headline:** A new chapter for your old GPS.

**Introduction:** Choose an area, build a map from current OpenStreetMap data,
and send it to your legacy GPS from your Mac. Keep previous maps ready to restore.

**Actions:** View on GitHub · Build from source.

**Main image:** The actual app composing a map of Lisbon, Portugal, using an
isolated demo profile. No current-location marker, private map history, local
paths, account names or device identifiers.

**Three short sections:**

- Your area, your detail. Rectangles, circles and straight-edged polygons; drag
  the boundary and choose which roads, places and optional layers to include.
- Build, inspect, send. See a map-content preview and exact compiled size before
  replacing the supplementary map set.
- Keep a way back. Save built maps and recipes; back up existing map files and
  restore a previous version. Distinguish transfer completion from verification.

**Compatibility:** macOS 26+. Universal 2 Swift executable. Garmin eMap with
firmware 2.90 physically tested; other serial models require tested profiles.
Developer build currently needs Python, Java and Osmium. No standalone download
button until relocatable runtimes, signing and notarization are ready.

**Footer:** GPL-2.0-or-later · OpenStreetMap attribution · independent project,
not affiliated with Garmin. Water layers are supplementary map information,
not an official nautical chart.

## README

Retain detailed build and protocol documentation, but lead with:

1. Name, subtitle and the same public demo screenshot.
2. One paragraph describing the purpose and the early source-release status.
3. Short features: area selection, independent Land/Water layers, local extracts,
   preview, history and serial backup/restore, five languages.
4. Exact compatibility table and installation from source.
5. A brief first-map guide, followed by links to longer architecture, validation
   and source-data documentation.
6. Contribution guidance, licenses, map attribution and trademark disclaimer.

Avoid claiming support for every Garmin, instant serial transfers, an exact
Garmin screen emulator or a self-contained downloadable app.

## Screenshot gate

Capture only an isolated demo session in the background. Inspect every image
before committing it. Keep Apple/OSM attribution visible where applicable.
Use genuine app output; no generated or reconstructed screenshots. If a hidden
MapKit view cannot render correctly, defer that image instead of capturing the
user's desktop or substituting personal screenshots.
