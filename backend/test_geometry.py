"""Synthetic, non-personal fixtures: clipping must preserve holes and cut lines.
SPDX-License-Identifier: GPL-2.0-or-later
"""
from pathlib import Path
import json
import tempfile
import unittest
import xml.etree.ElementTree as ET
from shapely.geometry import Polygon, Point
from geometry import selection, world_parts, clip_osm, area_km2
from styles import make_style

class GeometryTests(unittest.TestCase):
    def test_self_intersection_rejected(self):
        with self.assertRaisesRegex(ValueError,'kruist'):
            selection({'geometry':[[0,0],[1,1],[0,1],[1,0]]})

    def test_dateline_is_two_small_parts(self):
        region=selection({'geometry':[[179.99,10],[-179.99,10],[-179.99,10.02],[179.99,10.02]]})
        parts=list(world_parts(region))
        self.assertEqual(len(parts),2)
        self.assertTrue(all(p.bounds[2]-p.bounds[0]<.02 for p in parts))
        self.assertTrue(4<area_km2(region)<6)

    def run_clip(self, xml, region):
        with tempfile.TemporaryDirectory() as temp:
            src=Path(temp)/'in.osm';dst=Path(temp)/'out.osm'
            src.write_text(xml);clip_osm(src,dst,region)
            return ET.parse(dst).getroot()

    def test_line_is_cut_at_polygon_not_kept_whole(self):
        xml='''<osm version="0.6"><node id="1" lon="-1" lat="0.5"/><node id="2" lon="2" lat="0.5"/>
        <way id="3"><nd ref="1"/><nd ref="2"/><tag k="highway" v="primary"/></way></osm>'''
        root=self.run_clip(xml,Polygon([(0,0),(1,0),(0,1)]))
        points=[(float(n.get('lon')),float(n.get('lat'))) for n in root.findall('node')]
        self.assertEqual(points,[(0,.5),(.5,.5)])

    def test_multipolygon_hole_survives(self):
        coords=[(0,0),(3,0),(3,3),(0,3),(1,1),(2,1),(2,2),(1,2)]
        nodes=''.join(f'<node id="{i+1}" lon="{x}" lat="{y}"/>' for i,(x,y) in enumerate(coords))
        xml='<osm version="0.6">'+nodes+'''<way id="20"><nd ref="1"/><nd ref="2"/><nd ref="3"/><nd ref="4"/><nd ref="1"/></way>
        <way id="21"><nd ref="5"/><nd ref="6"/><nd ref="7"/><nd ref="8"/><nd ref="5"/></way>
        <relation id="22"><member type="way" ref="20" role="outer"/><member type="way" ref="21" role="inner"/>
        <tag k="type" v="multipolygon"/><tag k="natural" v="water"/></relation></osm>'''
        root=self.run_clip(xml,Polygon([(-.1,-.1),(3.1,-.1),(3.1,3.1),(-.1,3.1)]))
        roles=[m.get('role') for m in root.findall('relation/member')]
        self.assertEqual(roles,['outer','inner'])

    def test_circle_exactly_clips_nodes(self):
        xml='''<osm version="0.6"><node id="1" lon="0" lat="0"><tag k="place" v="town"/></node>
        <node id="2" lon="0.9" lat="0.9"><tag k="place" v="town"/></node></osm>'''
        root=self.run_clip(xml,Point(0,0).buffer(1,quad_segs=24))
        self.assertEqual(len(root.findall('node')),1)

    def test_missing_node_is_not_invented(self):
        xml='''<osm version="0.6"><node id="1" lon="0" lat="0"/><way id="2"><nd ref="1"/><nd ref="99"/><tag k="highway" v="primary"/></way></osm>'''
        with self.assertRaisesRegex(ValueError,'onvolledige'):
            self.run_clip(xml,Polygon([(-1,-1),(1,-1),(1,1),(-1,1)]))

    def test_categories_remove_style_rules(self):
        with tempfile.TemporaryDirectory() as temp:
            path=Path(temp)
            make_style(path,{'detail':'full','categories':['water','seamarks']})
            self.assertNotIn('highway=',(path/'lines').read_text())
            self.assertNotIn('building=',(path/'polygons').read_text())
            self.assertIn('seamark:type~',(path/'points').read_text())
            with self.assertRaises(ValueError): make_style(path,{'categories':['unknown']})

if __name__=='__main__': unittest.main()
