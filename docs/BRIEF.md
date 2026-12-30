# LegacyGPSReviver

Build an operable native Mac app for composing and managing legacy Garmin maps.
Success: choose real geometry, filter data, build an IMG, retain an immutable
snapshot, send it and verify/restore through the tested eMap transport.

## Design plan
Archetype: native sidebar window, map canvas, system inspector.
Information architecture: Kaart maken, Kaartgeschiedenis, eMap.
Commands: new map ⌘N; build ⇧⌘B; history ⇧⌘H; settings ⌘,; search via toolbar;
selection tools in toolbar/inspector; sending is a concrete confirmation sheet.
Empty history explains how to build/import a first map; disconnected device
offers serial port selection and connect. No fabricated device status.
Feeling: confidence from visible coverage, size and explicit transfer states.
The Mac sits at a desk during preparation; system light/dark appearance follows
ambient preference, with no custom glass behind content.

## Direction contract
THESIS: The selected geography is the work surface; native controls support it.
OWN-WORLD: System materials, SF text and Symbols, system blue accent and flat inspector.
STORY: Find an area, draw it, choose contents, build, review size, send or restore.
FIRST VIEWPORT: Sidebar left, map occupies remaining center, 300 pt inspector right;
build action at inspector bottom, search and shape tools in the toolbar.
FORM: native map workspace, seed: none (unavailable); context launcher could not execute.
FINISH: "unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance"

## UX
Geometry uses inline tools plus coordinate editing for keyboard access. Polygon
clicks add vertices; Finish closes the straight-edged loop; Escape leaves drawing.
Options use inspector sections. Build errors are inline with a readable log.
History is a sidebar destination with selectable versions and contextual actions.
Serial work is serialized in one worker process. Sending confirms replacement;
after writing, the app asks for physical restart and offers verification.
