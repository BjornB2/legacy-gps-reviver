"""One persistent, polite download queue per host, shared by worker processes.
SPDX-License-Identifier: GPL-2.0-or-later
"""
from email.utils import parsedate_to_datetime
import fcntl
import hashlib
import json
import math
import os
from pathlib import Path
import time
from urllib.error import HTTPError
from urllib.parse import urlparse


class ServerBusyError(ValueError):
    """Temporary server refusal; never trigger a different-provider fallback."""


def retry_after_seconds(value, now):
    if not value:return None
    try:
        seconds=float(value)
    except (ValueError,TypeError):
        try:seconds=parsedate_to_datetime(value).timestamp()-now
        except (ValueError,TypeError,OverflowError):return None
    return max(0,seconds) if math.isfinite(seconds) else None


class DownloadQueue:
    def __init__(self,endpoint,notify=None,*,directory=None,clock=None,sleep=None,
                 min_interval=15,max_attempts=3,max_wait=300):
        self.clock=clock or time.time;self.sleep=sleep or time.sleep
        self.notify=notify or (lambda text:None)
        self.min_interval=min_interval;self.max_attempts=max_attempts;self.max_wait=max_wait
        default=Path.home()/'Library/Caches/LegacyGPSReviver/download-queue'
        self.directory=Path(directory or os.environ.get('REVIVER_RATE_DIR',default))
        self.directory.mkdir(parents=True,exist_ok=True)
        # Shared across paths, app instances and independent CLI/test stores.
        key=hashlib.sha256((urlparse(endpoint).hostname or endpoint).lower().encode()).hexdigest()
        self.state_path=self.directory/(key+'.json');self.lock_path=self.directory/(key+'.lock')

    def read_state(self):
        try:
            state=json.loads(self.state_path.read_text())
            if not isinstance(state,dict):return {}
            value=float(state.get('next_request_at',0))
            return state if math.isfinite(value) else {}
        except (OSError,ValueError,TypeError):return {}

    def read(self):
        return float(self.read_state().get("next_request_at",0))

    def write(self,when,reason="spacing",code=None):
        tmp=self.state_path.with_suffix('.partial')
        tmp.write_text(json.dumps({'next_request_at':when,'reason':reason,'http_code':code}));tmp.replace(self.state_path)

    def wait(self,until,reason="legacy",code=None):
        remaining=until-self.clock()
        if remaining>self.max_wait:
            raise ServerBusyError(f'De kaartserver vraagt een langere wachttijd ({math.ceil(remaining/60)} minuten). Gedownloade delen zijn bewaard. Probeer daarna opnieuw.')
        last_notice=-math.inf
        while self.clock()<until:
            now=self.clock()
            if now-last_notice>=5:
                label=(f'Kaartserver tijdelijk bezet (HTTP {code})' if reason=='server' else 'Rustpauze tussen kaartdelen' if reason=='spacing' else 'Bewaarde downloadpauze')
                self.notify(f'{label}: nog {math.ceil(until-now)} seconden.')
                last_notice=now
            self.sleep(min(1,max(0,until-now)))

    def run(self,operation):
        with self.lock_path.open('a') as lock:
            last_notice=-math.inf
            while True:
                try:fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB);break
                except BlockingIOError:
                    now=self.clock()
                    if now-last_notice>=5:
                        self.notify('Een andere kaartdownload is bezig; deze aanvraag staat in de wachtrij.')
                        last_notice=now
                    self.sleep(.25)
            try:
                for attempt in range(self.max_attempts):
                    state=self.read_state()
                    self.wait(float(state.get("next_request_at",0)),state.get("reason","legacy"),state.get("http_code"))
                    self.notify('Kaartserver benaderen…')
                    started=self.clock()
                    try:
                        result=operation()
                    except HTTPError as exc:
                        if exc.code not in (429,503,504):
                            self.write(self.clock()+self.min_interval);exc.close();raise
                        retry=retry_after_seconds(exc.headers.get('Retry-After') if exc.headers else None,self.clock())
                        delay=max(self.min_interval,retry if retry is not None else 60*2**attempt)
                        self.write(self.clock()+delay,"server",exc.code)
                        exc.close()
                        if attempt+1==self.max_attempts:
                            raise ServerBusyError(f'De kaartserver blijft tijdelijk bezet (HTTP {exc.code}). Wacht minstens {math.ceil(delay)} seconden en klik opnieuw op Bouw kaart; de gedownloade delen worden hergebruikt.') from exc
                        self.notify(f'Kaartserver tijdelijk bezet (HTTP {exc.code}); automatisch verder na de wachttijd.')
                    except BaseException:
                        # Cancellation/failure must not reset the shared cooldown.
                        previous=self.read_state()
                        self.write(max(self.read(),self.clock()+self.min_interval),previous.get("reason","spacing"),previous.get("http_code"));raise
                    else:
                        duration=max(0,self.clock()-started)
                        self.write(self.clock()+max(self.min_interval,duration))
                        return result
            finally:
                fcntl.flock(lock,fcntl.LOCK_UN)
