import tempfile
from pathlib import Path
from unittest.mock import patch,Mock
from types import SimpleNamespace
from test_device_maps import DeviceMapTests,COMPILER
from device_maps import assemble_set,write_set
from emap_maps import import_image,extract

class MapSetTests(DeviceMapTests):
    def test_offline_exact_entries_and_removed_exclusion(self):
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp)
            import_image(self.images[0],root/'history/one');import_image(self.images[1],root/'history/two')
            value=assemble_set(root,[{'id':'a','name':'First','snapshotID':'one'},{'id':'b','name':'Second','snapshotID':'two'},{'id':'deleted','name':'Gone','snapshotID':'one','removed':True}],None,root/'history/set',self.java,COMPILER)
            self.assertEqual(value['mapCount'],2)
            self.assertEqual(set(value['entryMapIDs']),{'a','b'})
            self.assertTrue((root/'history/set/card.json').exists())
    def test_write_only_uses_capacity_and_restore(self):
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp);snapshot=root/'snapshot';import_image(self.images[0],snapshot)
            card=SimpleNamespace(properties=SimpleNamespace(mem_size=8*1024*1024),read_file=Mock(side_effect=AssertionError('No inventory during write')))
            with patch('emap_maps.restore') as restore:write_set(card,snapshot,root)
            restore.assert_called_once_with(card,snapshot);card.read_file.assert_not_called()
            card.properties.mem_size=1
            with patch('emap_maps.restore') as restore:
                with self.assertRaises(ValueError):write_set(card,snapshot,root)
                restore.assert_not_called()
    def test_empty_offline_set(self):
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp);value=assemble_set(root,[],None,root/'history/empty',self.java,COMPILER)
            self.assertEqual(value['mapCount'],0)
            self.assertGreater(value['totalSize'],0)

    def test_select_single_tile_from_multi_tile_snapshot(self):
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp);source=root/'source.img';source.write_bytes(self.image);import_image(source,root/'history/multiple')
            value=assemble_set(root,[{'id':'one','name':'Selected only','snapshotID':'multiple','deviceMapID':'10000002'}],None,root/'history/set',self.java,COMPILER)
            self.assertEqual(value['entryMapIDs'],{'one':['10000002']})
            files=extract((root/'history/set/restore.img').read_bytes())
            self.assertFalse(any(n.startswith('10000001.') for n in files))

    def test_load_set_cached_uses_live_metadata_without_full_geometry_read(self):
        import io,json,worker
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp);import_image(self.images[0],root/'history/cached')
            card=self.fake_card(self.images[0].read_bytes());card.close=Mock()
            previous=worker.OUT;worker.OUT=io.StringIO()
            try:
                with patch('emap_maps.Card',return_value=card),patch('emap_maps.backup',side_effect=AssertionError('Cached import must not reread geometry')):
                    worker.serial_action('load-set',{'port':'/dev/cu.fake','baud':115200},root)
                events=[json.loads(line)for line in worker.OUT.getvalue().splitlines()]
            finally:worker.OUT=previous
            inventories=[v for v in events if v['event']=='deviceMaps']
            self.assertEqual(len(inventories),2)
            self.assertEqual(inventories[-1]['snapshotID'],'cached')
            self.assertTrue(all(not name.endswith('.RGN')for name in card.reads))
