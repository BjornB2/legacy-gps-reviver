import tempfile
from pathlib import Path
import threading
import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from urllib.error import HTTPError
from unittest.mock import Mock
from download_queue import DownloadQueue, ServerBusyError, retry_after_seconds

class Clock:
    def __init__(self):self.now=1_000.0
    def __call__(self):return self.now
    def sleep(self,seconds):self.now+=seconds

class QueueTests(unittest.TestCase):
    def queue(self,directory,clock,**kwargs):
        return DownloadQueue('https://example.test/api/interpreter',directory=directory,clock=clock,sleep=clock.sleep,**kwargs)

    def test_429_waits_for_retry_after_then_succeeds(self):
        with tempfile.TemporaryDirectory() as temp:
            clock=Clock();calls=[];notices=[]
            def operation():
                calls.append(clock())
                if len(calls)==1:raise HTTPError('https://example.test',429,'Busy',{'Retry-After':'25'},None)
                return 'complete'
            queue=self.queue(temp,clock,notify=notices.append)
            self.assertEqual(queue.run(operation),'complete')
            self.assertGreaterEqual(calls[1]-calls[0],25)
            self.assertTrue(any('HTTP 429' in n for n in notices))

    def test_retry_after_accepts_http_dates_and_rejects_bad_values(self):
        self.assertEqual(retry_after_seconds('Thu, 01 Jan 1970 00:17:10 GMT',1_000),30)
        self.assertIsNone(retry_after_seconds('NaN',1_000))
        self.assertIsNone(retry_after_seconds('not a date',1_000))

    def test_fallback_backoff_is_bounded_and_survives_worker_restart(self):
        with tempfile.TemporaryDirectory() as temp:
            clock=Clock();calls=[]
            def operation():
                calls.append(clock());raise HTTPError('https://example.test',429,'Busy',{},None)
            queue=self.queue(temp,clock)
            with self.assertRaises(ServerBusyError):queue.run(operation)
            self.assertEqual(calls,[1_000,1_060,1_180])
            again=self.queue(temp,clock)
            self.assertEqual(again.read(),1_420)
            resumed=[];again.run(lambda:resumed.append(clock()))
            self.assertEqual(resumed,[1_420])

    def test_long_retry_after_pauses_without_ignoring_server_delay(self):
        with tempfile.TemporaryDirectory() as temp:
            clock=Clock();operation=Mock(side_effect=HTTPError('https://example.test',429,'Busy',{'Retry-After':'1800'},None))
            queue=self.queue(temp,clock)
            with self.assertRaisesRegex(ServerBusyError,'langere wachttijd'):queue.run(operation)
            self.assertEqual(operation.call_count,1)
            self.assertEqual(queue.read(),2_800)

    def test_host_queue_shared_between_paths_serializes_downloads(self):
        with tempfile.TemporaryDirectory() as temp:
            active=0;maximum=0;guard=threading.Lock();records=[]
            def operation():
                nonlocal active,maximum
                with guard:active+=1;maximum=max(maximum,active);records.append(time.time())
                time.sleep(.03)
                with guard:active-=1
            first=DownloadQueue('https://example.test/api/interpreter',directory=temp,min_interval=.01)
            second=DownloadQueue('https://example.test/other',directory=temp,min_interval=.01)
            with ThreadPoolExecutor(max_workers=2) as pool:
                futures=[pool.submit(q.run,operation) for q in (first,second)]
                for future in futures:future.result()
            self.assertEqual(maximum,1)
            self.assertGreaterEqual(records[1]-records[0],.04)

    def test_cancellation_keeps_cooldown(self):
        with tempfile.TemporaryDirectory() as temp:
            clock=Clock();queue=self.queue(temp,clock)
            with self.assertRaises(KeyboardInterrupt):queue.run(Mock(side_effect=KeyboardInterrupt))
            self.assertGreater(queue.read(),clock())

    def test_other_http_errors_not_retried(self):
        with tempfile.TemporaryDirectory() as temp:
            clock=Clock();queue=self.queue(temp,clock)
            operation=Mock(side_effect=HTTPError('https://example.test',400,'Bad request',{},None))
            with self.assertRaises(HTTPError):queue.run(operation)
            operation.assert_called_once()

    def test_mid_tile_429_resumes_without_redownloading_completed_tiles(self):
        from geometry import selection
        from worker import download
        from unittest.mock import patch
        with tempfile.TemporaryDirectory() as temp:
            clock=Clock();root=Path(temp);calls=[];notices=[]
            def fetch(url,path,body=None):
                calls.append((path,clock()))
                if len(calls)==2:raise HTTPError(url,429,'Busy',{'Retry-After':'40'},None)
                path.write_text('<osm><node id="1" lon="4" lat="52"/></osm>')
            def queue(endpoint,notify):
                return DownloadQueue(endpoint,notify=notify,directory=root/'rate',clock=clock,sleep=clock.sleep)
            region=selection({'geometry':[[4,52],[4.2,52],[4.2,52.2],[4,52.2]]})
            with patch('worker.DownloadQueue',side_effect=queue),patch('worker.fetch_url',side_effect=fetch),patch('worker.emit',side_effect=lambda *a,**kw:notices.append(kw)):
                result,meta=download({'detail':'full','categories':['roads']},region,root)
                self.assertTrue(result.exists())
                self.assertEqual(len([p for p,t in calls if p==calls[0][0]]),1)
                self.assertEqual(calls[1][0],calls[2][0])
                self.assertGreaterEqual(calls[2][1]-calls[1][1],40)
                cached_count=len(calls)
                download({'detail':'full','categories':['roads']},region,root)
                self.assertEqual(len(calls),cached_count)
                self.assertTrue(any('HTTP 429' in item.get('message','') for item in notices))

    def test_exhausted_429_never_falls_back_to_another_provider(self):
        from geometry import selection
        from worker import download
        from unittest.mock import patch
        with tempfile.TemporaryDirectory() as temp:
            region=selection({'geometry':[[4,52],[4.001,52],[4.001,52.001],[4,52.001]]})
            with patch('worker.fetch_overpass',side_effect=ServerBusyError('HTTP 429')),patch('worker.fetch_url') as fallback,patch('worker.emit'):
                with self.assertRaises(ServerBusyError):download({'detail':'full','categories':['roads']},region,Path(temp))
                fallback.assert_not_called()

    def test_spacing_and_real_server_delay_have_distinct_status_text(self):
        with tempfile.TemporaryDirectory() as temp:
            clock=Clock();notices=[];queue=self.queue(temp,clock,notify=notices.append)
            queue.run(lambda:None);queue.run(lambda:None)
            self.assertTrue(any('Rustpauze tussen kaartdelen' in n for n in notices))
            self.assertFalse(any('HTTP 429' in n for n in notices))
