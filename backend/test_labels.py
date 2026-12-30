"""Compile an actual IMG: named features must survive into Garmin LBL data."""
import contextlib
import io
from pathlib import Path
import tempfile
import unittest
import worker

@unittest.skipUnless((Path(__file__).parent.parent/'tools/mkgmap/mkgmap.jar').exists(),
                     'Run scripts/setup.sh for the compiler integration test')
class LabelIntegration(unittest.TestCase):
    def test_street_poi_and_area_names_reach_the_device_file(self):
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp);source=root/'names.osm'
            source.write_text('''<osm version="0.6">
              <node id="1" lon="13.401" lat="52.331"/>
              <node id="2" lon="13.409" lat="52.339"/>
              <node id="3" lon="13.405" lat="52.335"><tag k="amenity" v="cafe"/><tag k="name" v="Reviver Test Cafe"/></node>
              <node id="4" lon="13.402" lat="52.332"/><node id="5" lon="13.404" lat="52.332"/>
              <node id="6" lon="13.404" lat="52.334"/><node id="7" lon="13.402" lat="52.334"/>
              <way id="8"><nd ref="1"/><nd ref="2"/><tag k="highway" v="residential"/><tag k="name" v="Reviver Test Road"/></way>
              <way id="9"><nd ref="4"/><nd ref="5"/><nd ref="6"/><nd ref="7"/><nd ref="4"/><tag k="natural" v="water"/><tag k="name" v="Reviver Test Lake"/></way>
            </osm>''')
            config={'name':'Label regression','sourceFile':str(source),'profile':'land','detail':'full',
                    'categories':['roads','food','water'],
                    'geometry':[[13.40,52.33],[13.41,52.33],[13.41,52.34],[13.40,52.34]]}
            previous=worker.OUT
            try:
                worker.OUT=io.StringIO()
                with contextlib.redirect_stdout(io.StringIO()): worker.build(config,root)
            finally: worker.OUT=previous
            labels=b''.join(p.read_bytes() for p in (root/'history').glob('*/files/*.LBL')).upper()
            for name in [b'REVIVER TEST ROAD',b'REVIVER TEST CAFE',b'REVIVER TEST LAKE']:
                self.assertIn(name,labels)
