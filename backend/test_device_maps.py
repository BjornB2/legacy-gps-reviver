import json
from pathlib import Path
import subprocess
import tempfile
from types import SimpleNamespace
import unittest
import worker
from emap_maps import extract,index,sha,save
from device_maps import inventory,describe,pack_for_compiler,remove_from_image,prepare_remove
PROJECT=Path(__file__).parent.parent
COMPILER=PROJECT/'tools/mkgmap/mkgmap.jar'

@unittest.skipUnless(COMPILER.is_file(),'mkgmap required')
class DeviceMapTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp=tempfile.TemporaryDirectory();cls.root=Path(cls.temp.name);cls.java=Path(worker.locate_java({}));cls.images=[]
        for ident,name,lon in [('10000001','Area One',4.0),('10000002','Area Two',4.1)]:
            folder=cls.root/ident;folder.mkdir();source=folder/'input.osm'
            source.write_text(f'<osm version="0.6"><node id="1" lat="52" lon="{lon}"/><node id="2" lat="52.01" lon="{lon+.01}"/><way id="3"><nd ref="1"/><nd ref="2"/><tag k="highway" v="residential"/><tag k="name" v="{name}"/></way></osm>')
            subprocess.run([str(cls.java),'-jar',str(COMPILER),'--latin1','--gmapsupp','--mapname='+ident,'--family-id=7123','--description='+name,'--output-dir='+str(folder),str(source)],check=True,capture_output=True)
            cls.images.append(folder/'gmapsupp.img')
        folder=cls.root/'combined';folder.mkdir()
        subprocess.run([str(cls.java),'-jar',str(COMPILER),'--gmapsupp','--output-dir='+str(folder),*[str(p) for p in cls.images]],check=True,capture_output=True)
        cls.image=(folder/'gmapsupp.img').read_bytes()
    @classmethod
    def tearDownClass(cls):cls.temp.cleanup()
    def fake_card(self,image=None):
        image=self.image if image is None else image
        _,ds,_=index(image);files=extract(image);reads=[]
        def read(name,size=None):
            reads.append(name)
            return image[:ds] if name=='' else files[name]
        return SimpleNamespace(read_file=read,properties=SimpleNamespace(mem_size=8*1024*1024),reads=reads)
    def test_inventory_uses_device_metadata_and_bounds_not_local_names(self):
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp);save(root/'history/stale/card.json',{'name':'WRONG LOCAL NAME'})
            card=self.fake_card();value,_,_=inventory(card,root)
            self.assertEqual([m['name']for m in value['maps']],['Area One','Area Two'])
            self.assertTrue(all(m['bounds']for m in value['maps']))
            self.assertTrue(all(name=='' or name.endswith(('.MPS','.TRE'))for name in card.reads))
            self.assertEqual(value['used'],len(self.image))
            self.assertEqual(value['used']+value['free'],value['capacity'])
            self.assertEqual(sum(m['allocatedSize']for m in value['maps'])+value['sharedBytes'],value['used'])
            self.assertTrue(all(m['removable']for m in value['maps']))
    def test_inventory_does_not_read_large_map_payload(self):
        # A 1.3 MB vector body must have no effect on inventory read volume.
        original=self.images[0].read_bytes();files=extract(original)
        files['10000001.RGN']=b'X'*1_300_000
        image=pack_for_compiler(original,files)
        with tempfile.TemporaryDirectory() as temp:
            card=self.fake_card(image)
            result,_,_=inventory(card,Path(temp))
            self.assertGreater(result['used'],1_300_000)
            self.assertIsNotNone(result['maps'][0]['bounds'])
            self.assertFalse(any(name.endswith(('.RGN','.LBL','.SRT')) for name in card.reads))
            self.assertLess(sum(len(files[name]) for name in card.reads if name),30_000)

    def test_restart_metadata_updates_history_without_byte_verification(self):
        from device_maps import record_restart
        from emap_maps import import_image
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp);snapshot=root/'snapshot'
            import_image(self.images[0],snapshot)
            save(snapshot/'restore-result.json',{'state':'written_restart_required','started':'2020-01-01T00:00:00+00:00'})
            card=self.fake_card(self.images[0].read_bytes())
            value,directory,_=inventory(card,root)
            record_restart(snapshot,directory)
            self.assertEqual(worker.item(snapshot)['state'],'uploaded')
            self.assertFalse((snapshot/'verify-result.json').exists())
            self.assertFalse(any(n.endswith(('.RGN','.LBL')) for n in card.reads))
            with self.assertRaises(ValueError):
                record_restart(snapshot,inventory(self.fake_card(),root)[1])

    def test_lossless_wrapper_handles_multi_part_file_allocations(self):
        files={'10000001.TRE':b'tre','10000001.RGN':b'X'*(512*241+17),'10000001.LBL':b'labels'}
        self.assertEqual(extract(pack_for_compiler(self.image,files)),files)
    def test_removing_one_map_preserves_every_other_tile_subfile(self):
        with tempfile.TemporaryDirectory() as temp:
            result,empty=remove_from_image(self.image,'10000001',temp,self.java,COMPILER);self.assertFalse(empty)
            original=extract(self.image);actual=extract(result);wanted={n:v for n,v in original.items()if n.startswith('10000002.')}
            self.assertTrue(wanted);self.assertTrue(all(actual[n]==v for n,v in wanted.items()))
            self.assertFalse(any(n.startswith('10000001.')for n in actual))
            metadata={n:v for n,v in actual.items()if n.endswith(('.MPS','.TRE'))};_,ds,_=index(result)
            self.assertEqual([m['name']for m in describe(result[:ds],metadata,8*1024*1024)['maps']],['Area Two'])
    def test_batch_removal_preserves_unselected_map_bytes_and_name(self):
        from device_maps import combine_images,mps_maps
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp)
            # Give a third ordinary map a distinct tile ID using the compiler.
            folder=root/'third';folder.mkdir()
            source=folder/'input.osm';source.write_text('<osm version="0.6"><node id="1" lat="52" lon="4.2"><tag k="place" v="village"/><tag k="name" v="Area Three"/></node></osm>')
            subprocess.run([str(self.java),'-jar',str(COMPILER),'--latin1','--gmapsupp','--mapname=10000003','--family-id=7123','--description=Area Three','--output-dir='+str(folder),str(source)],check=True,capture_output=True)
            three,_=combine_images(self.image,(folder/'gmapsupp.img').read_bytes(),'Area Three',root/'merge',self.java,COMPILER,8*1024*1024)
            result,empty=remove_from_image(three,['10000001','10000003'],root/'remove',self.java,COMPILER)
            self.assertFalse(empty)
            actual=extract(result);original=extract(three)
            self.assertEqual({n.split('.')[0] for n in actual if n.endswith('.TRE')},{'10000002'})
            self.assertTrue(all(actual[n]==v for n,v in original.items() if n.startswith('10000002.')))
            names={}
            for n,v in actual.items():
                if n.endswith('.MPS'):names.update(mps_maps(v))
            self.assertEqual(names['10000002']['name'],'Area Two')
    def test_batch_removal_of_all_maps_uses_empty_card(self):
        with tempfile.TemporaryDirectory() as temp:
            result,empty=remove_from_image(self.image,['10000001','10000002'],temp,self.java,COMPILER)
            self.assertTrue(empty)
            self.assertFalse(any(n.startswith(('10000001.','10000002.')) for n in extract(result)))
    def test_batch_removal_rejects_empty_or_missing_selection(self):
        with tempfile.TemporaryDirectory() as temp:
            for ids in [[],['10000001','99999999']]:
                with self.assertRaises(ValueError):
                    remove_from_image(self.image,ids,temp,self.java,COMPILER)
                with self.assertRaises(ValueError):
                    current,_,_=inventory(self.fake_card(),Path(temp))
                    prepare_remove(self.fake_card(),Path(temp),ids,current['indexHash'],Path(temp)/'new',self.java,COMPILER)
            self.assertFalse((Path(temp)/'new').exists())

    def test_last_map_becomes_a_real_empty_tile_and_requires_fingerprint(self):
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp);result,empty=remove_from_image(self.images[0].read_bytes(),'10000001',root/'compile',self.java,COMPILER);self.assertTrue(empty)
            javac=self.java.with_name('javac')
            if javac.is_file():
                subprocess.run([str(javac),'-cp',str(COMPILER),'-d',str(root),str(PROJECT/'scripts/LabelAudit.java')],check=True,capture_output=True)
                image=root/'empty.img';image.write_bytes(result)
                decoded=subprocess.run([str(self.java),'-cp',str(COMPILER)+':'+str(root),'LabelAudit',str(image),'--all'],check=True,capture_output=True,text=True)
                self.assertEqual(len(decoded.stdout.strip().splitlines()),1)
            card=self.fake_card(result);normal,directory,metadata=inventory(card,root);self.assertEqual(len(normal['maps']),1)
            marker={'indexHash':normal['indexHash'],'metadata':{n:sha(v)for n,v in metadata.items()if n.endswith('.MPS')},'files':{n:sha(v)for n,v in extract(result).items()}};save(root/'empty-card.json',marker)
            value,_,_=inventory(card,root);self.assertEqual(value['maps'],[]);self.assertEqual(value['sharedBytes'],value['used'])
            marker['metadata']={};save(root/'empty-card.json',marker)
            value,_,_=inventory(card,root);self.assertEqual(len(value['maps']),1)
    def test_changed_device_index_rejects_removal_before_rewrite(self):
        with tempfile.TemporaryDirectory() as temp:
            with self.assertRaisesRegex(ValueError,'gewijzigd'):
                prepare_remove(self.fake_card(),Path(temp),'10000001','stale',Path(temp)/'new',self.java,COMPILER)

    def test_addition_preserves_existing_bytes_and_sets_new_device_name(self):
        from device_maps import combine_images,mps_maps
        with tempfile.TemporaryDirectory() as temp:
            first=self.images[0].read_bytes();second=self.images[1].read_bytes()
            combined,identifiers=combine_images(first,second,'Vaargebied été',temp,self.java,COMPILER,8*1024*1024)
            self.assertEqual(identifiers,['10000002'])
            actual=extract(combined)
            from device_maps import same_shared_file
            self.assertTrue(all(actual[n]==v for n,v in extract(first).items() if not n.endswith('.MPS')))
            self.assertTrue(all(same_shared_file(n,actual[n],v) for n,v in extract(second).items() if not n.endswith('.MPS')))
            names={}
            for n,v in actual.items():
                if n.endswith('.MPS'):names.update(mps_maps(v))
            self.assertEqual(names['10000001']['name'],'Area One')
            self.assertEqual(names['10000002']['name'],'Vaargebied été')

    def test_addition_rejects_duplicate_or_colliding_ids_without_replacement(self):
        from device_maps import combine_images
        first=self.images[0].read_bytes()
        with tempfile.TemporaryDirectory() as temp:
            with self.assertRaisesRegex(ValueError,'staat al'):
                combine_images(first,first,'Same',temp,self.java,COMPILER,8*1024*1024)
            files=extract(first);files['10000001.RGN']+=b'changed'
            changed=pack_for_compiler(first,files)
            with self.assertRaisesRegex(ValueError,'kaart-ID'):
                combine_images(first,changed,'Different',temp,self.java,COMPILER,8*1024*1024)

    def test_addition_checks_exact_combined_capacity(self):
        from device_maps import combine_images
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp);first=self.images[0].read_bytes();second=self.images[1].read_bytes()
            combined,_=combine_images(first,second,'New',root/'normal',self.java,COMPILER,8*1024*1024)
            exact,_=combine_images(first,second,'New',root/'exact',self.java,COMPILER,len(combined))
            self.assertEqual(len(exact),len(combined))
            with self.assertRaisesRegex(ValueError,'gecombineerde kaartset is'):
                combine_images(first,second,'New',root/'too-large',self.java,COMPILER,len(combined)-1)

    def test_addition_name_validation_rejects_unsupported_or_control_text(self):
        from device_maps import valid_map_name
        self.assertEqual(valid_map_name('  Côte près du lac  '),'Côte près du lac')
        for name in ['','x'*51,'map\x00name','map\nname','map\n','\tmap','🚤 route']:
            with self.subTest(name=name),self.assertRaises(ValueError):valid_map_name(name)

    def test_prepared_addition_rechecks_device_and_reuses_compiled_result(self):
        from device_maps import prepare_add,check_prepared_add
        from emap_maps import import_image
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp);current=root/'history/current';incoming=root/'history/incoming';prepared=root/'history/prepared'
            import_image(self.images[0],current);import_image(self.images[1],incoming)
            card=self.fake_card(self.images[0].read_bytes());before,_,_=inventory(card,root)
            value=prepare_add(card,root,incoming,'New named map',before['indexHash'],prepared,self.java,COMPILER)
            self.assertEqual(value['incomingID'],'incoming');self.assertEqual(value['preparedID'],'prepared')
            self.assertEqual(value['mapCount'],2)
            result=check_prepared_add(card,root,prepared,value['indexHash'])
            self.assertEqual(result['totalSize'],value['totalSize'])
            self.assertTrue((current/'restore.img').exists())
            with self.assertRaisesRegex(ValueError,'gewijzigd'):
                check_prepared_add(self.fake_card(self.image),root,prepared,value['indexHash'])

    def test_cancel_during_serial_negotiation_closes_port_and_resets_rate(self):
        from unittest.mock import Mock,patch,call
        from emap_maps import Card
        physical=SimpleNamespace(synchronize=Mock(),close=Mock())
        gps=SimpleNamespace(product_id=111,get_memory_properties=Mock(return_value=SimpleNamespace(mem_region=10)))
        transmission=SimpleNamespace(set_baudrate=Mock(side_effect=[RuntimeError('cancel'),None]))
        with patch('emap_maps.ReliableLink',return_value=physical),patch('emap_maps.garmin.Garmin',return_value=gps),patch('emap_maps.EMapTransmission',return_value=transmission):
            with self.assertRaisesRegex(RuntimeError,'cancel'):Card('fake',115200)
        self.assertEqual(transmission.set_baudrate.call_args_list,[call(115200),call(9600)])
        physical.close.assert_called_once()


    def test_srt_creation_time_does_not_block_adding_a_later_build(self):
        from device_maps import combine_images
        first=self.images[0].read_bytes();second=self.images[1].read_bytes();fresh=extract(second)
        name=next(n for n in fresh if n.endswith('.SRT'))
        changed=bytearray(fresh[name]);changed[20]=(changed[20]+17)%60;fresh[name]=bytes(changed)
        second=pack_for_compiler(second,fresh)
        with tempfile.TemporaryDirectory() as temp:
            image,_=combine_images(first,second,'Later build',temp,self.java,COMPILER,8*1024*1024)
            actual=extract(image)
            self.assertTrue(all(actual[n]==v for n,v in extract(first).items() if not n.endswith('.MPS')))
            self.assertEqual(actual[name],extract(first)[name])
            self.assertTrue(all(actual[n]==v for n,v in fresh.items() if n.startswith('10000002.')))

    def test_accented_names_survive_ascii_encoded_imported_tiles(self):
        from device_maps import combine_images,mps_maps
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp);source=root/'input.osm'
            source.write_text('<osm version="0.6"><node id="1" lat="52" lon="4"/><node id="2" lat="52.01" lon="4.01"/><way id="3"><nd ref="1"/><nd ref="2"/><tag k="highway" v="residential"/></way></osm>')
            subprocess.run([str(self.java),'-jar',str(COMPILER),'--gmapsupp','--mapname=10000003','--family-id=7123','--output-dir='+str(root),str(source)],check=True,capture_output=True)
            original=(root/'gmapsupp.img').read_bytes()
            for i,name in enumerate(['Kaart aan boord é','Côte près du lac','Â£ €']):
                image,_=combine_images(None,original,name,root/str(i),self.java,COMPILER,8*1024*1024)
                actual=extract(image);names={}
                for filename,data in actual.items():
                    if filename.endswith('.MPS'):names.update(mps_maps(data))
                self.assertEqual(names['10000003']['name'],name)
                self.assertTrue(all(actual[n]==v for n,v in extract(original).items() if not n.endswith('.MPS')))


    def test_existing_accented_names_survive_later_addition_and_removal(self):
        from device_maps import combine_images,mps_maps
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp);images=[]
            for i in [3,4]:
                folder=root/str(i);folder.mkdir();source=folder/'input.osm'
                source.write_text('<osm version="0.6"><node id="1" lat="52" lon="4"/><node id="2" lat="52.01" lon="4.01"/><way id="3"><nd ref="1"/><nd ref="2"/><tag k="highway" v="residential"/></way></osm>')
                subprocess.run([str(self.java),'-jar',str(COMPILER),'--gmapsupp',f'--mapname=1000000{i}','--family-id=7123','--output-dir='+str(folder),str(source)],check=True,capture_output=True)
                images.append((folder/'gmapsupp.img').read_bytes())
            first,_=combine_images(None,images[0],'Étang privé',root/'first',self.java,COMPILER,8*1024*1024)
            both,_=combine_images(first,images[1],'Forêt été',root/'both',self.java,COMPILER,8*1024*1024)
            remaining,empty=remove_from_image(both,'10000004',root/'remove',self.java,COMPILER)
            self.assertFalse(empty)
            names={}
            for filename,data in extract(remaining).items():
                if filename.endswith('.MPS'):names.update(mps_maps(data))
            self.assertEqual(names['10000003']['name'],'Étang privé')
            self.assertNotIn('10000004',names)
            self.assertTrue(all(extract(remaining)[n]==v for n,v in extract(first).items() if not n.endswith('.MPS')))
