"""Location is explicitly requested, never included in ordinary identification."""
import io
import json
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch, MagicMock
import worker

class LocationProtocol(unittest.TestCase):
    def run_action(self, action):
        gps=MagicMock();gps.product_id=111;gps.product_description='eMap test'
        gps.get_memory_properties.return_value=SimpleNamespace(mem_size=8388608)
        gps.get_position.return_value.as_degrees.return_value=SimpleNamespace(lat=52.37,lon=4.9)
        previous=worker.OUT
        try:
            worker.OUT=io.StringIO()
            with tempfile.TemporaryDirectory() as temp,patch('emap_link.ReliableLink'),patch('pygarmin.garmin.Garmin',return_value=gps):
                worker.serial_action(action,{'port':'/dev/cu.test'},Path(temp))
            result=json.loads(worker.OUT.getvalue())
        finally:worker.OUT=previous
        return gps,result
    def test_identification_does_not_read_location(self):
        gps,result=self.run_action('probe')
        gps.get_position.assert_not_called()
        self.assertEqual(result['event'],'device')
    def test_explicit_location_action_is_labeled_last_known(self):
        gps,result=self.run_action('location')
        gps.get_position.assert_called_once()
        self.assertEqual(result['event'],'position')
        self.assertTrue(result['lastKnown'])
        self.assertEqual(result['latitude'],52.37)
        self.assertEqual(result['longitude'],4.9)
