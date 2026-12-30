import tempfile
from pathlib import Path
import unittest
from styles import make_style
from preview import make_preview, predicate

XML='''<osm version="0.6">
<node id="1" lon="4.00001" lat="52.00001"/><node id="2" lon="4.001" lat="52.00001"/>
<node id="3" lon="4.001" lat="52.001"/><node id="4" lon="4.00001" lat="52.001"/>
<way id="5"><nd ref="1"/><nd ref="2"/><tag k="highway" v="residential"/><tag k="name" v="Teststraat"/></way>
<way id="6"><nd ref="1"/><nd ref="2"/><nd ref="3"/><nd ref="4"/><nd ref="1"/><tag k="building" v="yes"/></way>
</osm>'''

class PreviewTests(unittest.TestCase):
    def preview(self,detail,categories,xml=XML,geometry=None):
        with tempfile.TemporaryDirectory() as temp:
            path=Path(temp);source=path/'clipped.osm';source.write_text(xml)
            config={'detail':detail,'categories':categories,'geometry':geometry or [[4,52],[4.01,52],[4.01,52.01],[4,52.01]]}
            make_style(path/'style',config)
            return make_preview(source,path/'style',config)

    def test_preview_uses_actual_style_and_keeps_street_names(self):
        preview=self.preview('full',['roads'])
        self.assertEqual(len(preview['features']),1)
        self.assertEqual(preview['features'][0]['name'],'Teststraat')
        self.assertEqual(preview['features'][0]['kind'],'lines')

    def test_buildings_require_opt_in_and_fine_detail(self):
        self.assertEqual(len(self.preview('full',['roads','buildings'])['features']),2)
        self.assertEqual(len(self.preview('balanced',['roads','buildings'])['features']),1)

    def test_detail_changes_quantized_geometry(self):
        compact=self.preview('overview',['roads'])['features'][0]
        fine=self.preview('full',['roads'])['features'][0]
        self.assertNotEqual(compact['coordinates'],fine['coordinates'])
        self.assertLess(compact['resolution'],fine['resolution'])

    def test_style_predicate_precedence_and_regex(self):
        test=predicate("(bridge=* & bridge!=no) | seamark:type=bridge")
        self.assertTrue(test({'bridge':'yes'}));self.assertFalse(test({'bridge':'no'}))
        self.assertTrue(test({'seamark:type':'bridge'}))
        self.assertTrue(predicate("seamark:type~'(buoy_.*|light.*)'")({'seamark:type':'buoy_lateral'}))

    def test_antimeridian_boundary_is_split_without_covering_the_world(self):
        preview=self.preview('full',['water'],geometry=[[179.99,10],[-179.99,10],[-179.99,10.02],[179.99,10.02]])
        parts=preview['boundaries']
        self.assertEqual(len(parts),2)
        self.assertTrue(all(max(p[0] for p in ring)-min(p[0] for p in ring)<.02 for ring in parts))

    def test_multipolygon_holes_survive_preview(self):
        xml=XML.replace('</osm>', '<relation id="7"><member type="way" ref="6" role="outer"/><member type="way" ref="6" role="inner"/><tag k="type" v="multipolygon"/><tag k="natural" v="water"/></relation></osm>')
        preview=self.preview('full',['water'],xml)
        self.assertEqual(len(preview['features']),1)
        self.assertEqual(len(preview['features'][0]['holes']),1)
