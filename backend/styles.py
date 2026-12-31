"""Small standard-type, non-routable styles for legacy monochrome Garmin GPS.
SPDX-License-Identifier: GPL-2.0-or-later
"""
from pathlib import Path

CATEGORIES = {'roads','paths','buildings','landuse','water','places','food','shops',
              'transport','marinas','mooring','bridges','seamarks'}
STYLE_VERSION = 6

def label_category(kind, code):
    """eMap 2.90 test results; highway labels intentionally remain always on."""
    value=int(code,16)
    if kind=='lines' and value in {0x01,0x02}: return 'always'
    if kind=='lines' and value in {0x06,0x07}: return 'roads'
    if kind=='points' and (value >> 8 in {0x2a,0x2c,0x2e,0x2f} or value in {0x6505,0x6512}): return 'poi'
    if kind=='polygons' and value==0x13: return 'landcover'
    return None

def make_style(path, config):
    path = Path(path); path.mkdir(parents=True, exist_ok=True)
    enabled = set(config.get('categories', []))
    if enabled - CATEGORIES:
        raise ValueError('Onbekende informatiecategorie.')
    detail = config.get('detail', 'balanced')
    if detail not in {'overview','balanced','full'}:
        raise ValueError('Onbekend detailniveau.')
    # Lower resolution numbers become visible farther out. Every rule remains
    # <= the highest resolution in the chosen compiled level set.
    max_res = {'overview': 20, 'balanced': 22, 'full': 24}[detail]
    def r(value): return min(value, max_res)
    # Label assignment is opt-in per standard device category. In particular,
    # water line labels are carried by geographic water-name points instead.
    names = "{ name '${name}' | '${seamark:name}' | '${ref}' }"
    lines, points, polygons = [], [], []
    def rule(dest, cat, expr, code, res=22):
        if cat in enabled:
            kind='lines' if dest is lines else 'points' if dest is points else 'polygons'
            action=names if label_category(kind,code) else ''
            dest.append(f'{expr} {action} [{code} resolution {r(res)}]')
    rule(lines,'roads','highway=motorway | highway=trunk','0x01',16)
    rule(lines,'roads','highway=primary | highway=secondary','0x02',18)
    rule(lines,'roads','highway=tertiary | highway=residential | highway=unclassified | highway=living_street','0x06',21)
    rule(lines,'roads','highway=service','0x07',24)
    rule(lines,'paths','highway=footway | highway=path | highway=cycleway | highway=pedestrian | highway=track | highway=steps','0x07',23)
    rule(lines,'water','natural=coastline','0x15',16)
    rule(lines,'water','waterway=river | waterway=canal','0x1f',17)
    rule(lines,'water','waterway=stream | waterway=drain','0x18',23)
    rule(lines,'water','route=ferry','0x1a',20)
    rule(polygons,'water','natural=water | waterway=riverbank | landuse=reservoir | waterway=dock','0x3c',16)
    rule(polygons,'landuse','natural=wood | landuse=forest','0x50',18)
    rule(polygons,'landuse','leisure=park | landuse=grass | landuse=meadow | natural=grassland','0x17',21)
    if detail == 'full': rule(polygons,'buildings','building=* & building!=no','0x13',24)
    # eMap testing: geographic canal/stream name points follow the POI switch,
    # whereas names attached directly to water/park/forest polygons stay on.
    rule(points,'water','waterway=canal & (name=* | ref=* | seamark:name=*)','0x6505',17)
    rule(points,'water','(waterway=river | waterway=stream | waterway=drain) & (name=* | ref=* | seamark:name=*)','0x6512',20)
    rule(points,'places','place=city','0x2c00',14)
    rule(points,'places','place=town','0x2c00',17)
    rule(points,'places','place=village | place=hamlet | place=suburb','0x2c00',20)
    rule(points,'food','amenity=restaurant | amenity=cafe | amenity=pub | amenity=fast_food','0x2a00',24)
    rule(points,'shops','shop=*','0x2e00',24)
    rule(points,'transport','railway=station | railway=halt','0x2f08',22)
    rule(points,'transport','amenity=parking','0x2f0b',24)
    rule(points,'marinas','leisure=marina | seamark:type=harbour','0x2f09',19)
    # Standard POI types keep named water objects in the tested POI family.
    # Unnamed objects keep a symbol without generated Bridge/Lock/etc. labels.
    rule(points,'mooring','mooring=* & mooring!=no | seamark:type=mooring','0x2f09',23)
    rule(points,'bridges','waterway=lock_gate | lock=yes','0x2f00',21)
    rule(points,'bridges','(bridge=* & bridge!=no) | seamark:type=bridge','0x2f00',22)
    rule(points,'seamarks',"seamark:type~'(buoy_.*|beacon_.*|light.*|landmark|fog_signal|radar_transponder|daymark)'",'0x2f00',20)
    # Keep area geometry and names separate. These point labels use the tested
    # POI type; do not put text back on the always-labelled polygons.
    named='(name=* | ref=* | seamark:name=*)'
    rule(points,'water',f'(natural=water | waterway=riverbank | landuse=reservoir | waterway=dock) & {named}','0x2f00',20)
    rule(points,'landuse',f'(natural=wood | landuse=forest) & {named}','0x2f00',20)
    rule(points,'landuse',f'(leisure=park | landuse=grass | landuse=meadow | natural=grassland) & {named}','0x2f00',21)
    # Way POIs are intentionally generated too; mkgmap resolves area centers.
    for name, rules in [('lines',lines),('points',points),('polygons',polygons)]:
        (path/name).write_text('\n'.join(rules)+'\n')
    (path/'version').write_text('0\n')
    (path/'info').write_text('summary=Legacy GPS Reviver\nversion=1\n')
    (path/'relations').write_text('')
    return max_res
