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

    def test_area_names_are_only_on_switchable_pois_and_buildings_keep_landcover(self):
        import subprocess
        from styles import make_style, label_category
        from preview import make_preview
        project=Path(__file__).parent.parent
        java=Path(worker.locate_java({}));javac=java.with_name('javac')
        if not javac.is_file():self.skipTest('JDK required for compiled IMG object audit')
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp);source=root/'areas.osm'
            source.write_text('''<osm version="0.6">
              <node id="1" lon="13.402" lat="52.332"/><node id="2" lon="13.408" lat="52.332"/>
              <node id="3" lon="13.408" lat="52.338"/><node id="4" lon="13.402" lat="52.338"/>
              <way id="5"><nd ref="1"/><nd ref="2"/><nd ref="3"/><nd ref="4"/><nd ref="1"/><tag k="natural" v="water"/><tag k="name" v="Test Pond"/></way>
              <way id="6"><nd ref="1"/><nd ref="2"/><nd ref="3"/><nd ref="4"/><nd ref="1"/><tag k="natural" v="wood"/><tag k="name" v="Test Forest"/></way>
              <way id="7"><nd ref="1"/><nd ref="2"/><nd ref="3"/><nd ref="4"/><nd ref="1"/><tag k="leisure" v="park"/><tag k="name" v="Test Park"/></way>
              <way id="8"><nd ref="1"/><nd ref="2"/><nd ref="3"/><nd ref="4"/><nd ref="1"/><tag k="building" v="yes"/><tag k="name" v="Test Building"/></way>
            </osm>''')
            config={'name':'Area labels','sourceFile':str(source),'detail':'full',
                    'categories':['water','landuse','buildings'],
                    'geometry':[[13.40,52.33],[13.41,52.33],[13.41,52.34],[13.40,52.34]]}
            previous=worker.OUT
            try:
                worker.OUT=io.StringIO()
                with contextlib.redirect_stdout(io.StringIO()): worker.build(config,root)
            finally: worker.OUT=previous
            snapshot=next((root/'history').iterdir())
            features=make_preview(snapshot/'build/clipped.osm',snapshot/'build/style',config)['features']
            areas=[f for f in features if f['kind']=='polygons']
            self.assertEqual(len(areas),4)
            self.assertTrue(all(not f['name'] for f in areas if f['code']!='0x13'))
            self.assertEqual(next(f['name'] for f in areas if f['code']=='0x13'),'Test Building')
            subprocess.run([str(javac),'-cp',str(project/'tools/mkgmap/mkgmap.jar'),'-d',str(root),str(project/'scripts/LabelAudit.java')],check=True,capture_output=True)
            result=subprocess.run([str(java),'-cp',str(project/'tools/mkgmap/mkgmap.jar')+':'+str(root),'LabelAudit',str(snapshot/'restore.img'),'--all'],check=True,capture_output=True,text=True)
            rows=[line.split('\t',3) for line in result.stdout.splitlines()[1:] if line.count('\t')==3]
            fine=[r for r in rows if r[0]=='0']
            for name in ['TEST POND','TEST FOREST','TEST PARK']:
                named=[r for r in fine if r[3]==name]
                self.assertTrue(named,name)
                self.assertTrue(all(r[1]=='point' and int(r[2],16)==0x2f00 for r in named),named)
            for code in [0x3c,0x50,0x17]:
                shapes=[r for r in fine if r[1]=='polygon' and int(r[2],16)==code]
                self.assertTrue(shapes)
                self.assertTrue(all(not r[3] for r in shapes))
            self.assertTrue(any(r[1]=='polygon' and int(r[2],16)==0x13 and r[3]=='TEST BUILDING' for r in fine))

    def test_water_points_keep_real_names_without_generic_labels(self):
        from styles import make_style
        from preview import make_preview
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp);source=root/'water.osm'
            source.write_text('''<osm version="0.6">
              <node id="1" lon="13.401" lat="52.331"><tag k="bridge" v="yes"/></node>
              <node id="2" lon="13.402" lat="52.332"><tag k="waterway" v="lock_gate"/></node>
              <node id="3" lon="13.403" lat="52.333"><tag k="mooring" v="yes"/></node>
              <node id="4" lon="13.404" lat="52.334"><tag k="seamark:type" v="buoy_lateral"/></node>
              <node id="5" lon="13.405" lat="52.335"><tag k="seamark:type" v="beacon_lateral"/><tag k="seamark:name" v="Reviver Named Beacon"/></node>
              <node id="6" lon="13.406" lat="52.336"><tag k="leisure" v="marina"/><tag k="name" v="Reviver Named Marina"/></node>
              <node id="7" lon="13.407" lat="52.337"><tag k="place" v="town"/><tag k="name" v="Reviver Named Town"/></node>
              <way id="8"><nd ref="1"/><nd ref="2"/><tag k="waterway" v="canal"/><tag k="name" v="Named Canal"/></way>
              <way id="9"><nd ref="2"/><nd ref="3"/><tag k="waterway" v="river"/><tag k="ref" v="Named River Ref"/></way>
              <way id="10"><nd ref="3"/><nd ref="4"/><tag k="highway" v="path"/><tag k="name" v="Named Trail"/></way>
            </osm>''')
            config={'name':'Water labels','sourceFile':str(source),'detail':'full',
                    'categories':['water','marinas','mooring','bridges','seamarks','places','paths'],
                    'geometry':[[13.40,52.33],[13.41,52.33],[13.41,52.34],[13.40,52.34]]}
            style=root/'style';make_style(style,config)
            features=make_preview(source,style,config)['features']
            self.assertEqual(len(features),12)
            self.assertEqual([f['name'] for f in features[:4]],['']*4)
            from styles import label_category
            self.assertTrue(all(label_category(f['kind'],f['code']) for f in features if f['name']))
            self.assertTrue(all(label_category(f['kind'],f['code'])=='poi' for f in features if f['name'] in {'Named Canal','Named River Ref'}))
            self.assertTrue(all(label_category(f['kind'],f['code'])=='roads' for f in features if f['name']=='Named Trail'))
            self.assertEqual([f['name'] for f in features if f['kind']=='lines'],['','','Named Trail'])
            previous=worker.OUT
            try:
                worker.OUT=io.StringIO()
                with contextlib.redirect_stdout(io.StringIO()): worker.build(config,root)
            finally: worker.OUT=previous
            labels=b''.join(p.read_bytes() for p in (root/'history').glob('*/files/*.LBL')).upper()
            for name in [b'REVIVER NAMED BEACON',b'REVIVER NAMED MARINA',b'REVIVER NAMED TOWN',b'NAMED CANAL',b'NAMED RIVER REF',b'NAMED TRAIL']:
                self.assertIn(name,labels)
            for generic in [b'BRIDGE',b'LOCK',b'MOORING',b'BUOY_LATERAL',b'BEACON_LATERAL']:
                self.assertNotIn(generic,labels)


class StyleVersionContract(unittest.TestCase):
    def test_frontend_and_builder_use_the_same_style_version(self):
        import re
        from styles import STYLE_VERSION
        source=(Path(__file__).parent.parent/'Sources/LegacyGPSReviverKit/MapRecipe.swift').read_text()
        version=re.search(r'currentStyleVersion\s*=\s*(\d+)',source)
        self.assertIsNotNone(version)
        self.assertEqual(int(version.group(1)),STYLE_VERSION,
                         'A version mismatch hides the freshly built preview and upload action')
