# Website design proposal

A static English presentation for Legacy GPS Reviver. The visual direction is pinned by the public presentation brief and the implementation request: calm, light, editorial cartography, with the real app as the primary evidence. This is a reviewable website proposal, not a published deployment.

## Direction contract

**THESIS:** Useful hardware deserves another map. The actual Mac app carries the argument; the AI-assisted product illustration supplies hardware context, while the actual app screenshot supplies software evidence. No speed claim, numerical trophy or feature-card grid stands in for evidence.

**OWN-WORLD:** Warm off-white paper, deep navy ink and one eMap-blue action color. A deliberately native system type stack connects the website to its Mac application rather than introducing a downloaded display face. Generous section intervals, compact paragraphs and horizontal rules supply the editorial rhythm.

**STORY:** Recognize the purpose, see the map-building workspace, understand the three-step workflow and map history, then check exact device and distribution limitations before viewing release availability.

**FIRST VIEWPORT:** Full product name in the navigation header. The large
“A new chapter for your old GPS” headline and introduction occupy two columns
above one marketing composition. The genuine app screenshot leads; the isolated
blue eMap overlaps its lower-right corner, with reserved space beyond the image
edge. The device is 256 px wide on desktop, 230 px at intermediate sizes and
110 px on mobile. No separate hardware card is added. A caption below the entire
composition says “App screenshot with AI-assisted product illustration”; its
second line identifies Lisbon and the illustrative device screen. The raster
app screenshot remains untouched and links to the original full-resolution file.

**FORM:** `seed: none (pinned)` — “rustige lichte editoriale cartografische stijl met echt appbeeld als hero, sterke productnaam, headline A new chapter for your old GPS; geen cardgrid, geen gradients/hero metrics.” The earlier context launcher failed; it was not rerun. No external fonts used; product imagery has documented AI-assisted provenance.

**FINISH:** “unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance”

## Design system

- Ground `#f7f5ef`, ink `#17243b`, secondary text `#566175`, accent `#254b82`, divider `#d3d8e1`, secondary field `#e8edf5`.
- System typography: `-apple-system`, BlinkMacSystemFont, Segoe UI, sans-serif. This is an intentional native-product choice, overriding the generic display-font recommendation in craft-floor.
- Display 51–76 px, section headings 35–48 px, body 16–20 px. Display tracking never exceeds −0.04 em. Comfortable copy measure and a shorter line measure alongside images.
- One solid primary button style. Navigation and secondary actions are text links. Screenshots have a restrained offset soft shadow; the overlapping device uses a soft directional drop-shadow. Neither has an added frame or browser chrome.
- No decorative map SVG, coordinate texture, cards, gradient, animation reveal or manufactured data. The small folded-map wordmark is an authored geometric navigation symbol.
- Quiet footer preview badge; no eyebrow label above a heading.

## Responsive and interaction contract

Desktop content is capped at 1280 px with 56 px outer margins at 1440 px. At 390 px the page has 20 px margins; all multi-column sections stack, the header keeps just the Get started navigation action, and full app screenshots scale without clipping. Screen readers get semantic sections, figure captions and descriptive image alternatives. A skip link and visible contrasting keyboard focus ring are included. Anchor scrolling respects reduced motion. All text is visible without JavaScript; all actions are ordinary links.

## Real assets and provenance

The parent task supplies `assets/compose.png` and `assets/history.png`: genuine app captures from an isolated public demo, with no private location, identifiers, paths or map history. No raster was generated or modified by this implementation. Captions describe actual app views; inspect them against the final images before shipping. Keep map attribution already present in the images and the page footer. Do not silently substitute generated app graphics if either image is unavailable.

The hero screenshot links to its full-resolution file so it can be inspected on small screens. The history image has the same interaction.

## Product truth

The public repository is https://github.com/BjornB2/legacy-gps-reviver. Primary actions open its Releases page. The first downloadable package is explicitly described as in preparation; no available-download claim or asset-specific link is made. Only eMap firmware 2.90 is physically tested. The page retains limits of Intel validation, the approximate nature of map preview, supplementary-map-only writes, and the supplementary nature of water data. The device illustration is not evidence that the pictured screen came from this app.

## Earlier visual verification

Rendered in a dedicated headless Chromium session at 1440 × 1080 and 390 × 844.
All four assets load, all internal anchor targets resolve and neither
viewport has horizontal overflow. Full-page desktop and mobile captures were
inspected; the layout stacks workflow, hardware photo and serial chain on mobile.
Native app captures were separately inspected for visible map content and privacy.
The prototype is ready for visual review; it is not deployed to GitHub Pages.

## Serial connection addition

Before Get started, a compact ordered connection sequence explains Mac USB-C/USB-A → USB-to-RS-232 adapter with DB9 → original Garmin serial cable → powered GPS. It is an actual semantic ordered list, horizontal on desktop and vertical on mobile; decorative CSS arrows carry no information that is absent from the text. Supporting copy distinguishes RS-232 from TTL UART, requires manufacturer compatibility checks for the macOS version and processor architecture, mentions possible drivers and USB-C adaptation, and describes GARMIN interface mode plus choosing the `/dev/cu.*` port and reading device information. It explicitly says building and browsing maps need no connected GPS. No untested adapter brands or universal-driver claims are introduced.

## Heritage photograph

A quieter heritage passage sits between the map-history demonstration and compatibility. It pairs “Made for the GPS you kept” with `assets/emap-box.png`, a professionally retouched version of the maintainer’s own photograph of original eMap packaging. The 4:3 image shows a retail box with the device printed on it, not a fabricated photograph of a device. Its caption states both the object and retouch provenance explicitly. Neutral warm gray inside this photo is confined to the image; the page keeps its navy and warm-paper system. The asset remains subordinate to the hero app screenshot. Root supplies and verifies the raster; this agent did not generate or alter it.

## Overlapping hero refinement

The hardware was moved from beside the headline to a positioned sibling over
the app screenshot. Desktop padding reserves 136 px beyond the screenshot's
right edge; the 256 px device therefore overlaps only its outermost 120 px.
Intermediate widths reserve 112 px for a 230 px device. Mobile reserves 40 px
and uses a 110 px device, with 20 px below the screenshot; both caption lines
remain outside the positioned composition. This keeps the selected map and most
of the inspector visible while making the relationship between app and hardware
immediate. The hardware is noninteractive and cannot block the screenshot link.

This refinement was checked statically against image dimensions, DOM reading
order, breakpoint rules and existing asset/link targets. No browser or new
capture was used under the delegated task's constraint. Earlier rendered checks
above predate this composition and do not establish its final visual rendering.
The screenshot raster was not changed.

## Download release and composed hero

The eMap illustration now overlaps the right side of the actual app screenshot,
with an outside gutter and separate truthful caption. Desktop places it at 18%
from the top of the composition; mobile uses a smaller lower-corner overlap.
The screenshot file itself remains unchanged. The primary action downloads the
actual v0.1.0 Universal DMG; source instructions remain in the README. The page
states macOS 26+, bundled dependencies and the non-notarized first-launch step.

## eMap color refinement

The page palette follows the blue device body with warm off-white paper,
navy headings and buttons, pale blue section grounds and a copper focus ring.
App screenshots, product rasters and page structure are unchanged. Selection,
hover and shadow colors use the same navy family. Contrast is checked for main
text, secondary text and primary button labels on their actual backgrounds.

## Repository links

The header includes an outlined GitHub icon-and-label link; on narrow screens
it becomes a 44 px icon-only target with a descriptive accessible name. The
footer repeats the mark and visible GitHub label below the project description.
Both lead directly to the project repository. Primer Octicons supplies the
vector mark under MIT, with its notice retained alongside the asset.
