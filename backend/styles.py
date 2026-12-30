"""Small standard-type, non-routable styles for legacy monochrome Garmin GPS.
SPDX-License-Identifier: GPL-2.0-or-later
"""
from pathlib import Path

CATEGORIES = {'roads','paths','buildings','landuse','water','places','food','shops',
              'transport','marinas','mooring','bridges','seamarks'}
STYLE_VERSION = 2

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
    # OSM's name tag must be assigned to the Garmin label explicitly. A type
    # rule alone draws geometry but does not carry the displayed street name.
    names = ["name=* { name '${name}' }", "name!=* & ref=* { name '${ref}' }"]
    lines, points, polygons = list(names), list(names), list(names)
    def rule(dest, cat, expr, code, res=22, action=''):
        if cat in enabled:
            dest.append(f'{expr} {action} [{code} resolution {r(res)}]')
    rule(lines,'roads','highway=motorway | highway=trunk','0x01',16)
    rule(lines,'roads','highway=primary | highway=secondary','0x02',18)
    rule(lines,'roads','highway=tertiary | highway=residential | highway=unclassified | highway=living_street','0x06',21)
    rule(lines,'roads','highway=service','0x07',24)
    rule(lines,'paths','highway=footway | highway=path | highway=cycleway | highway=pedestrian | highway=track | highway=steps','0x16',23)
    rule(lines,'water','natural=coastline','0x15',16)
    rule(lines,'water','waterway=river | waterway=canal','0x1f',17)
    rule(lines,'water','waterway=stream | waterway=drain','0x18',23)
    rule(lines,'water','route=ferry','0x1a',20)
    rule(polygons,'water','natural=water | waterway=riverbank | landuse=reservoir | waterway=dock','0x3c',16)
    rule(polygons,'landuse','natural=wood | landuse=forest','0x50',18)
    rule(polygons,'landuse','leisure=park | landuse=grass | landuse=meadow | natural=grassland','0x17',21)
    if detail == 'full': rule(polygons,'buildings','building=* & building!=no','0x13',24)
    rule(points,'places','place=city','0x0100',14)
    rule(points,'places','place=town','0x0200',17)
    rule(points,'places','place=village | place=hamlet | place=suburb','0x0300',20)
    rule(points,'food','amenity=restaurant | amenity=cafe | amenity=pub | amenity=fast_food','0x2a00',24)
    rule(points,'shops','shop=*','0x2e00',24)
    rule(points,'transport','railway=station | railway=halt','0x2f08',22)
    rule(points,'transport','amenity=parking','0x2f0b',24)
    rule(points,'marinas','leisure=marina | seamark:type=harbour','0x2f09',19)
    rule(points,'mooring','mooring=* & mooring!=no | seamark:type=mooring','0x2f09',23,
         "{ name '${name}' | 'Mooring' }")
    rule(points,'bridges','waterway=lock_gate | lock=yes','0x6404',21,
         "{ name '${name}' | 'Lock' }")
    rule(points,'bridges','(bridge=* & bridge!=no) | seamark:type=bridge','0x6401',22,
         "{ name '${name}' | 'Bridge' }")
    rule(points,'seamarks',"seamark:type~'(buoy_.*|beacon_.*|light.*|landmark|fog_signal|radar_transponder|daymark)'",'0x6407',20,
         "{ name '${name}' | '${seamark:type}' }")
    # Way POIs are intentionally generated too; mkgmap resolves area centers.
    for name, rules in [('lines',lines),('points',points),('polygons',polygons)]:
        (path/name).write_text('\n'.join(rules)+'\n')
    (path/'version').write_text('0\n')
    (path/'info').write_text('summary=Legacy GPS Reviver\nversion=1\n')
    (path/'relations').write_text('')
    return max_res
