"""Live supplementary-card inventory and recoverable per-tile removal.
SPDX-License-Identifier: GPL-2.0-or-later
"""
import json
import math
from pathlib import Path
import re
import struct
import subprocess
import time
from emap_maps import index, extract, sha, save, atomic, load_snapshot, import_image, backup, stamp
EMPTY_TILE='63999999'


def mps_records(data):
    offset=0
    while offset<len(data):
        if offset+3>len(data):raise ValueError('Onvolledige kaartmetadata op de GPS.')
        kind=data[offset];length=int.from_bytes(data[offset+1:offset+3],'little');end=offset+3+length
        if end>len(data):raise ValueError('Ongeldige kaartmetadata op de GPS.')
        yield kind,data[offset+3:end]
        offset=end


def mps_maps(data):
    result={}
    for kind,body in mps_records(data):
        if kind!=0x4c or len(body)<16:continue
        product,family,number=struct.unpack_from('<HHI',body);strings=body[8:].split(b'\0',3)
        if len(strings)<4:continue
        def text(value):
            try:return value.decode('utf-8')
            except UnicodeDecodeError:return value.decode('cp1252',errors='replace')
        series,name,area=map(text,strings[:3])
        result[f'{number:08d}']={'name':name or area or series or f'Kaart {number}','series':series,'family':family,'product':product}
    return result


def filtered_mps(data,keep_ids):
    output=bytearray()
    for kind,body in mps_records(data):
        if kind==0x4c:
            if len(body)<8 or f'{int.from_bytes(body[4:8],"little"):08d}' not in keep_ids:continue
        output.extend(bytes([kind])+len(body).to_bytes(2,'little')+body)
    return bytes(output)


def tre_bounds(data):
    if len(data)<0x21 or data[2:12]!=b'GARMIN TRE':return None
    def degrees(offset):return int.from_bytes(data[offset:offset+3],'little',signed=True)*360/(1<<24)
    north,east,south,west=(degrees(o) for o in (0x15,0x18,0x1b,0x1e))
    if not (-90<=south<=north<=90 and -180<=west<=180 and -180<=east<=180):return None
    return {'west':west,'south':south,'east':east,'north':north}


def describe(directory,metadata,capacity,*,empty=False):
    bs,ds,entries=index(directory);used=max(max(e['blocks'])+1 for e in entries.values())*bs
    if used>capacity:raise ValueError('De kaartindex overschrijdt de datakaart.')
    names={}
    for name,data in metadata.items():
        if name.endswith('.MPS'):names.update(mps_maps(data))
    ids=sorted({n.split('.')[0] for n in entries if n.endswith(('.TRE','.GMP'))});maps=[]
    for ident in ids:
        files=[n for n in entries if n.split('.')[0]==ident]
        maps.append({'id':ident,'name':names.get(ident,{}).get('name',f'Kaart {ident}'),
                     'size':sum(entries[n]['size'] for n in files),'allocatedSize':sum(len(entries[n]['blocks'])*bs for n in files),
                     'removable':not any(n.endswith('.GMP') for n in entries) and all(f'{ident}.{ext}' in entries for ext in ('TRE','RGN','LBL')),
                     'bounds':tre_bounds(metadata.get(ident+'.TRE',b''))})
    if empty:maps=[]
    return {'capacity':capacity,'used':used,'free':capacity-used,'sharedBytes':used-sum(m['allocatedSize'] for m in maps),
            'maps':maps,'indexHash':sha(directory[:ds]),'readAt':stamp()}


def matching_snapshot(root,directory):
    """Recovery only: never invent names or sizes from local history."""
    _,ds,_=index(directory)
    for manifest in sorted((Path(root)/'history').glob('*/manifest.json'),reverse=True):
        try:
            if not json.loads(manifest.read_text()).get('complete'):continue
            with (manifest.parent/'restore.img').open('rb') as stream:header=stream.read(ds)
            if header!=directory[:ds]:continue
            load_snapshot(manifest.parent)
            return manifest.parent
        except (OSError,ValueError,KeyError):continue
    return None


def inventory(card,root):
    directory=card.read_file('');_,_,entries=index(directory);metadata={};budget=512*1024
    # Always read live MPS for names. TRE contains bounds, never vector geometry.
    for name,e in entries.items():
        if name.endswith('.MPS'):
            if e['size']>budget:raise ValueError('Kaartmetadata is te groot om snel uit te lezen.')
            metadata[name]=card.read_file(name,e['size']);budget-=e['size']
    for name,e in entries.items():
        if name.endswith('.TRE') and e['size']<=budget:
            metadata[name]=card.read_file(name,e['size']);budget-=e['size']
    result=describe(directory,metadata,card.properties.mem_size)
    try:
        blank=json.loads((Path(root)/'empty-card.json').read_text())
        hashes={k:sha(v) for k,v in metadata.items() if k.endswith('.MPS')}
        if blank['indexHash']==result['indexHash'] and blank['metadata']==hashes and result['used']<=65536:
            # Exact small sentinel files, including its feature-free RGN, must
            # match. A real user map with the same tile ID must never disappear.
            expected=blank.get('files',{})
            if set(expected)==set(entries) and all(e['size']<=65536 for e in entries.values()):
                actual={n:sha(metadata[n] if n in metadata else card.read_file(n,e['size'])) for n,e in entries.items()}
                if actual==expected:result=describe(directory,metadata,card.properties.mem_size,empty=True)
    except (OSError,ValueError,KeyError):pass
    save(Path(root)/'device-card.json',result)
    return result,directory,metadata


def record_restart(path,directory):
    """Record a user-confirmed restart using live directory metadata only.

    This is not content verification and never reads map vectors from the GPS.
    """
    path=Path(path);manifest=json.loads((path/'manifest.json').read_text())
    _,_,entries=index(directory);expected=manifest['files']
    if set(entries)!=set(expected) or any(entries[n]['size']!=v['size'] for n,v in expected.items()):
        raise ValueError('De kaartinhoud is gewijzigd. Lees de geladen kaarten opnieuw uit.')
    save(path/'restart-result.json',{'readAt':stamp(),'indexHash':sha(directory)})


def pack_for_compiler(template,files):
    """Lossless unencrypted IMG wrapper, subsequently normalized by mkgmap."""
    bs,_,_=index(template);chunks={n:math.ceil(len(v)/bs) for n,v in files.items()}
    records=sum(max(1,math.ceil(count/240)) for count in chunks.values());ds=math.ceil((1024+(1+records)*512)/bs)*bs
    if ds//bs>240:raise ValueError('De kaartindex is te groot voor deze verwijderbewerking.')
    total=ds//bs+sum(chunks.values())
    if total>=65535:raise ValueError('Te veel kaartblokken voor deze verwijderbewerking.')
    output=bytearray(total*bs);output[:1024]=template[:1024]
    def entry(pos,name,size,part,blocks,special=False):
        base,ext=name.rsplit('.',1) if '.' in name else (name,'');e=bytearray(512);e[0]=1
        e[1:9]=base.encode('ascii').ljust(8,b' ');e[9:12]=ext.encode('ascii').ljust(3,b' ')
        struct.pack_into('<I',e,12,size);e[16]=3 if special else 0;struct.pack_into('<H',e,17,part)
        struct.pack_into('<240H',e,32,*(list(blocks)+[65535]*(240-len(blocks))));output[pos:pos+512]=e
    entry(1024,'',ds,0,list(range(ds//bs)),True);block=ds//bs;pos=1536
    for name,data in files.items():
        if not re.fullmatch(r'[A-Z0-9_]{1,8}\.[A-Z0-9]{1,3}',name):raise ValueError('Ongeldige kaartbestandsnaam.')
        blocks=list(range(block,block+chunks[name]))
        for part in range(max(1,math.ceil(len(blocks)/240))):
            entry(pos,name,len(data) if part==0 else 0,part,blocks[part*240:(part+1)*240]);pos+=512
        output[block*bs:block*bs+len(data)]=data;block+=chunks[name]
    if extract(output)!=files:raise ValueError('Kaartbestanden konden niet verliesvrij worden verpakt.')
    return bytes(output)


def remove_from_image(image,map_id,work,java,compiler):
    files=extract(image);tile_ids=sorted({n.split('.')[0] for n in files if n.endswith('.TRE')})
    removed={map_id} if isinstance(map_id,str) else set(map_id)
    if not removed or not removed.issubset(tile_ids):raise ValueError('De geselecteerde kaart staat niet meer op de GPS.')
    if any(n.endswith('.GMP') for n in files):raise ValueError('Verwijderen van dit kaartformaat wordt nog niet ondersteund.')
    names={};original_names={}
    for name,data in files.items():
        if name.endswith('.MPS'):
            names.update(mps_maps(data));original_names.update(mps_name_bytes(data))
    work=Path(work);work.mkdir(parents=True,exist_ok=True);keep=[ident for ident in tile_ids if ident not in removed]
    command=[str(java),'-Xmx512m','-jar',str(compiler),'--gmapsupp','--output-dir='+str(work)]
    shared={n:d for n,d in files.items() if n.split('.')[0] not in tile_ids and not n.endswith('.MPS')}
    if keep:
        for ident in keep:
            members={n:d for n,d in files.items() if n.split('.')[0]==ident};members.update(shared)
            members.update({n:replace_mps_name_bytes(filtered_mps(d,{ident}),{ident:b'N'*len(original_names.get(ident,b''))}) for n,d in files.items() if n.endswith('.MPS')})
            target=work/(ident+'.img');atomic(target,pack_for_compiler(image,members));info=names.get(ident,{})
            command+=['--family-id='+str(info.get('family',6324)),'--product-id='+str(info.get('product',1)),
                      '--description='+info.get('name',f'Kaart {ident}'),'--family-name='+info.get('series','GPS Reviver'),str(target)]
    else:
        # Bounds-only input: a real transparent tile with zero features/labels.
        source=work/'empty.osm';source.write_text('<osm version="0.6"><bounds minlat="0" minlon="0" maxlat="0.01" maxlon="0.01"/></osm>')
        command+=['--transparent','--mapname='+EMPTY_TILE,'--family-id=6324','--description=Empty supplementary card',str(source)]
    result=subprocess.run(command,capture_output=True,text=True,timeout=240);output=work/'gmapsupp.img'
    if result.returncode or not output.is_file():raise ValueError('De aangepaste kaartset kon niet worden samengesteld. '+result.stderr[-1000:])
    new_image=output.read_bytes();actual=extract(new_image)
    if keep:
        replacements={n:data for n,data in shared.items() if n in actual and same_shared_file(n,data,actual[n])}
        replacements.update({n:replace_mps_name_bytes(data,{ident:original_names[ident] for ident in keep if ident in original_names}) for n,data in actual.items() if n.endswith('.MPS')})
        new_image=patch_equal_length_subfiles(new_image,replacements);atomic(output,new_image);actual=extract(new_image)
    if keep:
        wanted={n:d for n,d in files.items() if n.split('.')[0] in keep}
        if any(actual.get(n)!=data for n,data in wanted.items()):raise ValueError('Een behouden kaart is gewijzigd; de GPS is niet beschreven.')
        if any(n.split('.')[0] in removed for n in actual):raise ValueError('De verwijderde kaart staat nog in de nieuwe kaartset.')
        if any(actual.get(n)!=data for n,data in shared.items()):raise ValueError('Gedeelde kaartbestanden zijn gewijzigd; de GPS is niet beschreven.')
    if keep:
        remaining_names={}
        for name,data in actual.items():
            if name.endswith('.MPS'):remaining_names.update(mps_name_bytes(data))
        if any(remaining_names.get(ident)!=original_names[ident] for ident in keep if ident in original_names):
            raise ValueError('Een bestaande kaartnaam is gewijzigd; de GPS is niet beschreven.')
    return new_image,not keep


def prepare_remove(card,root,map_id,expected_hash,path,java,compiler):
    current,directory,metadata=inventory(card,root)
    if not expected_hash or current['indexHash']!=expected_hash:raise ValueError('De kaartinhoud is gewijzigd. Lees de geladen kaarten opnieuw uit.')
    removed={map_id} if isinstance(map_id,str) else set(map_id)
    selected=[v for v in current['maps'] if v['id'] in removed]
    if not removed or len(selected)!=len(removed) or not all(v['removable'] for v in selected):raise ValueError('Deze kaart kan niet worden verwijderd.')
    recovery=matching_snapshot(root,directory)
    if recovery is None:
        recovery=Path(root)/'history'/('backup-before-delete-'+str(time.time_ns()))
        save(recovery/'card.json',{'name':'Backup voor kaartverwijdering','created':stamp()});backup(card,recovery)
    manifest,image,files=load_snapshot(recovery)
    new_image,empty=remove_from_image(image,map_id,Path(path)/'build',java,compiler)
    target=Path(path)/'new-set.img';atomic(target,new_image);import_image(target,path)
    save(Path(path)/'card.json',{'name':'Kaartset na verwijderen','created':stamp(),'removedMapIDs':sorted(removed),'recoverySnapshot':str(recovery),'emptyCard':empty})
    marker=None
    if empty:
        _,ds,_=index(new_image);new_files=extract(new_image)
        marker={'indexHash':sha(new_image[:ds]),'metadata':{n:sha(v) for n,v in new_files.items() if n.endswith('.MPS')},'files':{n:sha(v) for n,v in new_files.items()}}
    return marker


def valid_map_name(value):
    if not isinstance(value,str):raise ValueError('Geef de kaart een naam van maximaal 50 tekens.')
    if not value.isprintable():raise ValueError('Geef de kaart een naam van maximaal 50 tekens zonder besturingstekens.')
    value=value.strip()
    if not value or len(value)>50:raise ValueError('Geef de kaart een naam van maximaal 50 tekens zonder besturingstekens.')
    try:value.encode('cp1252')
    except UnicodeEncodeError:raise ValueError('Deze kaartnaam bevat tekens die de eMap niet kan weergeven.') from None
    return value


def mps_name_bytes(data):
    result={}
    for kind,body in mps_records(data):
        if kind==0x4c and len(body)>=8:
            strings=body[8:].split(b'\0',3)
            if len(strings)==4:result[f'{int.from_bytes(body[4:8],"little"):08d}']=strings[1]
    return result


def replace_mps_name_bytes(data,names):
    output=bytearray()
    for kind,body in mps_records(data):
        ident=f'{int.from_bytes(body[4:8],"little"):08d}' if kind==0x4c and len(body)>=8 else None
        if ident in names:
            strings=body[8:].split(b'\0',3)
            if len(strings)!=4:raise ValueError('De kaartnaam kon niet veilig worden aangepast.')
            body=body[:8]+strings[0]+b'\0'+names[ident]+b'\0'+strings[2]+b'\0'+strings[3]
        output.extend(bytes([kind])+len(body).to_bytes(2,'little')+body)
    return bytes(output)


def renamed_mps(data,name,identifiers):
    encoded=valid_map_name(name).encode('cp1252')
    return replace_mps_name_bytes(data,{ident:encoded for ident in identifiers})


def same_shared_file(name,first,second):
    if first==second:return True
    # SRT creation timestamps are administrative, not collation data. The
    # existing file is retained byte-for-byte when the tables otherwise match.
    return (name.endswith('.SRT') and len(first)==len(second) and len(first)>=21
            and first[2:12]==second[2:12]==b'GARMIN SRT'
            and first[:14]==second[:14] and first[21:]==second[21:])


def patch_equal_length_subfiles(image,replacements):
    block_size,_,entries=index(image);patched=bytearray(image)
    for filename,replacement in replacements.items():
        if filename not in entries or len(replacement)!=entries[filename]['size']:
            raise ValueError('De kaartmetadata kon niet veilig worden aangepast.')
        for offset,block in enumerate(entries[filename]['blocks']):
            chunk=replacement[offset*block_size:(offset+1)*block_size]
            patched[block*block_size:block*block_size+len(chunk)]=chunk
    result=bytes(patched);actual=extract(result)
    if any(actual.get(n)!=v for n,v in replacements.items()):raise ValueError('De aangepaste kaartmetadata is niet correct teruggelezen.')
    return result


def combine_images(existing,incoming,new_name,work,java,compiler,capacity):
    """Normalize a complete additive map set; never overwrite colliding tiles."""
    new_name=valid_map_name(new_name);fresh=extract(incoming);old=extract(existing) if existing else {}
    # Some imported tiles use an ASCII codepage. Keep the compiler's metadata
    # placeholder ASCII, then replace equal-length MPS strings with CP1252.
    new_name_bytes=new_name.encode('cp1252')
    existing_names={}
    for filename,data in old.items():
        if filename.endswith('.MPS'):existing_names.update(mps_name_bytes(data))
    def tile_ids(files):return {n.split('.')[0] for n in files if n.endswith('.TRE')}
    new_ids=tile_ids(fresh);old_ids=tile_ids(old)
    if not new_ids or any(n.endswith('.GMP') for n in (*fresh,*old)):
        raise ValueError('Toevoegen van dit kaartformaat wordt nog niet ondersteund.')
    if any(not all(f'{ident}.{ext}' in fresh for ext in ('TRE','RGN','LBL')) for ident in new_ids):
        raise ValueError('De nieuwe kaart is onvolledig.')
    collision=new_ids & old_ids
    if collision:
        duplicate=all(old.get(n)==data for n,data in fresh.items() if n.split('.')[0] in collision)
        if duplicate:raise ValueError('Deze kaart staat al op de GPS. Er is niets vervangen.')
        raise ValueError('Deze kaart gebruikt een kaart-ID die al op de GPS staat. Bouw de kaart opnieuw om een nieuwe ID te krijgen.')
    for name in set(old)&set(fresh):
        if not name.endswith('.MPS') and not same_shared_file(name,old[name],fresh[name]):
            raise ValueError('De kaartsets gebruiken verschillende gedeelde kaartgegevens en kunnen niet veilig worden samengevoegd.')
    work=Path(work);work.mkdir(parents=True,exist_ok=True)
    command=[str(java),'-Xmx512m','-jar',str(compiler),'--gmapsupp','--output-dir='+str(work)]
    for template,files,ids,is_new in [(existing,old,old_ids,False),(incoming,fresh,new_ids,True)]:
        if not files:continue
        names={}
        for name,data in files.items():
            if name.endswith('.MPS'):names.update(mps_maps(data))
        for ident in sorted(ids):
            members={n:d for n,d in files.items() if n.split('.')[0]==ident or (n.split('.')[0] not in ids and not n.endswith('.MPS'))}
            for name,data in files.items():
                if name.endswith('.MPS'):
                    data=filtered_mps(data,{ident})
                    length=len(new_name_bytes) if is_new else len(mps_name_bytes(data).get(ident,b''))
                    members[name]=replace_mps_name_bytes(data,{ident:b'N'*length})
            if not any(n.endswith('.MPS') for n in members):raise ValueError('De kaartset mist kaartnaamgegevens en kan niet veilig worden toegevoegd.')
            target=work/(("new-" if is_new else "old-")+ident+'.img');atomic(target,pack_for_compiler(template,members));info=names.get(ident,{})
            command+=['--family-id='+str(info.get('family',6324)),'--product-id='+str(info.get('product',1)),str(target)]
    process=subprocess.run(command,capture_output=True,text=True,timeout=240);output=work/'gmapsupp.img'
    if process.returncode or not output.is_file():raise ValueError('De gecombineerde kaartset kon niet worden samengesteld. '+process.stderr[-1000:])
    result=output.read_bytes()
    actual=extract(result);replacements={}
    for filename,data in actual.items():
        if filename.endswith('.MPS'):
            replacements[filename]=replace_mps_name_bytes(data,{**existing_names,**{ident:new_name_bytes for ident in new_ids}})
    shared_old={n:d for n,d in old.items() if n.split('.')[0] not in old_ids and not n.endswith('.MPS')}
    for filename,data in shared_old.items():
        if filename not in actual or not same_shared_file(filename,data,actual[filename]):
            raise ValueError('Gedeelde kaartbestanden zijn gewijzigd; de GPS is niet beschreven.')
        replacements[filename]=data
    result=patch_equal_length_subfiles(result,replacements);atomic(output,result)
    if len(result)>capacity:raise ValueError(f'De gecombineerde kaartset is {len(result):,} bytes; de datakaart heeft {capacity:,} bytes. Verwijder eerst een kaart of bouw een kleinere kaart.')
    actual=extract(result)
    if tile_ids(actual)!=old_ids|new_ids:raise ValueError('De gecombineerde kaartset bevat niet de verwachte kaarten; de GPS is niet beschreven.')
    for source in (old,fresh):
        if any(not same_shared_file(n,actual.get(n,b''),data) for n,data in source.items() if not n.endswith('.MPS')):
            raise ValueError('Een kaartbestand is gewijzigd bij het samenvoegen; de GPS is niet beschreven.')
    if any(actual.get(n)!=data for n,data in old.items() if not n.endswith('.MPS')):
        raise ValueError('Een bestaande kaart is gewijzigd; de GPS is niet beschreven.')
    actual_names={}
    for name,data in actual.items():
        if name.endswith('.MPS'):actual_names.update(mps_maps(data))
    if any(actual_names.get(ident,{}).get('name')!=new_name for ident in new_ids):
        raise ValueError('De gekozen kaartnaam staat niet correct in de kaartset; de GPS is niet beschreven.')
    raw_names={}
    for filename,data in actual.items():
        if filename.endswith('.MPS'):raw_names.update(mps_name_bytes(data))
    if any(raw_names.get(ident)!=value for ident,value in existing_names.items()):
        raise ValueError('Een bestaande kaartnaam is gewijzigd; de GPS is niet beschreven.')
    return result,sorted(new_ids)


def prepare_add(card,root,incoming_path,new_name,expected_hash,path,java,compiler):
    new_name=valid_map_name(new_name);_,incoming,_=load_snapshot(incoming_path)
    current,directory,_=inventory(card,root)
    if expected_hash and current['indexHash']!=expected_hash:raise ValueError('De kaartinhoud is gewijzigd. Lees de geladen kaarten opnieuw uit.')
    recovery=matching_snapshot(root,directory)
    if recovery is None:
        recovery=Path(root)/'history'/('backup-before-add-'+str(time.time_ns()))
        save(recovery/'card.json',{'name':'Backup voor kaart toevoegen','created':stamp()});backup(card,recovery)
    _,existing,_=load_snapshot(recovery)
    if not current['maps']:existing=None
    image,identifiers=combine_images(existing,incoming,new_name,Path(path)/'build',java,compiler,card.properties.mem_size)
    target=Path(path)/'new-set.img';atomic(target,image);import_image(target,path)
    preparation={'incomingID':Path(incoming_path).name,'name':new_name,'totalSize':len(image),'capacity':card.properties.mem_size,
                 'free':card.properties.mem_size-len(image),'mapCount':len(current['maps'])+len(identifiers),
                 'indexHash':current['indexHash'],'preparedID':Path(path).name,'incomingMapIDs':identifiers}
    save(Path(path)/'card.json',{'name':'Kaartset met '+new_name,'created':stamp(),'addedMapIDs':identifiers,
                              'incomingName':new_name,'incomingSnapshot':str(incoming_path),'recoverySnapshot':str(recovery),'additionPreparation':preparation})
    return preparation


def check_prepared_add(card,root,path,expected_hash):
    """Re-read live index at confirmation; never merge or write on stale state."""
    manifest,image,files=load_snapshot(path)
    try:preparation=json.loads((Path(path)/'card.json').read_text())['additionPreparation']
    except (OSError,ValueError,KeyError):raise ValueError('Deze kaartset is niet voorbereid om toe te voegen.') from None
    if not expected_hash or expected_hash!=preparation['indexHash']:raise ValueError('Controleer de kaartset opnieuw voordat je deze verstuurt.')
    current,_,_=inventory(card,root)
    if current['indexHash']!=expected_hash:raise ValueError('De kaartinhoud is gewijzigd. Lees de geladen kaarten opnieuw uit.')
    if len(image)>card.properties.mem_size:raise ValueError('De voorbereide kaartset past niet op deze datakaart.')
    return preparation


def assemble_set(root,entries,baseline,path,java,compiler):
    """Offline exact-set assembly; no device or capacity query."""
    image=None;provenance=[];entry_ids=set()
    for entry in entries:
        if entry.get('removed'):continue
        ident=entry.get('id','')
        if not ident or ident in entry_ids:raise ValueError('Elke kaartsetregel moet een unieke ID hebben.')
        entry_ids.add(ident);name=valid_map_name(entry.get('name',''))
        source_id=entry.get('snapshotID');device_id=entry.get('deviceMapID')
        if source_id:
            source=Path(root)/'history'/source_id
            if source.parent.resolve()!=(Path(root)/'history').resolve():raise ValueError('Ongeldige kaartverwijzing.')
            _,candidate,_=load_snapshot(source)
            if device_id:
                files=extract(candidate);ids={n.split('.')[0] for n in files if n.endswith('.TRE')}
                if device_id not in ids:raise ValueError('Kaart ontbreekt in de ingeladen kaartset.')
                members={n:v for n,v in files.items() if n.split('.')[0]==device_id or (n.split('.')[0] not in ids and not n.endswith('.MPS'))}
                members.update({n:filtered_mps(v,{device_id})for n,v in files.items()if n.endswith('.MPS')})
                candidate=pack_for_compiler(candidate,members)
        elif device_id and baseline:
            _,original,files=load_snapshot(baseline)
            if not all(device_id+'.'+ext in files for ext in ('TRE','RGN','LBL')):raise ValueError('Kaart ontbreekt in de ingeladen kaartset.')
            ids={n.split('.')[0] for n in files if n.endswith('.TRE')}
            members={n:v for n,v in files.items() if n.split('.')[0]==device_id or (n.split('.')[0] not in ids and not n.endswith('.MPS'))}
            members.update({n:filtered_mps(v,{device_id})for n,v in files.items()if n.endswith('.MPS')})
            candidate=pack_for_compiler(original,members)
        else:raise ValueError('Een kaartsetregel mist zijn bronkaart.')
        image,map_ids=combine_images(image,candidate,name,Path(path)/('part-'+str(len(provenance))),java,compiler,2**31-1)
        provenance.append({'entryID':ident,'name':name,'mapIDs':map_ids,'snapshotID':source_id,'deviceMapID':device_id})
    empty=image is None
    if empty:
        # Compile an empty source through the already-tested last-map path.
        work=Path(path)/'empty';work.mkdir(parents=True,exist_ok=True)
        source=work/'empty.osm';source.write_text('<osm version="0.6"><bounds minlat="0" minlon="0" maxlat="0.01" maxlon="0.01"/></osm>')
        subprocess.run([str(java),'-jar',str(compiler),'--gmapsupp','--transparent','--mapname='+EMPTY_TILE,'--output-dir='+str(work),str(source)],check=True,capture_output=True,timeout=240)
        image=(work/'gmapsupp.img').read_bytes()
    target=Path(path)/'set.img';atomic(target,image);import_image(target,path)
    save(Path(path)/'card.json',{'name':'Kaartset','created':stamp(),'mapSetEntries':provenance,'emptyCard':empty})
    return {'preparedID':Path(path).name,'totalSize':len(image),'mapCount':sum(len(v['mapIDs'])for v in provenance),'entryMapIDs':{v['entryID']:v['mapIDs']for v in provenance}}


def write_set(card,path,root):
    from emap_maps import restore
    _,image,files=load_snapshot(path)
    if len(image)>card.properties.mem_size:raise ValueError('De volledige kaartset past niet op deze datakaart.')
    metadata_path=Path(path)/'card.json'
    metadata=json.loads(metadata_path.read_text()) if metadata_path.is_file() else {}
    restore(card,path)
    if metadata.get('emptyCard'):
        _,ds,_=index(image)
        save(Path(root)/'empty-card.json',{'indexHash':sha(image[:ds]),'metadata':{n:sha(v)for n,v in files.items()if n.endswith('.MPS')},'files':{n:sha(v)for n,v in files.items()}})
