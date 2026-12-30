# Website design proposal

A static English presentation for Legacy GPS Reviver. The visual direction is pinned by the public presentation brief and the implementation request: calm, light, editorial cartography, with the real app as the primary evidence. This is a reviewable website proposal, not a published deployment.

## Direction contract

**THESIS:** Useful hardware deserves another map. The actual Mac app carries the argument; no invented device render, speed claim, numerical trophy or feature-card grid stands in for evidence.

**OWN-WORLD:** Cool pale paper, deep map-green ink and one forest-green action color. A deliberately native system type stack connects the website to its Mac application rather than introducing a downloaded display face. Generous section intervals, compact paragraphs and horizontal rules supply the editorial rhythm.

**STORY:** Recognize the purpose, see the map-building workspace, understand the three-step workflow and map history, then check exact device and distribution limitations before opening the source build guide.

**FIRST VIEWPORT:** Full product name in the navigation header. The large
“A new chapter for your old GPS” headline, introduction and actions sit beside
an isolated blue eMap product illustration. The genuine app screenshot follows
immediately below. On mobile, text, device and app image stack in that order.
The illustration is visibly identified as AI-assisted and is not on-device proof.

**FORM:** `seed: none (pinned)` — “rustige lichte editoriale cartografische stijl met echt appbeeld als hero, sterke productnaam, headline A new chapter for your old GPS; geen cardgrid, geen gradients/hero metrics.” The earlier context launcher failed; it was not rerun. No external fonts used; product imagery has documented AI-assisted provenance.

**FINISH:** “unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance”

## Design system

- Ground `#f4f6f3`, ink `#203b35`, secondary text `#52645f`, accent `#245d4b`, divider `#cbd5cf`, secondary field `#e5ece6`.
- System typography: `-apple-system`, BlinkMacSystemFont, Segoe UI, sans-serif. This is an intentional native-product choice, overriding the generic display-font recommendation in craft-floor.
- Display 51–76 px, section headings 35–48 px, body 16–20 px. Display tracking never exceeds −0.04 em. Comfortable copy measure and a shorter line measure alongside images.
- One solid primary button style. Navigation and secondary actions are text links. Screenshots alone have a restrained offset soft shadow; they have no added frame or browser chrome.
- No decorative map SVG, coordinate texture, cards, gradient, animation reveal or manufactured data. The small folded-map wordmark is an authored geometric navigation symbol.
- Quiet footer preview badge; no eyebrow label above a heading.

## Responsive and interaction contract

Desktop content is capped at 1280 px with 56 px outer margins at 1440 px. At 390 px the page has 20 px margins; all multi-column sections stack, the header keeps just the source-start navigation action, and full app screenshots scale without clipping. Screen readers get semantic sections, figure captions and descriptive image alternatives. A skip link and visible contrasting keyboard focus ring are included. Anchor scrolling respects reduced motion. All text is visible without JavaScript; all actions are ordinary links.

## Real assets and provenance

The parent task supplies `assets/compose.png` and `assets/history.png`: genuine app captures from an isolated public demo, with no private location, identifiers, paths or map history. No raster was generated or modified by this implementation. Captions describe actual app views; inspect them against the final images before shipping. Keep map attribution already present in the images and the page footer. Do not silently substitute generated app graphics if either image is unavailable.

The hero screenshot links to its full-resolution file so it can be inspected on small screens. The history image has the same interaction.

## Product truth

The public repository is https://github.com/BjornB2/legacy-gps-reviver. GitHub and build-guide actions link there. Only eMap firmware 2.90 is physically tested. The page explicitly describes the source/developer distribution, dependencies, limits of Intel validation, approximate nature of map preview, supplementary-map-only writes, and supplementary nature of water data. There is no binary download action.

## Visual verification

Rendered in a dedicated headless Chromium session at 1440 × 1080 and 390 × 844.
All four assets load, all internal anchor targets resolve and neither
viewport has horizontal overflow. Full-page desktop and mobile captures were
inspected; the layout stacks workflow, hardware photo and serial chain on mobile.
Native app captures were separately inspected for visible map content and privacy.
The prototype is ready for visual review; it is not deployed to GitHub Pages.

## Serial connection addition

Before Get started, a compact ordered connection sequence explains Mac USB-C/USB-A → USB-to-RS-232 adapter with DB9 → original Garmin serial cable → powered GPS. It is an actual semantic ordered list, horizontal on desktop and vertical on mobile; decorative CSS arrows carry no information that is absent from the text. Supporting copy distinguishes RS-232 from TTL UART, requires manufacturer compatibility checks for the macOS version and processor architecture, mentions possible drivers and USB-C adaptation, and describes GARMIN interface mode plus choosing the `/dev/cu.*` port and reading device information. It explicitly says building and browsing maps need no connected GPS. No untested adapter brands or universal-driver claims are introduced.

## Heritage photograph

A quieter heritage passage sits between the map-history demonstration and compatibility. It pairs “Made for the GPS you kept” with `assets/emap-box.png`, a professionally retouched version of the maintainer’s own photograph of original eMap packaging. The 4:3 image shows a retail box with the device printed on it, not a fabricated photograph of a device. Its caption states both the object and retouch provenance explicitly. Neutral warm gray inside this photo is confined to the image; the page keeps its cool map-green system. The asset remains subordinate to the hero app screenshot. Root supplies and verifies the raster; this agent did not generate or alter it.
