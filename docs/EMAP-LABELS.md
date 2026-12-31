# eMap label controls

Observed on a physical Garmin eMap running firmware 2.90, using a synthetic
19-object card. The card was decoded after compilation and all five subfiles
were read back byte-for-byte after upload. The user compared the same 300 m
map view with the device's text controls enabled and disabled.

These are device observations, not deductions from our own category names.
There is no freely assignable eMap settings category in a Garmin IMG file.

| Test codes | Actual object type | Observed behavior |
| --- | --- | --- |
| R01, R02 | Lines 0x01, 0x02 | Text remained with all controls off. Retained as native major-road behavior, explicitly accepted by the user. |
| R06, R07 | Lines 0x06, 0x07 | Text appeared with Roads on. |
| P2A00, P2E00, P2F00, P2F08, P2F09 | Points 0x2a00, 0x2e00, 0x2f00, 0x2f08, 0x2f09 | Labels appeared with POI on. |
| G6505, G6512 | Points 0x6505, 0x6512 | Labels appeared with POI on, not Land Cover. |
| A13 | Polygon 0x13 | Label appeared with only Land Cover on, then disappeared when Land Cover was switched off again. |
| A17, A3C, A50, A51 | Polygons 0x17, 0x3c, 0x50, 0x51 | Labels remained with all controls off. |
| P2C00, P2F0B, G6513 | Points 0x2c00, 0x2f0b, 0x6513 | Not individually confirmed because of overlap or legibility. Do not mark as individually hardware-verified. |

## Production style from version 6

- Keep major-road line types and their native always-visible labels.
- Keep street/path names on the tested Roads line types 0x06/0x07.
- Keep named buildings on polygon 0x13, controlled by Land Cover.
- Keep water, forest and park polygon geometry, but never assign text to those
  polygon objects. Emit their real names separately as standard 0x2f00 POIs,
  whose text switching was observed on the device. This uses a generic POI
  symbol rather than pretending a different water or land surface exists.
- Geographic canal and stream labels use 0x6505/0x6512 and follow POI.
- Never invent Bridge, Lock, Mooring or seamark-type fallback text.
- Waypoints are personal device records, not generated map POIs.

The preview follows these same text assignments. A style version bump must be
made in both Python and Swift; a contract test prevents mismatches that would
hide the preview or disable sending a newly built map.

## Regression checks

`backend/test_labels.py` compiles real IMG files and uses
`scripts/LabelAudit.java` with mkgmap's `MapReader` to inspect RGN object types
and LBL text associations. It verifies that named water/forest/park geometry
remains present but has empty polygon labels, that the names occur on 0x2f00
point records, and that named buildings remain named 0x13 polygons.

The source generator `scripts/make-label-test.py` can reproduce the diagnostic
card from a supplied device-position JSONL file. It performs no network or
serial operations. Generated positions, maps and photographs must not be added
to the public repository.
