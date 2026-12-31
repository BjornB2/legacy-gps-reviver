"""Cancellation must never interrupt the two-sided UART speed transition."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
import worker

class SerialCancellationTests(unittest.TestCase):
    def test_sigterm_is_deferred_until_host_and_device_speeds_match(self):
        script='''
import os,signal
from types import SimpleNamespace
from unittest.mock import patch
from emap_serial import EMapTransmission
state={'baud':9600}
class Link:
 pid_enable_async_events=1;pid_baud_rqst_data=2;pid_baud_acpt_data=3;pid_command_data=4
 def send_packet(self,*args):pass
 def expect_packet(self,*args):return {'data':(115200).to_bytes(4,'little')}
def change(baud):state['baud']=baud
def cancelled(*args):
 assert state['baud']==115200, state
 raise RuntimeError('cancelled safely')
signal.signal(signal.SIGTERM,cancelled)
tx=EMapTransmission.__new__(EMapTransmission)
tx.gps=SimpleNamespace(link=Link(),phys=SimpleNamespace(ser=SimpleNamespace(flush=lambda:None),set_baudrate=change),command=SimpleNamespace(cmnd_ack_ping=5))
tx.desired_baudrate=lambda rate:rate
try:
 with patch('emap_serial.time.sleep',side_effect=lambda delay:os.kill(os.getpid(),signal.SIGTERM)):
  tx.set_baudrate(115200)
except RuntimeError as error:
 assert str(error)=='cancelled safely'
else:raise AssertionError('Cancellation was lost')
'''
        subprocess.run([sys.executable,'-c',script],cwd=Path(__file__).parent,check=True,capture_output=True,text=True,timeout=10)

    def test_unwritten_addition_preparations_do_not_pollute_history(self):
        from emap_maps import save
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp);snapshot=root/'history/prepared';snapshot.mkdir(parents=True)
            save(snapshot/'manifest.json',{'complete':True,'image_size':7680,'origin':'local_build'})
            save(snapshot/'card.json',{'name':'Pending addition','additionPreparation':{'name':'Example'}})
            self.assertEqual(worker.history(root),[])
            save(snapshot/'restore-result.json',{'state':'written_restart_required'})
            self.assertEqual(len(worker.history(root)),1)
