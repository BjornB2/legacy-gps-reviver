"""Cached international PBF datasets, processed locally with Osmium.
SPDX-License-Identifier: GPL-2.0-or-later
"""
from datetime import datetime,timezone
import hashlib
import fcntl
import json
import os
from pathlib import Path
import shutil
import subprocess
import time
import urllib.request
from urllib.parse import urlparse
from shapely.geometry import shape,box
from shapely.ops import unary_union
from geometry import world_parts
from sources import merge_osm
from runtime_paths import bundled_tool

INDEX_URL='https://download.geofabrik.de/index-v1.json'
TAG_FILTERS={
 'roads':['w/highway'],'paths':['w/highway'],
 'water':['nwr/natural=water,coastline','nwr/waterway','nwr/landuse=reservoir','nwr/route=ferry'],
 'landuse':['nwr/natural=wood,grassland','nwr/landuse=forest,grass,meadow','nwr/leisure=park'],
 'places':['nwr/place'],'buildings':['nwr/building'],
 'food':['nwr/amenity=restaurant,cafe,pub,fast_food'],'shops':['nwr/shop'],
 'transport':['nwr/railway=station,halt','nwr/amenity=parking'],
 'marinas':['nwr/leisure=marina','nwr/seamark:type=harbour'],
 'mooring':['nwr/mooring','nwr/seamark:type=mooring'],
 'bridges':['nwr/bridge','nwr/waterway=lock_gate','nwr/lock=yes','nwr/seamark:type=bridge'],
 'seamarks':['nwr/seamark:type']}


def osmium_path(config):
    for value in (bundled_tool('osmium'),config.get('osmium'),os.environ.get('OSMIUM_BIN'),shutil.which('osmium'),
                  '/opt/homebrew/bin/osmium','/usr/local/bin/osmium'):
        if value and Path(value).is_file():return str(value)
    raise ValueError('Lokale kaartverwerking ontbreekt. Installeer osmium-tool volgens de README.')


def run_tool(tool,args):
    result=subprocess.run([tool,*args,'--no-progress'],stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=600)
    if result.returncode:raise ValueError('Lokaal extract verwerken mislukt: '+result.stderr.decode(errors='replace')[-1600:])
    return result.stdout


def trusted_url(url):
    parsed=urlparse(url)
    if parsed.scheme!='https' or parsed.hostname!='download.geofabrik.de' or parsed.username:
        raise ValueError('De regiocatalogus bevat een ongeldig downloadadres.')
    return url


def choose_regions(index,region):
    area=unary_union(list(world_parts(region)))
    records=[]
    for feature in index.get('features',[]):
        prop=feature.get('properties',{});url=prop.get('urls',{}).get('pbf')
        if not url:continue
        geom=shape(feature['geometry'])
        if not geom.is_valid:geom=geom.buffer(0)
        records.append((geom,prop))
    candidates=[record for record in records if record[0].covers(area)]
    if not candidates:raise ValueError('Geen Geofabrik-extract gevonden dat het hele gebied dekt. Kies een eigen lokaal .osm.pbf-bestand.')
    parent=min(candidates,key=lambda record:record[0].area)
    def refine(record,target,depth=0):
        geom,prop=record
        children=[r for r in records if r[1].get('parent')==prop['id'] and r[0].intersects(target) and r[0].intersection(target).area>1e-12]
        if depth<5 and 1<len(children)<=8 and unary_union([r[0] for r in children]).covers(target):
            plan=[]
            for child in children:plan+=refine(child,target.intersection(child[0]),depth+1)
            if len(plan)<=8:return plan
        return [prop]
    result=refine(parent,area)
    for prop in result:trusted_url(prop['urls']['pbf'])
    return sorted({p['id']:p for p in result}.values(),key=lambda p:p['id'])


def catalog(store,refresh=False):
    path=store/'index-v1.json'
    if refresh or not path.exists():
        with urllib.request.urlopen(INDEX_URL,timeout=60) as response:data=response.read(12*1024*1024)
        value=json.loads(data)
        if value.get('type')!='FeatureCollection':raise ValueError('Ongeldige regiocatalogus.')
        tmp=path.with_suffix('.partial');tmp.write_bytes(data);tmp.replace(path)
    return json.loads(path.read_text())


def dataset(prop,store,tool,notify,refresh=False):
    url=trusted_url(prop['urls']['pbf'])
    key=hashlib.sha256(url.encode()).hexdigest()[:20]
    path=store/(key+'.osm.pbf');meta=store/(key+'.json')
    if path.exists() and meta.exists() and not refresh:
        value=json.loads(meta.read_text())
        if path.stat().st_size==value.get('bytes'):
            notify(f'Lokaal extract hergebruiken: {prop["name"]}.',.12)
            return path,value
    partial=path.with_suffix('.pbf.partial')
    notify(f'Eenmalig regionaal extract downloaden: {prop["name"]}…',.08)
    resume=partial.with_suffix('.resume.json')
    try:state=json.loads(resume.read_text())
    except (OSError,ValueError):state={}
    offset=partial.stat().st_size if partial.exists() and state.get('validator') else 0
    headers={}
    if offset:headers={'Range':f'bytes={offset}-','If-Range':state['validator']}
    digest=hashlib.sha256();last=0
    if not (offset and offset==state.get('total')):
        request=urllib.request.Request(url,headers=headers)
        with urllib.request.urlopen(request,timeout=90) as response:
            status=getattr(response,'status',200)
            if status==206 and offset:
                content_range=response.headers.get('Content-Range','')
                if not content_range.startswith(f'bytes {offset}-'):raise ValueError('De extractserver gaf een ongeldig downloadbereik terug.')
                total=int(content_range.split('/')[-1]);mode='ab'
            else:
                offset=0;total=int(response.headers.get('Content-Length',0));mode='wb'
            if total>3_000_000_000:raise ValueError('Dit regionale extract is groter dan 3 GB. Kies een kleiner lokaal extract.')
            if total and shutil.disk_usage(store).free<total-offset+500_000_000:raise ValueError('Onvoldoende vrije opslag voor dit regionale extract.')
            state={'validator':response.headers.get('ETag') or response.headers.get('Last-Modified'),
                   'modified':response.headers.get('Last-Modified',''),'total':total}
            resume.write_text(json.dumps(state));size=offset
            with partial.open(mode) as out:
                while chunk:=response.read(1024*1024):
                    size+=len(chunk)
                    if size>3_000_000_000:raise ValueError('Regionaal extract is te groot.')
                    out.write(chunk)
                    if time.monotonic()-last>1:
                        label=f'{size/1_000_000:.0f} MB'+(f' van {total/1_000_000:.0f} MB' if total else '')
                        notify(f'{prop["name"]} downloaden: {label}…',.08+.13*size/total if total else .1)
                        last=time.monotonic()
            if total and size!=total:raise ValueError('Download van het regionale extract is onvolledig; de volgende poging hervat deze download.')
    notify(f'{prop["name"]}: gedownload extract controleren…',.22)
    try:run_tool(tool,['fileinfo',str(partial),'-F','pbf','--extended'])
    except Exception:
        partial.unlink(missing_ok=True);resume.unlink(missing_ok=True);raise
    with partial.open('rb') as file:
        while chunk:=file.read(1024*1024):digest.update(chunk)
    size=partial.stat().st_size;partial.replace(path)
    value={'provider':'Geofabrik','region':prop['id'],'name':prop['name'],'url':url,'bytes':size,
           'sha256':digest.hexdigest(),'modified':state.get('modified',''),'downloaded':datetime.now(timezone.utc).isoformat()}
    tmp=meta.with_suffix('.partial');tmp.write_text(json.dumps(value));tmp.replace(meta)
    resume.unlink(missing_ok=True)
    return path,value



def _prepare(config,region,root,notify):
    tool=osmium_path(config)
    store=Path(os.environ.get('REVIVER_EXTRACT_CACHE',root/'extracts'));store.mkdir(parents=True,exist_ok=True)
    local=config.get('sourceFile','').strip()
    if local:
        path=Path(local)
        if not path.is_file():raise ValueError('Het lokale extract bestaat niet meer.')
        datasets=[(path,{'provider':'local_pbf','filename':path.name,'bytes':path.stat().st_size,'modified':path.stat().st_mtime})]
    else:
        notify('Passend regionaal extract kiezen…',.03)
        regions=choose_regions(catalog(store,config.get('refresh',False)),region)
        datasets=[]
        for index,prop in enumerate(regions):
            def progress(text,fraction,index=index):
                done=max(0,min(1,(fraction-.08)/.14))
                notify(text,.04+.18*(index+done)/len(regions))
            datasets.append(dataset(prop,store,tool,progress,config.get('refresh',False)))
    enabled=set(config.get('categories',[]))
    if config.get('detail')!='full':enabled.discard('buildings')
    if not enabled or enabled-TAG_FILTERS.keys():raise ValueError('Kies geldige kaartinhoud.')
    filters=sorted({f for cat in enabled for f in TAG_FILTERS[cat]})
    parts=list(world_parts(region))
    stamp=json.dumps({'sources':[meta for path,meta in datasets],'bounds':[list(p.bounds) for p in parts]},sort_keys=True)
    key=hashlib.sha256(stamp.encode()).hexdigest();work=store/'selections'/key;work.mkdir(parents=True,exist_ok=True)
    final=work/(hashlib.sha256(json.dumps(filters).encode()).hexdigest()[:20]+'.osm')
    if not final.exists():
        outputs=[]
        for i,(path,meta) in enumerate(datasets):
            for j,part in enumerate(parts):
                cut=work/f'{i}-{j}.osm.pbf'
                if not cut.exists():
                    notify(f'Gebied lokaal uitsnijden uit {meta.get("name",path.name)}…',.23+.03*(i*len(parts)+j)/(len(datasets)*len(parts)))
                    w,s,e,n=part.bounds
                    bounds=f'{max(-180,w-.001)},{max(-89,s-.001)},{min(180,e+.001)},{min(89,n+.001)}'
                    tmp=cut.with_suffix('.partial.pbf')
                    try:
                        run_tool(tool,['extract',str(path),'-b',bounds,'-s','smart','-S','types=multipolygon','-o',str(tmp),'--overwrite'])
                        tmp.replace(cut)
                    finally:tmp.unlink(missing_ok=True)
                output=work/f'{i}-{j}-{final.stem}.osm';outputs.append(output)
                if not output.exists():
                    notify('Gekozen kaartinhoud lokaal filteren…',.23+.03*(i*len(parts)+j+.5)/(len(datasets)*len(parts)))
                    tmp=output.with_suffix('.partial.osm')
                    try:
                        run_tool(tool,['tags-filter',str(cut),*filters,'--remove-tags','-o',str(tmp),'--overwrite'])
                        tmp.replace(output)
                    finally:tmp.unlink(missing_ok=True)
        if len(outputs)==1:shutil.copyfile(outputs[0],final)
        else:merge_osm(outputs,final)
    notify('Lokaal kaartgebied klaar voor verwerking.',.29)
    return final,{'provider':'local_pbf' if local else 'Geofabrik / local PBF','sources':[meta for path,meta in datasets],
                  'prepared':datetime.now(timezone.utc).isoformat(),'attribution':'© OpenStreetMap contributors','license':'ODbL-1.0'}


def prepare(config,region,root,notify):
    store=Path(os.environ.get('REVIVER_EXTRACT_CACHE',root/'extracts'));store.mkdir(parents=True,exist_ok=True)
    with (store/'.prepare.lock').open('a') as lock:
        last=0
        while True:
            try:fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB);break
            except BlockingIOError:
                if time.monotonic()-last>5:
                    notify('Een lokaal extract wordt al voorbereid; deze aanvraag wacht…',.02);last=time.monotonic()
                time.sleep(.25)
        try:return _prepare(config,region,root,notify)
        finally:fcntl.flock(lock,fcntl.LOCK_UN)
