# LegacyGPSReviver

<!-- impeccable:product-schema 1 -->

## Platform
adaptive

Native macOS application; no web UI.

## Stack
Swift 6 / SwiftUI / AppKit / MapKit. Local Python worker reuses Pygarmin,
mkgmap and Shapely; no map engine built from scratch.

## Users and purpose
Mac users select an area anywhere in the world, choose detail, a land or water
profile and information categories, build a compact map for an 8 MB Garmin
eMap, send it and can restore previous versions.

## Capabilities and constraints
Current selection: rectangle only. Older circular/polygonal recipes remain readable and normalize to an enclosing rectangle for new builds, matching opaque eMap tile coverage.
International OpenStreetMap data, including OpenSeaMap seamark tags.
Worldwide coverage varies; water profile is not an official hydrographic chart.
Device uses old Garmin vector types and Latin-1 labels, not modern BlueChart.
Only supplementary region 10 is written. Physical restart precedes verification.
History includes exact IMG, settings, geometry, provenance and integrity hashes.
Local personal workflow; a distributed product needs a sustainable data service.

## Evidence
The preceding eMap transport prototype completed real A → B → A backup/restore.
No UI or product name existed before this build; LegacyGPSReviver is a working name.

## Principles
Use native macOS design and keyboard conventions. Keep source data and user
history local. Show actual compiled size, not invented capacity estimates.
Separate built, written, restart required and verified states.
