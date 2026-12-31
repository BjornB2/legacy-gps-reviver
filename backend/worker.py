#!/usr/bin/env python3
"""One-command JSON-lines worker. No shell evaluation and no background server.
SPDX-License-Identifier: GPL-2.0-or-later
"""
import argparse
import contextlib
from datetime import datetime, timezone
import fcntl
import hashlib
import io
import json
import math
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import time
import traceback
import urllib.request
import urllib.parse
import uuid
import xml.etree.ElementTree as ET
from geometry import selection, area_km2, world_parts, clip_osm
from styles import make_style, STYLE_VERSION
from sources import overpass_query, source_tiles, merge_osm
from download_queue import DownloadQueue, ServerBusyError
from runtime_paths import bundled_tool

OUT = sys.stdout
HERE = Path(__file__).resolve().parent
CAPACITY = 8_388_608

def emit(kind, **values):
    OUT.write(json.dumps({'event':kind, **values}, ensure_ascii=False)+'\n'); OUT.flush()

def save(path, values, compact=False):
    path = Path(path); path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix+'.tmp')
    tmp.write_text(json.dumps(values, indent=None if compact else 2, ensure_ascii=False)); tmp.replace(path)

def now(): return datetime.now(timezone.utc).isoformat()

class LogStream(io.TextIOBase):
    def __init__(self): self.buffer = ''
    def write(self, text):
        self.buffer += text
        while '\n' in self.buffer:
            line, self.buffer = self.buffer.split('\n',1)
            if line.strip():
                m = re.search(r'Herstellen: (\d+)/(\d+)', line)
                emit('progress', message=line, fraction=int(m[1])/int(m[2]) if m else None)
        return len(text)
    def flush(self): pass

def require_snapshot(path):
    from emap_maps import load_snapshot
    return load_snapshot(path)

def item(path):
    path = Path(path)
    manifest = json.loads((path/'manifest.json').read_text())
    metadata = json.loads((path/'card.json').read_text()) if (path/'card.json').exists() else {}
    result = {**metadata, 'id':path.name, 'path':str(path),
              'size':manifest.get('image_size',0), 'complete':manifest.get('complete',False),
              'created':metadata.get('created', manifest.get('created','')),
              'name':metadata.get('name',path.name), 'origin':manifest.get('origin','device_backup'),
              'state':'built' if manifest.get('complete') else 'incomplete'}
    restore = path/'restore-result.json'
    verify = path/'verify-result.json'
    if restore.exists(): result['state'] = json.loads(restore.read_text()).get('state','built')
    restarted=path/'restart-result.json'
    if restore.exists() and restarted.exists():
        writing=json.loads(restore.read_text());read=json.loads(restarted.read_text())
        if writing.get('state')=='written_restart_required' and read.get('readAt','')>writing.get('started',''):
            result['state']='uploaded'
    if verify.exists():
        verification=json.loads(verify.read_text())
        writing=json.loads(restore.read_text()) if restore.exists() else {}
        if verification.get('verified','') > writing.get('started',''):
            result['state'] = verification.get('state', result['state'])
    return result

def history(root):
    records = []
    for path in (root/'history').glob('*/manifest.json'):
        try:
            metadata=path.parent/'card.json'
            if metadata.is_file() and json.loads(metadata.read_text()).get('additionPreparation') and not (path.parent/'restore-result.json').exists():
                continue
            records.append(item(path.parent))
        except (ValueError, OSError):
            records.append({'id':path.parent.name, 'path':str(path.parent), 'name':path.parent.name,
                            'size':0,'complete':False,'created':'','origin':'unknown','state':'damaged'})
    return sorted(records, key=lambda x:x['created'], reverse=True)

def safe_snapshot(root, ident):
    if not re.fullmatch(r'[A-Za-z0-9._-]+', ident) or ident in ('.','..'):
        raise ValueError('Ongeldige kaartversie.')
    path = root/'history'/ident
    if path.resolve().parent != (root/'history').resolve():
        raise ValueError('Kaartversie staat buiten de geschiedenis.')
    return path

def new_snapshot(root):
    return root/'history'/(datetime.now().strftime('%Y%m%d-%H%M%S')+'-'+uuid.uuid4().hex[:8])

def fetch_url(url, destination, body=None):
    req = urllib.request.Request(url, data=body,
        headers={'User-Agent':'LegacyGPSReviver/0.1 (personal open-source map builder)',
                 'Content-Type':'application/x-www-form-urlencoded'})
    tmp = destination.with_suffix('.partial')
    try:
        with urllib.request.urlopen(req, timeout=150) as response, tmp.open('wb') as out:
            size=0
            while chunk := response.read(1024*1024):
                size += len(chunk)
                if size > 160*1024*1024: raise ValueError('Brondata te groot. Kies een kleiner gebied of lokaal extract.')
                out.write(chunk)
        # Strip unused metadata/tags while validating with bounded memory.
        # Full way/member references remain intact for exact clipping later.
        normalized=destination.with_suffix('.normalized.partial')
        keep={'name','ref','highway','waterway','natural','building','landuse','leisure','amenity',
              'place','route','shop','railway','mooring','lock','bridge','seamark:type','seamark:name','area','type'}
        try:
            with normalized.open('wb') as out:
                out.write(b'<?xml version="1.0" encoding="utf-8"?><osm version="0.6" generator="LegacyGPSReviver">\n')
                valid=False
                for event,element in ET.iterparse(tmp,events=('start','end')):
                    if event=='start' and not valid:
                        if element.tag!='osm':raise ValueError('De kaartbron gaf geen geldig OSM-bestand terug.')
                        root=element;valid=True
                    if event=='end' and element.tag=='remark':
                        reason=' '.join((element.text or '').split())[:600]
                        raise ValueError('De kaartbron kon de aanvraag niet afronden: '+reason)
                    if event=='end' and element.tag in ('node','way','relation'):
                        element.attrib={k:v for k,v in element.attrib.items() if k in ('id','lon','lat','version')}
                        for child in list(element):
                            if child.tag=='tag' and child.get('k') not in keep:element.remove(child)
                        out.write(ET.tostring(element,encoding='utf-8'));out.write(b'\n')
                        element.clear();root.clear()
                if not valid:raise ValueError('De kaartbron gaf geen OSM-data terug.')
                out.write(b'</osm>')
            normalized.replace(tmp)
        finally:
            normalized.unlink(missing_ok=True)
        tmp.replace(destination)
    finally:
        tmp.unlink(missing_ok=True)

def fetch_overpass(endpoint,path,body):
    queue=DownloadQueue(endpoint,notify=lambda text:emit('progress',message=text))
    return queue.run(lambda:fetch_url(endpoint,path,body))

def download(config, region, root, _single=False):
    local = config.get('sourceFile','').strip()
    if local.lower().endswith('.pbf') or (not local and config.get('sourceMode','overpass')=='extract'):
        from extracts import prepare
        return prepare(config,region,root,lambda text,fraction:emit('progress',message=text,fraction=fraction))
    if local:
        path=Path(local)
        if path.suffix.lower() not in ('.osm','.xml'):
            raise ValueError('Kies een OSM XML-bestand (.osm of .xml); PBF eerst met osmium converteren.')
        if path.stat().st_size>256*1024*1024:
            raise ValueError('Dit lokale extract is groter dan 256 MB. Knip eerst een kleiner regionaal extract met osmium.')
        return path, {'provider':'local_osm','filename':path.name,'imported':now(),
                      'file_modified':datetime.fromtimestamp(path.stat().st_mtime, timezone.utc).isoformat()}
    if area_km2(region) > 2500:
        raise ValueError('Online selectie maximaal 2.500 km². Kies een kleiner gebied of importeer een OSM-extract.')
    endpoint = config.get('endpoint') or 'https://overpass-api.de/api/interpreter'
    parsed = urllib.parse.urlparse(endpoint)
    if parsed.scheme != 'https' and not (parsed.scheme == 'http' and parsed.hostname in ('localhost','127.0.0.1')):
        raise ValueError('Gebruik een HTTPS Overpass-adres of een lokale server.')
    cache=root/'cache'; cache.mkdir(parents=True,exist_ok=True)
    tiles=[region] if _single else source_tiles(region)
    if len(tiles)>1:
        key=hashlib.sha256(('tiled-v1'+endpoint+''.join(overpass_query(config,tile) for tile in tiles)).encode()).hexdigest()
        combined=cache/(key+'.osm')
        if config.get('refresh') or not combined.exists():
            tile_config=config
            refresh_state=cache/(key+'.refresh.json')
            if config.get('refresh'):
                try:state=json.loads(refresh_state.read_text())
                except (OSError,ValueError):state={}
                if state.get('complete',True):
                    state={'started':time.time(),'complete':False};save(refresh_state,state)
                tile_config={**config,'_refresh_since':state['started']}
            paths=[]
            for index,tile in enumerate(tiles):
                emit('progress',message=f'Kaartdata ophalen: deel {index+1} van {len(tiles)}…',fraction=.08+.2*index/len(tiles))
                path,_=download(tile_config,tile,root,_single=True);paths.append(path)
            emit('progress',message='Gedownloade kaartdelen samenvoegen…',fraction=.29)
            merge_osm(paths,combined)
            if config.get('refresh'):save(refresh_state,{'started':state['started'],'complete':True})
        return combined,{'provider':'OpenStreetMap / Overpass','endpoint':endpoint,'tiles':len(tiles),
                         'query_sha256':key,'fetched':datetime.fromtimestamp(combined.stat().st_mtime,timezone.utc).isoformat(),
                         'attribution':'© OpenStreetMap contributors','license':'ODbL-1.0'}
    query=overpass_query(config,region)
    digest=hashlib.sha256((endpoint+query).encode()).hexdigest()
    path=cache/(digest+'.osm')
    metadata=cache/(digest+'.json')
    provider='OpenStreetMap / Overpass';actual_endpoint=endpoint
    already_refreshed=path.exists() and config.get('_refresh_since') is not None and path.stat().st_mtime>=config['_refresh_since']
    if (config.get('refresh') and not already_refreshed) or not path.exists():
        if not _single:emit('progress', message='OpenStreetMap-data ophalen…',fraction=0.08)
        try:
            fetch_overpass(endpoint, path, urllib.parse.urlencode({'data':query}).encode())
        except ServerBusyError:
            raise
        except Exception as exc:
            # The main OSM API is a bounded, personal-use fallback for small
            # selections only, never a world-extract scraper.
            parts=list(world_parts(region))
            if len(parts)!=1 or area_km2(region)>40:
                raise ValueError(f'Online bron niet beschikbaar: {exc}. Kies een lokaal OSM-extract of andere Overpass-server.') from exc
            w,s,e,n=parts[0].bounds
            if (e-w)*(n-s)>.01: raise
            emit('progress',message='Overpass niet bereikbaar; klein gebied via OSM API ophalen…',fraction=.1)
            fetch_url(f'https://api.openstreetmap.org/api/0.6/map?bbox={w},{s},{e},{n}',path)
            provider='OpenStreetMap API';actual_endpoint='https://api.openstreetmap.org/api/0.6/map'
        save(metadata,{'provider':provider,'endpoint':actual_endpoint})
    if metadata.exists():
        saved=json.loads(metadata.read_text());provider=saved['provider'];actual_endpoint=saved['endpoint']
    return path, {'provider':provider,'endpoint':actual_endpoint,
                  'query_sha256':digest,'fetched':datetime.fromtimestamp(path.stat().st_mtime, timezone.utc).isoformat(),
                  'attribution':'© OpenStreetMap contributors','license':'ODbL-1.0'}

def locate_java(config):
    values=[bundled_tool('java', HERE.parent), config.get('java',''), os.environ.get('JAVA_BIN',''),
            '/opt/homebrew/opt/openjdk@17/bin/java','/usr/local/opt/openjdk@17/bin/java',shutil.which('java')]
    for value in values:
        if value and Path(value).is_file(): return value
    raise ValueError('Java 17 ontbreekt. Installeer openjdk@17 volgens de README.')

def build(config, root):
    config={**config,'styleVersion':STYLE_VERSION}
    region=selection(config)
    name=config.get('name','').strip()
    if not name or len(name)>80: raise ValueError('Geef de kaart een naam van maximaal 80 tekens.')
    source,provenance=download(config,region,root)
    path=new_snapshot(root); work=path/'build';work.mkdir(parents=True)
    save(path/'card.json',{'name':name,'created':now(),'config':config,'provenance':provenance,
                         'areaKm2':area_km2(region)})
    emit('progress',message='Kaartdata op de gekozen vorm knippen…',fraction=.3)
    stats=clip_osm(source,work/'clipped.osm',region)
    max_res=make_style(work/'style',config)
    compiler=Path(config.get('compiler','') or HERE.parent/'tools'/'mkgmap'/'mkgmap.jar')
    if not compiler.is_file(): raise ValueError('Kaartcompiler ontbreekt. Voer scripts/setup.sh uit.')
    tile=63000000+int(uuid.uuid4().hex[:6],16)%999999
    java=locate_java(config)
    license_text='© OpenStreetMap contributors, ODbL 1.0\nhttps://www.openstreetmap.org/copyright\n'
    (path/'MAP-LICENSE.txt').write_text(license_text)
    levels=f'0:{max_res},1:{max_res-2},2:{max_res-4},3:{max_res-6}'
    command=[java,'-Xmx1G','-jar',str(compiler),'--output-dir='+str(work),
             '--style-file='+str(work/'style'),'--mapname='+str(tile),'--family-id=6324',
             '--product-id=1','--description='+name[:50],'--family-name=GPS Reviver',
             '--series-name='+name[:50],'--latin1','--add-pois-to-areas','--add-pois-to-lines=mid',
             '--levels='+levels,'--copyright-message=OpenStreetMap contributors, ODbL',
             '--license-file='+str(path/'MAP-LICENSE.txt'),'--gmapsupp',str(work/'clipped.osm')]
    emit('progress',message='Garmin-vectorbestand bouwen…',fraction=.55)
    # No shell; names and paths remain literal arguments.
    with (work/'compiler.log').open('w') as log:
        result=subprocess.run(command,stdout=log,stderr=subprocess.STDOUT,timeout=240)
    image=work/'gmapsupp.img'
    if result.returncode or not image.exists():
        detail=(work/'compiler.log').read_text()[-2500:]
        raise ValueError('Kaart bouwen mislukt. '+detail)
    if image.stat().st_size>CAPACITY:
        size=f'{image.stat().st_size/1_000_000:.2f}'.replace('.',',')
        capacity=f'{CAPACITY/1_000_000:.2f}'.replace('.',',')
        raise ValueError(f'De gebouwde kaart is {size} MB; de datakaart heeft {capacity} MB. Kies een kleiner gebied, minder detail of zet Gebouwen uit.')
    emit('progress',message='Kaartvoorbeeld voorbereiden…',fraction=.9)
    from preview import make_preview
    save(path/'preview.json',make_preview(work/'clipped.osm',work/'style',config),compact=True)
    from emap_maps import import_image
    with contextlib.redirect_stdout(LogStream()): import_image(image,path)
    meta=json.loads((path/'card.json').read_text());meta['stats']=stats
    # Source geometry and settings stay reproducible in the snapshot; source
    # files are user data and never go into the public source repository.
    save(path/'card.json',meta)
    emit('result',item=item(path))

@contextlib.contextmanager
def serial_lock(root):
    root.mkdir(parents=True,exist_ok=True)
    with (root/'serial.lock').open('a') as lock:
        try: fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        except BlockingIOError: raise ValueError('Een andere overdracht is bezig. Wacht tot die klaar is.')
        yield

def serial_action(action, config, root):
    import emap_maps as maps
    port=config.get('port','')
    if not port.startswith('/dev/cu.'):
        raise ValueError('Kies een seriële poort (/dev/cu.…).')
    path=(safe_snapshot(root,config['preparedID']) if action in ('add-map','write-set') and config.get('preparedID') else safe_snapshot(root,config['id']) if action in ('restore','verify') else None if action in ('device-maps','load-set') else new_snapshot(root))
    if action=='restore': require_snapshot(path)
    incoming=safe_snapshot(root,config['id']) if action=='prepare-add-map' or (action=='add-map' and not config.get('preparedID')) else None
    if incoming is not None:
        require_snapshot(incoming)
        from device_maps import valid_map_name
        valid_map_name(config.get('newName',''))
    with serial_lock(root), contextlib.redirect_stdout(LogStream()):
        if action in ('probe','location'):
            from emap_link import ReliableLink
            from pygarmin.garmin import Garmin
            phys=ReliableLink(port);phys.packet_pause=.025
            try:
                phys.synchronize();gps=Garmin(phys)
                supported=gps.product_id==111
                if action=='location':
                    if not supported:raise ValueError('Positie uitlezen is voor dit model nog niet getest.')
                    pos=gps.get_position().as_degrees()
                    if not all(math.isfinite(v) for v in (pos.lat,pos.lon)) or abs(pos.lat)>90 or abs(pos.lon)>180:
                        raise ValueError('De GPS meldt geen geldige positie.')
                    emit('position',latitude=pos.lat,longitude=pos.lon,lastKnown=True)
                    return
                props=gps.get_memory_properties() if supported else None
                emit('device',name=gps.product_description,productID=gps.product_id,
                     supported=supported,capacity=props.mem_size if props else 0,
                     message='Kaartupload, backup en herstel getest' if supported else 'Model herkend; kaartschrijven nog niet ondersteund')
            finally: phys.close()
            return
        card=maps.Card(port,int(config.get('baud',115200)))
        try:
            if action=='write-set':
                from device_maps import write_set
                write_set(card,path,root)
            elif action=='load-set':
                from device_maps import inventory,matching_snapshot
                value,directory,_=inventory(card,root)
                emit('deviceMaps',**value)
                baseline=matching_snapshot(root,directory)
                if baseline is None:
                    baseline=new_snapshot(root)
                    save(baseline/'card.json',{'name':'Ingeladen kaartset','created':now()})
                    emit('progress',message='Bestaande kaarten lokaal bewaren…',fraction=None)
                    maps.backup(card,baseline)
                emit('deviceMaps',**value,snapshotID=baseline.name)
            elif action=='device-maps':
                from device_maps import inventory
                value,directory,_=inventory(card,root)
                if config.get('writtenID'):
                    from device_maps import record_restart
                    record_restart(safe_snapshot(root,config['writtenID']),directory)
                emit('deviceMaps',**value)
            elif action in ('add-map','prepare-add-map'):
                from device_maps import prepare_add,check_prepared_add
                if action in ('add-map','write-set') and config.get('preparedID'):
                    prepared=check_prepared_add(card,root,path,config.get('indexHash'))
                else:
                    prepared=prepare_add(card,root,incoming,config.get('newName',''),config.get('indexHash'),path,locate_java(config),HERE.parent/'tools/mkgmap/mkgmap.jar')
                emit('additionPreview',**prepared)
                if action=='add-map':maps.restore(card,path)
            elif action=='remove-map':
                from device_maps import prepare_remove
                marker=prepare_remove(card,root,config.get('mapIDs') or config.get('mapID',''),config.get('indexHash',''),path,locate_java(config),HERE.parent/'tools/mkgmap/mkgmap.jar')
                maps.restore(card,path)
                if marker is not None:save(root/'empty-card.json',marker)
            elif action=='backup':
                save(path/'card.json',{'name':config.get('name') or 'Backup van eMap','created':now()})
                maps.backup(card,path)
            elif action=='restore': maps.restore(card,path)
            elif action=='verify':
                try: maps.verify(card,path)
                except Exception as exc:
                    save(path/'verify-result.json',{'verified':now(),'state':'verification_failed','error':str(exc)})
                    raise
        except BaseException:
            try:card.close()
            except Exception as cleanup_error:print('Verbinding afsluiten na fout:',cleanup_error,flush=True)
            raise
        else:card.close()
    if path is not None and action!='prepare-add-map':emit('result',item=item(path))

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('action',choices=['list','ports','build','import','import-backup','probe','location','backup','restore','verify','device-maps','remove-map','add-map','prepare-add-map','assemble-set','write-set','load-set','doctor'])
    parser.add_argument('--root',required=True,type=Path)
    parser.add_argument('--config',type=Path)
    args=parser.parse_args();root=args.root.expanduser().resolve()
    root.mkdir(parents=True,exist_ok=True)
    config=json.loads(args.config.read_text()) if args.config else {}
    if args.action == 'build':
        def cancel(signum, frame):
            raise RuntimeError('Kaartbouw geannuleerd. Er is niets naar de GPS geschreven.')
        signal.signal(signal.SIGTERM, cancel)
    elif args.action in ('probe','location','device-maps','prepare-add-map','backup','verify','load-set','assemble-set'):
        def cancel_read(signum,frame):
            raise RuntimeError('Bewerking geannuleerd. Er is niets naar de GPS geschreven.')
        signal.signal(signal.SIGTERM,cancel_read)
    if args.action=='list': emit('history',items=history(root))
    elif args.action=='ports':
        from serial.tools.list_ports import comports
        emit('ports',ports=[p.device for p in comports() if p.device.startswith('/dev/cu.')])
    elif args.action=='doctor':
        emit('doctor',python=sys.version,java=locate_java(config),
             compiler=(HERE.parent/'tools/mkgmap/mkgmap.jar').is_file(),
             transport='eMap (product 111)',version='0.1.0')
    elif args.action=='build': build(config,root)
    elif args.action=='assemble-set':
        from device_maps import assemble_set
        path=new_snapshot(root)
        baseline=safe_snapshot(root,config['baselineID']) if config.get('baselineID') else None
        value=assemble_set(root,config.get('entries',[]),baseline,path,locate_java(config),HERE.parent/'tools/mkgmap/mkgmap.jar')
        metadata=json.loads((path/'card.json').read_text())
        metadata['baselineID']=config.get('baselineID')
        metadata['baselineIndexHash']=config.get('baselineIndexHash')
        save(path/'card.json',metadata)
        emit('setPreview',**value)
        emit('result',item=item(path))
    elif args.action=='import':
        from emap_maps import import_image
        source=Path(config['image'])
        if source.stat().st_size>CAPACITY: raise ValueError('IMG is groter dan de eMap-datakaart.')
        path=new_snapshot(root)
        with contextlib.redirect_stdout(LogStream()): import_image(source,path)
        save(path/'card.json',{'name':config.get('name') or source.stem,'created':now()})
        emit('result',item=item(path))
    elif args.action=='import-backup':
        from emap_maps import atomic
        source=Path(config['directory'])
        manifest,image,files=require_snapshot(source)
        if len(image)>CAPACITY: raise ValueError('Backup is groter dan de ondersteunde datakaart.')
        path=new_snapshot(root)
        for name,data in files.items(): atomic(path/'files'/name,data)
        atomic(path/'restore.img',image)
        save(path/'manifest.json',manifest)
        if (source/'directory.bin').is_file(): atomic(path/'directory.bin',(source/'directory.bin').read_bytes())
        for name in ['restore-result.json','verify-result.json']:
            if (source/name).is_file(): save(path/name,json.loads((source/name).read_text()))
        metadata=json.loads((source/'card.json').read_text()) if (source/'card.json').is_file() else {}
        save(path/'card.json',{**metadata,'name':config.get('name') or metadata.get('name') or source.name,'imported':now()})
        emit('result',item=item(path))
    else: serial_action(args.action,config,root)

if __name__=='__main__':
    try: main()
    except Exception as exc:
        detail=str(exc);message=detail
        serial_command=len(sys.argv)>1 and sys.argv[1] in ('probe','location','backup','restore','verify','device-maps','remove-map','add-map','prepare-add-map')
        if serial_command and getattr(exc,'transfer_phase',None):
            message=detail
        elif serial_command and 'timed out' in detail.lower():
            message='Geen antwoord van de GPS. Zet hem aan, kies de juiste poort en controleer of de interface op GARMIN staat.'
        elif isinstance(exc,subprocess.TimeoutExpired):
            message='Kaartbouwen duurde te lang. Kies een kleiner gebied of minder detail en probeer opnieuw.'
        elif 'resource busy' in detail.lower():
            message='De seriële poort is bezet. Sluit andere GPS-software en probeer opnieuw.'
        emit('error',message=message,detail=detail)
        if os.environ.get('REVIVER_DEBUG'): traceback.print_exc(file=sys.stderr)
        sys.exit(1)
