"""Bounded Overpass selection: request only categories used by the map style.
SPDX-License-Identifier: GPL-2.0-or-later
"""
from geometry import world_parts
from styles import CATEGORIES

FILTERS = {
    'roads':['[highway]'], 'paths':['[highway]'],
    'water':['[natural=coastline]','[natural=water]','[waterway]','[landuse=reservoir]','[route=ferry]'],
    'landuse':['[natural~"^(wood|grassland)$"]','[landuse~"^(forest|grass|meadow)$"]','[leisure=park]'],
    'places':['[place]'], 'buildings':['[building]'],
    'food':['[amenity~"^(restaurant|cafe|pub|fast_food)$"]'], 'shops':['[shop]'],
    'transport':['[railway~"^(station|halt)$"]','[amenity=parking]'],
    'marinas':['[leisure=marina]','["seamark:type"=harbour]'],
    'mooring':['[mooring]','["seamark:type"=mooring]'],
    'bridges':['[bridge]','[waterway=lock_gate]','[lock=yes]','["seamark:type"=bridge]'],
    'seamarks':['["seamark:type"~"^(buoy_|beacon_|light|landmark|fog_signal|radar_transponder|daymark)"]']
}

def overpass_query(config, region):
    enabled=set(config.get('categories',[]))
    if not enabled or enabled-CATEGORIES:
        raise ValueError('Kies geldige informatiecategorieën.')
    if config.get('detail') != 'full': enabled.discard('buildings')
    filters=sorted({f for category in enabled for f in FILTERS[category]})
    clauses=[]
    for part in world_parts(region):
        w,s,e,n=part.bounds
        bbox=f'({s:.7f},{w:.7f},{n:.7f},{e:.7f})'
        for query_filter in filters:
            clauses.extend((f'node{query_filter}{bbox};',f'way{query_filter}{bbox};',
                            f'relation[type=multipolygon]{query_filter}{bbox};'))
    # Descendant geometry is required for complete ways and multipolygons;
    # unrelated buildings, addresses and administrative parents are omitted.
    return '[out:xml][timeout:120][maxsize:536870912];('+''.join(clauses)+');(._;>>;);out body;'


def source_tiles(region, max_km2=100):
    """Deterministic bounded bboxes; exact clipping still happens after merging."""
    import math
    from shapely.geometry import box
    from geometry import area_km2
    result=[]
    for part in world_parts(region):
        if area_km2(box(*part.bounds))<=max_km2:
            result.append(part);continue
        w,s,e,n=part.bounds
        side=math.sqrt(max_km2)
        columns=max(1,math.ceil((e-w)*111.32*math.cos(math.radians((s+n)/2))/side))
        rows=max(1,math.ceil((n-s)*111.32/side))
        if rows*columns>100:raise ValueError('Dit langgerekte gebied vraagt te veel downloads. Kies een compacter gebied.')
        for row in range(rows):
            for col in range(columns):
                tile=part.intersection(box(w+(e-w)*col/columns,s+(n-s)*row/rows,
                                           w+(e-w)*(col+1)/columns,s+(n-s)*(row+1)/rows))
                if not tile.is_empty and tile.area>1e-12:
                    if tile.geom_type=='Polygon':result.append(tile)
                    else:result.extend(p for p in tile.geoms if p.geom_type=='Polygon')
    return result


def merge_osm(paths,destination):
    """Disk-backed ID deduplication: shared geometry is never cut at tile seams."""
    import sqlite3
    from contextlib import closing
    from tempfile import NamedTemporaryFile
    import xml.etree.ElementTree as ET
    from pathlib import Path
    destination=Path(destination)
    with NamedTemporaryFile(dir=destination.parent,suffix='.sqlite.partial',delete=False) as file:
        database=Path(file.name)
    partial=database.with_suffix('.merge.partial')
    try:
        with closing(sqlite3.connect(database)) as db:
            db.execute('PRAGMA cache_size=-8192')
            db.execute('CREATE TABLE objects(kind INTEGER,id INTEGER,version INTEGER,xml BLOB,PRIMARY KEY(kind,id))')
            for path in paths:
                for event,element in ET.iterparse(path,events=('start','end')):
                    if event=='start' and element.tag=='osm':root=element
                    if event!='end' or element.tag not in ('node','way','relation'):continue
                    kind={'node':0,'way':1,'relation':2}[element.tag]
                    ident=int(element.get('id'));version=int(element.get('version','0'))
                    db.execute('INSERT INTO objects VALUES(?,?,?,?) ON CONFLICT(kind,id) DO UPDATE SET version=excluded.version,xml=excluded.xml WHERE excluded.version>objects.version',
                               (kind,ident,version,ET.tostring(element,encoding='utf-8')))
                    element.clear();root.clear()
                db.commit()
            with partial.open('wb') as out:
                out.write(b'<?xml version="1.0" encoding="utf-8"?><osm version="0.6" generator="LegacyGPSReviver">\n')
                for (xml,) in db.execute('SELECT xml FROM objects ORDER BY kind,id'):
                    out.write(xml);out.write(b'\n')
                out.write(b'</osm>')
            partial.replace(destination)
    finally:
        database.unlink(missing_ok=True);partial.unlink(missing_ok=True)
