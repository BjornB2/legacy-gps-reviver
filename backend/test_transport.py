"""Protocol fault tests and wholly synthetic IMG fixture (no personal map data).
SPDX-License-Identifier: GPL-2.0-or-later
"""
import json
from pathlib import Path
import struct
import tempfile
import unittest
from pygarmin.error import LinkError
from emap_link import ReliableLink
from emap_maps import extract, import_image, load_snapshot
from worker import item, safe_snapshot

def tiny_image():
    data=bytearray(2560)
    data[16:22]=b'DSKIMG';data[65:71]=b'GARMIN';data[0x61]=9
    data[1024]=1;data[1025:1036]=b' '*11;data[1036:1040]=struct.pack('<I',2048)
    data[1536]=1;data[1537:1548]=b'00000001TRE';data[1548:1552]=struct.pack('<I',13)
    data[1568:2048]=struct.pack('<240H',4,*([65535]*239))
    data[2048:2061]=b'test map data'
    return bytes(data)

class TransportTests(unittest.TestCase):
    def fake(self,packets):
        link=ReliableLink('unused');stream=iter(packets);link.receive=lambda:next(stream)
        link.sent=[];link.write=lambda data:link.sent.append(link.unpack(data))
        return link
    def test_early_reply_is_preserved_once(self):
        data={'id':74,'data':b'\0\0'}
        link=self.fake([data,{'id':6,'data':b'K\0'}]);link.send_packet(75,10)
        self.assertEqual(link.read_packet(),data)
        self.assertEqual([x['id'] for x in link.sent],[75,6])
    def test_nak_resends_exact_offset_and_data(self):
        link=self.fake([{'id':21,'data':b'$\0'},{'id':6,'data':b'$\0'}])
        link.send_packet(36,b'\0\0\0\0abc')
        self.assertEqual(link.sent[0],link.sent[1])
    def test_retries_are_bounded(self):
        link=self.fake([{'id':21,'data':b'$\0'}]*4)
        with self.assertRaises(LinkError): link.send_packet(36,b'abc')
        self.assertEqual(len(link.sent),4)
    def test_old_ack_does_not_confirm_a_new_packet(self):
        link=self.fake([{'id':6,'data':b'K\0'},{'id':6,'data':b'$\0'}])
        link.send_packet(36,b'data')
        self.assertEqual(link.metrics['stale_acks'],1)

class SnapshotTests(unittest.TestCase):
    def test_synthetic_snapshot_and_corruption(self):
        with tempfile.TemporaryDirectory() as temp:
            path=Path(temp);image=path/'test.img';image.write_bytes(tiny_image())
            import_image(image,path/'snapshot')
            self.assertEqual(load_snapshot(path/'snapshot')[2],{'00000001.TRE':b'test map data'})
            data=bytearray((path/'snapshot/restore.img').read_bytes());data[-1]^=1
            (path/'snapshot/restore.img').write_bytes(data)
            with self.assertRaisesRegex(ValueError,'checksum'):load_snapshot(path/'snapshot')
    def test_truncated_allocation_rejected(self):
        with self.assertRaisesRegex(ValueError,'Truncated'):extract(tiny_image()[:2200])
    def test_incomplete_snapshot_rejected(self):
        with tempfile.TemporaryDirectory() as temp:
            path=Path(temp);(path/'manifest.json').write_text('{"complete":false}')
            with self.assertRaisesRegex(ValueError,'Incomplete'):load_snapshot(path)
    def test_path_escape_rejected(self):
        with self.assertRaises(ValueError):safe_snapshot(Path('/tmp/test'),'../another')
    def test_old_verification_cannot_hide_new_failed_upload(self):
        with tempfile.TemporaryDirectory() as temp:
            p=Path(temp);(p/'manifest.json').write_text('{"complete":true}')
            (p/'restore-result.json').write_text(json.dumps({'started':'2026-02-01','state':'failed'}))
            (p/'verify-result.json').write_text(json.dumps({'verified':'2026-01-01','state':'verified'}))
            self.assertEqual(item(p)['state'],'failed')


class RestorePhaseTests(unittest.TestCase):
    def card(self,fail=None):
        from types import SimpleNamespace
        from collections import Counter
        phys=SimpleNamespace(timeout=1,metrics=Counter(),synchronize=lambda:None)
        phys.set_timeout=lambda value:setattr(phys,'timeout',value)
        calls=[]
        def send(pid,data):
            calls.append((pid,phys.timeout));phys.metrics['last_command_pid']=pid
            if pid==fail:raise LinkError('Reading packet timed out')
        def ready(pid):
            self.assertEqual(pid,74);self.assertGreaterEqual(phys.timeout,5)
            if fail=='ready':raise LinkError('Reading packet timed out')
            return {'id':74,'data':b'\0\0'}
        return SimpleNamespace(phys=phys,gps=SimpleNamespace(link=SimpleNamespace(send_packet=send,expect_packet=ready)),
                               properties=SimpleNamespace(mem_size=8388608),baud=115200,wrote=False,calls=calls)

    def snapshot(self,temp):
        root=Path(temp);src=root/'in.img';src.write_bytes(tiny_image());import_image(src,root/'snapshot');return root/'snapshot'

    def test_longer_preparation_timeout_then_fast_packet_timeout(self):
        from emap_maps import restore
        with tempfile.TemporaryDirectory() as temp:
            path=self.snapshot(temp);card=self.card();restore(card,path)
            result=json.loads((path/'restore-result.json').read_text())
            self.assertEqual(result['state'],'written_restart_required')
            self.assertEqual(result['bytes_confirmed'],len(tiny_image()))
            self.assertIn((75,5),card.calls);self.assertIn((36,1),card.calls)
            self.assertEqual(card.phys.timeout,1)

    def test_initialization_failure_records_specific_phase_and_zero_bytes(self):
        from emap_maps import restore,MapTransferError
        with tempfile.TemporaryDirectory() as temp:
            path=self.snapshot(temp);card=self.card(fail='ready')
            with self.assertRaises(MapTransferError) as raised:restore(card,path)
            result=json.loads((path/'restore-result.json').read_text())
            self.assertEqual(result['phase'],'wait_ready');self.assertEqual(result['bytes_confirmed'],0)
            self.assertEqual(raised.exception.transfer_phase,'wait_ready')
            self.assertNotIn('GPS. Zet hem aan',str(raised.exception))
            self.assertFalse(any(pid==36 for pid,timeout in card.calls))

    def test_finish_timeout_preserves_all_confirmed_bytes_and_attempt_history(self):
        from emap_maps import restore,MapTransferError
        with tempfile.TemporaryDirectory() as temp:
            path=self.snapshot(temp);(path/'restore-result.json').write_text('{"old_attempt":true}')
            with self.assertRaises(MapTransferError):restore(self.card(fail=45),path)
            result=json.loads((path/'restore-result.json').read_text())
            self.assertEqual(result['state'],'finish_unconfirmed')
            self.assertEqual(result['bytes_confirmed'],len(tiny_image()))
            self.assertTrue(list((path/'transfers').glob('*.json')))


class DelayedDeviceTests(unittest.TestCase):
    def test_real_link_accepts_delayed_ready_and_finish_without_retries(self):
        from types import SimpleNamespace
        from unittest.mock import patch
        from emap_maps import restore
        physical=ReliableLink('synthetic');clock=[0.0]
        class Serial:
            timeout=1
            def __init__(self):self.frames=[]
            @property
            def in_waiting(self):
                return len(self.frames[0][1]) if self.frames and self.frames[0][0]<=clock[0] else 0
            def read(self,count):
                if not self.frames or self.frames[0][0]>clock[0]+self.timeout:
                    clock[0]+=self.timeout;return b''
                clock[0]=max(clock[0],self.frames[0][0])
                when,data=self.frames[0];value=data[:count];data=data[count:]
                if data:self.frames[0]=(when,data)
                else:self.frames.pop(0)
                return value
            def write(self,data):
                packet=physical.unpack(data);pid=packet['id']
                if pid in (28,75,36,45):
                    delay=3 if pid==45 else 0
                    self.frames.append((clock[0]+delay,physical.pack(6,pid)))
                    if pid==75:self.frames.append((clock[0]+6,physical.pack(74,b'\0\0')))
                return len(data)
            def flush(self):pass
            def reset_input_buffer(self):self.frames=[]
            def close(self):pass
        physical.ser=Serial()
        def expect(pid):
            packet=physical.read_packet();self.assertEqual(packet['id'],pid);return packet
        card=SimpleNamespace(phys=physical,gps=SimpleNamespace(link=SimpleNamespace(send_packet=physical.send_packet,expect_packet=expect)),
                             properties=SimpleNamespace(mem_size=8388608),baud=115200,wrote=False)
        with tempfile.TemporaryDirectory() as temp,patch('emap_link.time.sleep'):
            root=Path(temp);src=root/'in.img';src.write_bytes(tiny_image());path=root/'snapshot';import_image(src,path)
            restore(card,path)
            result=json.loads((path/'restore-result.json').read_text())
            self.assertEqual(result['state'],'written_restart_required')
            self.assertEqual(result['bytes_confirmed'],len(tiny_image()))
            self.assertGreaterEqual(clock[0],9)
            self.assertEqual(physical.metrics['read_errors'],0)
            self.assertEqual(physical.metrics['retransmissions'],0)


if __name__=='__main__':unittest.main()
