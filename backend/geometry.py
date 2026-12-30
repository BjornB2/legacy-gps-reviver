"""Selection and exact vector clipping. Coordinates are always longitude, latitude.
SPDX-License-Identifier: GPL-2.0-or-later
"""
import math
import xml.etree.ElementTree as ET
from shapely.geometry import Polygon, LineString, Point, box
from shapely.ops import polygonize, unary_union
from shapely import transform


def unwrap(coords, anchor=None):
    result = []
    for lon, lat in coords:
        if not math.isfinite(lon) or not math.isfinite(lat) or not -90 <= lat <= 90:
            raise ValueError('Ongeldige kaartcoördinaten.')
        near = result[-1][0] if result else (anchor if anchor is not None else lon)
        lon += 360 * round((near - lon) / 360)
        result.append((lon, lat))
    return result


def selection(config):
    points = config.get('geometry', [])
    if len(points) < 3 or len(points) > 1024:
        raise ValueError('Teken een gebied met minimaal drie punten.')
    geom = Polygon(unwrap(points))
    if not geom.is_valid or geom.is_empty or geom.area < 1e-10:
        raise ValueError('Het gebied kruist zichzelf of heeft geen oppervlakte. Pas de selectie aan.')
    west, south, east, north = geom.bounds
    if east - west > 180 or north >= 89 or south <= -89:
        raise ValueError('Kies een kleiner gebied buiten de pool zelf.')
    return geom


def area_km2(geom):
    # Spherical area; clipping uses longitude/latitude locally, not Mercator.
    coords = list(geom.exterior.coords)
    total = sum(math.radians(b[0]-a[0]) *
                (2+math.sin(math.radians(a[1]))+math.sin(math.radians(b[1])))
                for a, b in zip(coords, coords[1:]))
    return abs(total) * 6371.0088**2 / 2


def world_parts(geom):
    """Split at the antimeridian and wrap each part into [-180,180]."""
    west, south, east, north = geom.bounds
    for shift in range(math.floor((west+180)/360), math.floor((east+180)/360)+1):
        part = geom.intersection(box(-180+360*shift, -90, 180+360*shift, 90))
        if not part.is_empty and part.area > 1e-12:
            yield transform(part, lambda x, y: (x-360*shift, y), interleaved=False)


def tags(element):
    return {t.get('k'): t.get('v') for t in element.findall('tag')}


def clip_osm(source, target, region):
    """Flatten renderable vectors and multipolygons into a self-contained OSM.

    Source relations with missing members fail instead of silently turning
    incomplete coast/water geometry into a misleading filled polygon.
    Routing relations are irrelevant to these non-routable legacy maps.
    """
    root = ET.parse(source).getroot()
    if root.tag != 'osm':
        raise ValueError('Dit bestand is geen OSM XML-bestand.')
    nodes = {n.get('id'): n for n in root.findall('node')}
    ways = {w.get('id'): w for w in root.findall('way')}
    anchor = region.centroid.x
    out = ET.Element('osm', version='0.6', generator='LegacyGPSReviver',
                     attribution='OpenStreetMap contributors',
                     license='https://opendatacommons.org/licenses/odbl/1-0/')
    # Bounds are provided by the clipped features; never write a 358° bbox.
    counter = 1
    stats = {'points': 0, 'lines': 0, 'polygons': 0, 'relations': 0}

    def add_node(coord, values=None):
        nonlocal counter
        ident = str(counter); counter += 1
        node = ET.SubElement(out, 'node', id=ident, version='1',
                             lon=f'{coord[0]:.8f}', lat=f'{coord[1]:.8f}')
        for key, value in (values or {}).items():
            ET.SubElement(node, 'tag', k=key, v=value)
        return ident

    def add_way(coords, values):
        nonlocal counter
        refs = [add_node(p) for p in coords]
        if coords[0] == coords[-1]:
            refs[-1] = refs[0]
        ident = str(counter); counter += 1
        way = ET.SubElement(out, 'way', id=ident, version='1')
        for ref in refs:
            ET.SubElement(way, 'nd', ref=ref)
        for key, value in values.items():
            ET.SubElement(way, 'tag', k=key, v=value)
        return ident

    def flatten(geom):
        if hasattr(geom, 'geoms'):
            for g in geom.geoms:
                yield from flatten(g)
        elif not geom.is_empty:
            yield geom

    def write_piece(geom, values):
        nonlocal counter
        if geom.geom_type == 'Point':
            add_node(geom.coords[0], values); stats['points'] += 1
        elif geom.geom_type == 'LineString' and len(geom.coords) >= 2:
            add_way(list(geom.coords), values); stats['lines'] += 1
        elif geom.geom_type == 'Polygon' and geom.area > 1e-12:
            stats['polygons'] += 1
            outer = add_way(list(geom.exterior.coords), values if not geom.interiors else {})
            if geom.interiors:
                inners = [add_way(list(r.coords), {}) for r in geom.interiors]
                ident = str(counter); counter += 1
                rel = ET.SubElement(out, 'relation', id=ident, version='1')
                ET.SubElement(rel, 'member', type='way', ref=outer, role='outer')
                for inner in inners:
                    ET.SubElement(rel, 'member', type='way', ref=inner, role='inner')
                for k, v in {**values, 'type': 'multipolygon'}.items():
                    ET.SubElement(rel, 'tag', k=k, v=v)

    def output(geom, values):
        if not values or geom.is_empty:
            return
        # Seamark symbols on eMap are generic POI icons with descriptive labels.
        if 'seamark:type' in values:
            label = values.get('seamark:name') or values.get('name') or values['seamark:type'].replace('_', ' ')
            values = {**values, 'name': label}
        cut = geom.intersection(region)
        west, _, east, _ = region.bounds
        for shift in range(math.floor((west+180)/360), math.floor((east+180)/360)+1):
            wrapped = cut.intersection(box(-180+360*shift, -90, 180+360*shift, 90))
            wrapped = transform(wrapped, lambda x, y: (x-360*shift, y), interleaved=False)
            for piece in flatten(wrapped):
                write_piece(piece, values)

    def way_coords(way):
        refs = [n.get('ref') for n in way.findall('nd')]
        if any(ref not in nodes for ref in refs):
            raise ValueError('Brondata bevat onvolledige wegen of polygonen. Download een volledig OSM-extract.')
        return unwrap([(float(nodes[r].get('lon')), float(nodes[r].get('lat'))) for r in refs], anchor)

    for node in nodes.values():
        values = tags(node)
        if values:
            output(Point(unwrap([(float(node.get('lon')), float(node.get('lat')))], anchor)[0]), values)
    used = set()
    for rel in root.findall('relation'):
        values = tags(rel)
        if values.get('type') != 'multipolygon':
            continue
        rings = {'outer': [], 'inner': []}
        members = []
        for member in rel.findall('member'):
            if member.get('type') != 'way':
                continue
            ref = member.get('ref')
            if ref not in ways:
                # OSM bbox API may include incomplete parent relations. Never
                # synthesize their areas; standalone complete ways remain usable.
                rings = None; break
            coords = way_coords(ways[ref])
            if len(coords) >= 2:
                rings['inner' if member.get('role') == 'inner' else 'outer'].append(LineString(coords))
                members.append(ref)
        if not rings or not rings['outer']:
            continue
        outer = unary_union(list(polygonize(unary_union(rings['outer']))))
        inner = unary_union(list(polygonize(unary_union(rings['inner']))))
        if outer.is_empty:
            continue
        output(outer.difference(inner), {k:v for k,v in values.items() if k != 'type'})
        used.update(members); stats['relations'] += 1
    area_keys = {'building','landuse','leisure','amenity','shop','tourism'}
    for ident, way in ways.items():
        values = tags(way)
        if not values or (ident in used and set(values) <= {'source','created_by'}):
            continue
        coords = way_coords(way)
        if len(coords) < 2:
            continue
        closed = len(coords) >= 4 and coords[0] == coords[-1]
        is_area = closed and values.get('area') != 'no' and (
            values.get('area') == 'yes' or bool(area_keys & values.keys()) or
            values.get('natural') in {'water','wood','wetland','scrub','beach','grassland','land'} or
            values.get('waterway') in {'riverbank','dock'})
        geom = Polygon(coords) if is_area else LineString(coords)
        if not geom.is_valid:
            from shapely import make_valid
            geom = make_valid(geom)
        output(geom, values)
    ET.ElementTree(out).write(target, encoding='utf-8', xml_declaration=True)
    return stats
