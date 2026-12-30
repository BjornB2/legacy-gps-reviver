import io
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch
from shapely.geometry import box,mapping
from extracts import choose_regions,prepare,dataset,trusted_url


def feature(ident,geom,parent=None):
    return {'type':'Feature','geometry':mapping(geom),'properties':{'id':ident,'name':ident,'parent':parent,
            'urls':{'pbf':f'https://download.geofabrik.de/{ident}-latest.osm.pbf'}}}

class RegionTests(unittest.TestCase):
    def test_selects_smallest_covering_dataset_or_complete_subregions(self):
        world=feature('parent',box(0,0,10,10))
        a=feature('west',box(0,0,5,10),'parent');b=feature('east',box(5,0,10,10),'parent')
        index={'features':[world,a,b]}
        self.assertEqual([r['id'] for r in choose_regions(index,box(1,1,2,2))],['west'])
        self.assertEqual([r['id'] for r in choose_regions(index,box(4,1,6,2))],['east','west'])

    def test_incomplete_children_do_not_drop_uncovered_area(self):
        index={'features':[feature('all',box(0,0,10,10)),feature('left',box(0,0,4,10),'all'),feature('right',box(6,0,10,10),'all')]}
        self.assertEqual([r['id'] for r in choose_regions(index,box(3,1,7,2))],['all'])
        with self.assertRaises(ValueError):choose_regions(index,box(20,20,21,21))
        with self.assertRaises(ValueError):trusted_url('https://other.example/region.pbf')

class Response(io.BytesIO):
    status=200
    def __init__(self,data,headers=None):super().__init__(data);self.headers=headers or {'Content-Length':str(len(data)),'ETag':'"same"'}

class DatasetTests(unittest.TestCase):
    def test_cached_dataset_does_not_make_another_request(self):
        with tempfile.TemporaryDirectory() as temp:
            store=Path(temp);prop=feature('test',box(0,0,1,1))['properties']
            with patch('extracts.urllib.request.urlopen',return_value=Response(b'fixture')),patch('extracts.run_tool'):
                path,meta=dataset(prop,store,'mock',lambda *a:None)
            self.assertEqual(path.read_bytes(),b'fixture')
            with patch('extracts.urllib.request.urlopen') as request:
                again,_=dataset(prop,store,'mock',lambda *a:None)
                self.assertEqual(again,path);request.assert_not_called()

    def test_interrupted_download_resumes_with_if_range(self):
        with tempfile.TemporaryDirectory() as temp:
            store=Path(temp);prop=feature('test',box(0,0,1,1))['properties']
            with patch('extracts.urllib.request.urlopen',return_value=Response(b'first',{'Content-Length':'10','ETag':'"same"'})):
                with self.assertRaises(ValueError):dataset(prop,store,'mock',lambda *a:None)
            response=Response(b'other',{'Content-Range':'bytes 5-9/10','ETag':'"same"'});response.status=206
            with patch('extracts.urllib.request.urlopen',return_value=response) as request,patch('extracts.run_tool'):
                path,_=dataset(prop,store,'mock',lambda *a:None)
                self.assertEqual(request.call_args[0][0].get_header('Range'),'bytes=5-')
                self.assertEqual(path.read_bytes(),b'firstother')

@unittest.skipUnless(shutil.which('osmium'),'osmium-tool required for PBF integration test')
class PBFTests(unittest.TestCase):
    def test_real_pbf_local_filtering_and_cache(self):
        xml='''<osm version="0.6"><node id="1" lon="4" lat="52" version="1"/><node id="2" lon="4.01" lat="52" version="1"/><node id="3" lon="4.01" lat="52.01" version="1"/><node id="4" lon="4" lat="52.01" version="1"/>
        <way id="5" version="1"><nd ref="1"/><nd ref="2"/><tag k="highway" v="primary"/><tag k="name" v="Fixture road"/></way>
        <way id="6" version="1"><nd ref="1"/><nd ref="2"/><nd ref="3"/><nd ref="4"/><nd ref="1"/><tag k="building" v="yes"/></way></osm>'''
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp);src=root/'in.osm';src.write_text(xml);pbf=root/'in.osm.pbf'
            subprocess.run(['osmium','cat',str(src),'-o',str(pbf)],check=True,capture_output=True)
            config={'sourceFile':str(pbf),'detail':'full','categories':['roads']}
            region=box(3.999,51.999,4.011,52.011)
            with patch('extracts.urllib.request.urlopen') as request:
                output,meta=prepare(config,region,root,lambda *a:None)
                self.assertIn('Fixture road',output.read_text())
                self.assertNotIn('k="building"',output.read_text())
                stamp=output.stat().st_mtime
                again,_=prepare(config,region,root,lambda *a:None)
                self.assertEqual(again.stat().st_mtime,stamp);request.assert_not_called()
                config['categories'].append('buildings')
                detailed,_=prepare(config,region,root,lambda *a:None)
                self.assertIn('k="building"',detailed.read_text())
