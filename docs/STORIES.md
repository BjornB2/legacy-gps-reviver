# Initial workflow

- [x] Select/search worldwide area using rectangle, circle or straight polygon.
- [x] Edit selected coordinates; invalid geometry explains the correction.
- [x] Land/water presets and independent information categories affect real IMG output.
- [x] Three detail settings change compiled geometry; show actual size against capacity.
- [x] Persist immutable map history, exact IMG and selection/settings/provenance.
- [x] Restore valid history IMG through the previously tested eMap transfer layer.
- [x] Restart required is visible and verification compares every file.
- [x] Unknown devices can identify but cannot write maps.
- [x] Universal 2 build and architecture-neutral source setup.
- [x] Inspect light/dark renderings and exercise the real worker path.

See VALIDATION.md for the difference between implemented, locally tested and
still untested (notably Intel execution and a complete new GUI-driven upload).

UX: Map and information editing are inline/inspector; history is a persistent
destination. Only the destructive replacement gets a confirmation sheet.
Errors name the failing step; every action has visible busy/completed state.
Keyboard area entry supplements pointer-based drawing.
