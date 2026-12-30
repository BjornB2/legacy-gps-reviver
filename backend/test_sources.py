import unittest
from geometry import selection
from sources import overpass_query

class SourceTests(unittest.TestCase):
    def test_only_selected_categories_requested(self):
        region=selection({'geometry':[[4,52],[4.2,52],[4.2,52.2],[4,52.2]]})
        query=overpass_query({'categories':['roads','water'],'detail':'full'},region)
        self.assertIn('way[highway]',query)
        self.assertIn('relation[type=multipolygon][natural=water]',query)
        self.assertNotIn('[building]',query)
        self.assertNotIn('node(52',query) # No unfiltered bbox download.
        self.assertIn('(._;>>;)',query)

    def test_buildings_only_when_enabled_and_fine(self):
        region=selection({'geometry':[[4,52],[4.1,52],[4.1,52.1]]})
        for detail,expected in [('balanced',False),('full',True)]:
            query=overpass_query({'categories':['roads','buildings'],'detail':detail},region)
            self.assertEqual('[building]' in query,expected)

    def test_server_remark_is_preserved_and_failed_download_not_cached(self):
        import io
        import tempfile
        from pathlib import Path
        from unittest.mock import patch
        from worker import fetch_url
        with tempfile.TemporaryDirectory() as temp:
            path=Path(temp)/'source.osm'
            response=io.BytesIO(b'<osm><remark>runtime error: Query run out of memory</remark></osm>')
            with patch('worker.urllib.request.urlopen',return_value=response):
                with self.assertRaisesRegex(ValueError,'out of memory'):
                    fetch_url('https://example.test',path)
            self.assertFalse(path.exists())
            self.assertFalse(path.with_suffix('.partial').exists())

    def test_tiles_cover_selection_and_stay_bounded(self):
        from geometry import area_km2
        from sources import source_tiles
        from shapely.ops import unary_union
        region=selection({'geometry':[[4.55,52.26],[4.82,52.26],[4.82,52.53],[4.55,52.53]]})
        tiles=source_tiles(region)
        self.assertGreater(len(tiles),1)
        self.assertTrue(all(area_km2(tile)<102 for tile in tiles))
        self.assertLess(unary_union(tiles).symmetric_difference(region).area,1e-10)

    def test_merge_deduplicates_ids_and_preserves_member_references(self):
        import tempfile
        from pathlib import Path
        import xml.etree.ElementTree as ET
        from sources import merge_osm
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp);a=root/'a.osm';b=root/'b.osm';out=root/'merged.osm'
            a.write_text('<osm><node id="1" lon="4" lat="52" version="1"/><way id="2"><nd ref="1"/></way></osm>')
            b.write_text('<osm><node id="1" lon="4.1" lat="52" version="2"/><relation id="3"><member type="way" ref="2" role="outer"/></relation></osm>')
            merge_osm([a,b],out)
            result=ET.parse(out).getroot()
            self.assertEqual(len(result.findall('node')),1)
            self.assertEqual(result.find('node').get('lon'),'4.1')
            self.assertEqual(result.find('relation/member').get('ref'),'2')
            self.assertEqual([e.tag for e in result],['node','way','relation'])
            self.assertFalse(out.with_suffix('.sqlite.partial').exists())

    def test_successful_tiles_are_reused_after_a_later_tile_fails(self):
        import tempfile
        from pathlib import Path
        from unittest.mock import patch
        from worker import download
        region=selection({'geometry':[[4,52],[4.2,52],[4.2,52.2],[4,52.2]]})
        config={'categories':['roads'],'detail':'full'}
        calls=[]
        def fetch(url,path,body=None):
            calls.append(path)
            if len(calls)==2:raise ValueError('Synthetic interrupted request')
            path.write_text('<osm><node id="1" lon="4" lat="52"/></osm>')
        with tempfile.TemporaryDirectory() as temp,patch('worker.fetch_overpass',side_effect=fetch),patch('worker.emit'):
            root=Path(temp)
            with self.assertRaises(ValueError):download(config,region,root)
            first=calls[0]
            result,meta=download(config,region,root)
            self.assertTrue(result.exists())
            self.assertGreater(meta['tiles'],1)
            self.assertEqual(calls.count(first),1)

    def test_streamed_download_keeps_geometry_and_render_tags(self):
        import io
        import tempfile
        from pathlib import Path
        from unittest.mock import patch
        import xml.etree.ElementTree as ET
        from worker import fetch_url
        xml=b'<osm version="0.6"><node id="1" lon="4" lat="52" version="3" user="Someone" uid="123"><tag k="addr:postcode" v="1234AB"/><tag k="place" v="town"/></node><way id="2"><nd ref="1"/><tag k="name" v="Teststraat"/><tag k="highway" v="primary"/></way></osm>'
        with tempfile.TemporaryDirectory() as temp:
            path=Path(temp)/'source.osm'
            with patch('worker.urllib.request.urlopen',return_value=io.BytesIO(xml)):
                fetch_url('https://example.test',path)
            result=ET.parse(path).getroot()
            self.assertIsNone(result.find('node').get('user'))
            self.assertEqual(result.find('node').get('version'),'3')
            self.assertEqual(result.find('node/tag').get('k'),'place')
            self.assertEqual(result.find('way/nd').get('ref'),'1')
            self.assertEqual(len(result.findall('way/tag')),2)

    def test_interrupted_explicit_refresh_resumes_completed_tiles(self):
        import tempfile
        from pathlib import Path
        from unittest.mock import patch
        from worker import download
        region=selection({'geometry':[[4,52],[4.2,52],[4.2,52.2],[4,52.2]]})
        config={'categories':['roads'],'detail':'full','refresh':True};calls=[]
        def fetch(url,path,body=None):
            calls.append(path)
            if len(calls)==2:raise ValueError('Interrupted refresh')
            path.write_text('<osm><node id="1" lon="4" lat="52"/></osm>')
        with tempfile.TemporaryDirectory() as temp,patch('worker.fetch_overpass',side_effect=fetch),patch('worker.emit'):
            with self.assertRaises(ValueError):download(config,region,Path(temp))
            first=calls[0]
            result,_=download(config,region,Path(temp))
            self.assertTrue(result.exists());self.assertEqual(calls.count(first),1)
