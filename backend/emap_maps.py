"""Card-only backup/restore; no firmware or internal basemap access."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import re
import struct
import time
from pygarmin import garmin, datatype
from emap_link import ReliableLink
from emap_serial import EMapTransmission

def sha(data):return hashlib.sha256(data).hexdigest()
def stamp():return datetime.now(timezone.utc).isoformat()
def atomic(path,data):
    path=Path(path);path.parent.mkdir(parents=True,exist_ok=True)
    tmp=path.with_name(path.name+'.tmp');tmp.write_bytes(data);tmp.replace(path)
def save(path,data):atomic(path,json.dumps(data,indent=2).encode())

def index(data):
    if data[0:1]!=b'\0' or data[16:22]!=b'DSKIMG' or data[65:71]!=b'GARMIN':
        raise ValueError('Not a supported, unencrypted Garmin IMG')
    exponent=data[0x61]+data[0x62]
    if not 9<=exponent<=16:raise ValueError('Invalid block size')
    bs=1<<exponent
    directory_size=None
    for pos in range(0x400,min(len(data),0x40000),512):
        e=data[pos:pos+512]
        if len(e)==512 and e[0]==1 and e[1:12]==b' '*11:
            directory_size=int.from_bytes(e[12:16],'little');break
    if not directory_size or directory_size>len(data):raise ValueError('Incomplete IMG directory')
    entries={}
    for pos in range(0x400,directory_size,512):
        e=data[pos:pos+512]
        if len(e)!=512 or e[0]!=1 or not re.fullmatch(rb'[A-Z0-9 ]{11}',e[1:12]):continue
        if e[1:12]==b' '*11:continue
        name=e[1:9].decode().strip()+'.'+e[9:12].decode().strip()
        item=entries.setdefault(name,{'size':0,'blocks':[]})
        size=int.from_bytes(e[12:16],'little')
        if size:item['size']=size
        item['blocks'].extend(b for b in struct.unpack('<240H',e[32:512]) if b!=65535)
    occupied=set()
    for name,e in entries.items():
        if len(e['blocks'])*bs<e['size']:raise ValueError('Incomplete allocation '+name)
        for b in e['blocks']:
            if b*bs<directory_size or b in occupied:raise ValueError('Overlapping IMG allocations')
            occupied.add(b)
    if not entries:raise ValueError('No subfiles')
    return bs,directory_size,entries

def extract(image):
    bs,ds,entries=index(image)
    result={}
    for name,e in entries.items():
        if any((b+1)*bs>len(image) for b in e['blocks']):raise ValueError('Truncated IMG '+name)
        result[name]=b''.join(image[b*bs:(b+1)*bs] for b in e['blocks'])[:e['size']]
    return result

class Card:
    def __init__(self,port,baud):
        self.phys=ReliableLink(port)
        self.wrote=False
        self.tx=None
        try:
            self.phys.packet_pause=.025
            self.phys.synchronize()
            self.gps=garmin.Garmin(self.phys)
            if self.gps.product_id!=111:raise ValueError('Only the tested eMap product 111 is supported')
            self.properties=self.gps.get_memory_properties()
            if self.properties.mem_region!=10:raise ValueError('Not supplementary-map region 10')
            self.tx=EMapTransmission(self.gps)
            self.tx.set_baudrate(baud)
            self.phys.packet_pause=0
            self.baud=baud
        except BaseException:
            # Read-only cancellation can arrive during serial negotiation too.
            # Close the port and restore the usual UART rate where possible.
            try:
                if self.tx is not None:self.close()
                else:self.phys.close()
            except BaseException:
                self.phys.close()
            raise
    def close(self):
        try:
            if not self.wrote:
                self.phys.packet_pause=.025
                self.phys.synchronize()
                self.tx.set_baudrate(9600)
            else:
                # eMap resets its own UART after closing a write session.
                self.phys.set_baudrate(9600)
        finally:self.phys.close()
    def read_file(self,name,size=None):
        self.phys.synchronize()
        request=datatype.MemFile(mem_region=10,subfile=name);request.pack()
        self.gps.link.send_packet(89,request.get_data())
        packet=self.gps.link.read_packet()
        if packet['id']==92:raise ValueError('Map subfile missing: '+name)
        if packet['id']!=91:raise ValueError('Expected record count')
        count=int.from_bytes(packet['data'],'little')
        if count>self.properties.mem_size//250+2:raise ValueError('Invalid record count')
        chunks=[];current=0;repeats=0;previous=None;last=time.monotonic();budget=count*4+32
        while current<count:
            budget-=1
            if budget<0:raise ValueError('Transfer made no bounded forward progress')
            packet=self.gps.link.read_packet()
            if packet['id']==91 and int.from_bytes(packet['data'],'little')==count:continue
            if packet['id']==21:
                # The last data ACK was rejected; resend that ACK, not a command.
                if self.phys.last_ack is None:raise ValueError('Unexpected NAK')
                self.phys.send_ack(self.phys.last_ack);repeats+=1
                if repeats>8:raise ValueError('Repeated rejected ACKs')
                continue
            if packet['id']!=90:raise ValueError(f'Unexpected data packet {packet["id"]}')
            rec=datatype.MemRecord();rec.unpack(packet['data'])
            if current and rec.index==(current-1)%256:
                if packet['data']!=previous:raise ValueError('Duplicate index with different data')
                repeats+=1;self.phys.metrics['duplicate_data']+=1
                self.phys.packet_pause=min(.008,self.phys.packet_pause+.002)
                if repeats>8:raise ValueError('Repeated duplicate data')
                continue
            if rec.index!=current%256:raise ValueError('Missing or out-of-order data')
            chunks.append(rec.chunk);previous=packet['data'];current+=1;repeats=0
            if time.monotonic()-last>10:
                print(f'{name or "index"}: {current}/{count} packets',flush=True)
                if getattr(self,'progress_path',None):
                    save(self.progress_path,{'file':name or 'index','packets_received':current,'packets_total':count,
                                             'metrics':dict(self.phys.metrics)})
                last=time.monotonic()
        data=b''.join(chunks)
        if size is not None and len(data)!=size:raise ValueError('Incorrect subfile size: '+name)
        return data

def backup(card,path,reference=None):
    path=Path(path);started=time.monotonic()
    directory=card.read_file('')
    bs,ds,entries=index(directory)
    length=max(max(e['blocks'])+1 for e in entries.values())*bs
    if length>card.properties.mem_size:raise ValueError('IMG allocations exceed card capacity')
    manifest={'version':1,'created':stamp(),'complete':False,'origin':'device_backup','device':card.gps.product_description,
              'product_id':111,'capacity':card.properties.mem_size,'index_sha256':sha(directory),'files':{}}
    save(path/'manifest.json',manifest);atomic(path/'directory.bin',directory)
    image=bytearray(length);image[:ds]=directory[:ds]
    for name,e in entries.items():
        data=card.read_file(name,e['size']);atomic(path/'files'/name,data)
        manifest['files'][name]={'size':len(data),'sha256':sha(data)}
        for n,b in enumerate(e['blocks']):
            chunk=data[n*bs:(n+1)*bs];image[b*bs:b*bs+len(chunk)]=chunk
        save(path/'manifest.json',manifest)
        print('Bewaard:',name,len(data),'bytes',flush=True)
    extract(image)
    if reference:
        expected=extract(Path(reference).read_bytes())
        if extract(image)!=expected:raise ValueError('Backup does not match reference map')
        manifest['reference_subfiles_identical']=True
        manifest['reference_container_identical']=bytes(image)==Path(reference).read_bytes()
    atomic(path/'restore.img',image)
    manifest.update(complete=True,image_sha256=sha(image),image_size=len(image),
                    seconds=round(time.monotonic()-started,3),metrics=dict(card.phys.metrics))
    save(path/'manifest.json',manifest)
    print(json.dumps(manifest),flush=True)

def load_snapshot(path):
    path=Path(path);m=json.loads((path/'manifest.json').read_text())
    if not m.get('complete'):raise ValueError('Incomplete snapshot cannot be restored')
    image=(path/'restore.img').read_bytes()
    if len(image)!=m['image_size'] or sha(image)!=m['image_sha256']:raise ValueError('Snapshot image checksum mismatch')
    files=extract(image)
    if set(files)!=set(m['files']):raise ValueError('Snapshot file set mismatch')
    for n,data in files.items():
        if len(data)!=m['files'][n]['size'] or sha(data)!=m['files'][n]['sha256']:
            raise ValueError('Snapshot subfile checksum mismatch: '+n)
    return m,image,files

class MapTransferError(RuntimeError):
    def __init__(self,result,total,cause):
        self.transfer_phase=result['phase'];self.bytes_confirmed=result['bytes_confirmed']
        if result['phase']=='finish' and self.bytes_confirmed==total:
            text='Alle kaartbytes zijn bevestigd, maar de afronding niet. Herstart de GPS en controleer deze kaart voordat je opnieuw verstuurt.'
        else:
            stages={'synchronize':'verbinding voorbereiden','enable_write':'overdrachtsmodus starten',
                    'select_region':'kaartgeheugen voorbereiden','wait_ready':'wachten tot het kaartgeheugen gereed is',
                    'write_data':'kaartgegevens schrijven'}
            stage=stages.get(result['phase'],result['phase'])
            text=f'Overdracht gestopt bij {stage}: {self.bytes_confirmed:,} van {total:,} bytes bevestigd. Herstart de GPS voordat je opnieuw probeert; de detailkaart kan onvolledig zijn.'
        super().__init__(text)


def restore(card,path):
    path=Path(path);m,image,files=load_snapshot(path)
    if len(image)>card.properties.mem_size:raise ValueError('Snapshot exceeds target card')
    previous=path/'restore-result.json'
    if previous.exists():atomic(path/'transfers'/f'{time.time_ns()}.json',previous.read_bytes())
    result={'started':stamp(),'state':'writing','image_sha256':sha(image),'bytes_confirmed':0,
            'bytes_total':len(image),'baud':card.baud,'phase':'synchronize','phase_events':[]}
    last=0;started=time.monotonic();original_timeout=card.phys.timeout
    def phase(name,message,timeout):
        result['phase']=name;result['metrics']=dict(card.phys.metrics)
        result['phase_events'].append({'phase':name,'at_seconds':round(time.monotonic()-started,3)})
        save(path/'restore-result.json',result)
        print(message,flush=True);card.phys.set_timeout(timeout)
    try:
        phase('synchronize','GPS-verbinding voor kaartoverdracht voorbereiden…',5)
        card.phys.synchronize()
        card.wrote=True
        phase('enable_write','GPS in kaartoverdrachtsmodus zetten…',5)
        card.gps.link.send_packet(28,b'\0\0')
        phase('select_region','Kaartgeheugen voorbereiden; dit kan even duren…',5)
        card.gps.link.send_packet(75,10)
        phase('wait_ready','Wachten tot de GPS klaar is om kaartgegevens te ontvangen…',10)
        card.gps.link.expect_packet(74)
        phase('write_data',f'Kaartgegevens schrijven ({len(image):,} bytes)…',original_timeout)
        for offset in range(0,len(image),250):
            chunk=image[offset:offset+250]
            card.gps.link.send_packet(36,struct.pack('<I',offset)+chunk)
            result['bytes_confirmed']=offset+len(chunk)
            if time.monotonic()-last>10 or result['bytes_confirmed']==len(image):
                print(f'Herstellen: {result["bytes_confirmed"]}/{len(image)} bytes',flush=True)
                result['metrics']=dict(card.phys.metrics)
                save(path/'restore-result.json',result);last=time.monotonic()
        phase('finish','Alle kaartbytes bevestigd; overdracht afronden…',5)
        card.gps.link.send_packet(45,10)
        result.update(state='written_restart_required',phase='complete',seconds=round(time.monotonic()-started,3))
        print('GESCHREVEN. Herstart de eMap, voer daarna verify uit.',flush=True)
    except Exception as exc:
        state='finish_unconfirmed' if result['phase']=='finish' and result['bytes_confirmed']==len(image) else 'failed'
        result.update(state=state,error=str(exc),seconds=round(time.monotonic()-started,3))
        raise MapTransferError(result,len(image),exc) from exc
    finally:
        result['metrics']=dict(card.phys.metrics)
        save(path/'restore-result.json',result);card.phys.set_timeout(original_timeout)


def verify(card,path):
    path=Path(path);m,image,files=load_snapshot(path);started=time.monotonic()
    card.progress_path=path/'verify-progress.json'
    actual_index=card.read_file('');_,_,entries=index(actual_index)
    if set(entries)!=set(files):raise ValueError('Device file set differs from snapshot')
    checks={}
    for name,wanted in files.items():
        got=card.read_file(name,len(wanted))
        if got!=wanted:raise ValueError('Device differs from snapshot: '+name)
        checks[name]=sha(got);print('Identiek:',name,flush=True)
    result={'verified':stamp(),'state':'verified','files':checks,'seconds':round(time.monotonic()-started,3),
            'image_sha256':sha(image),'metrics':dict(card.phys.metrics)}
    save(path/'verify-result.json',result)
    save(card.progress_path,{'state':'verified','files':list(checks),'metrics':dict(card.phys.metrics)})
    print(json.dumps(result),flush=True)

def import_image(image_path,path):
    image=Path(image_path).read_bytes();files=extract(image)
    _,ds,_=index(image);path=Path(path)
    manifest={'version':1,'created':stamp(),'complete':True,'origin':'local_build',
              'product_id':111,'image_sha256':sha(image),'image_size':len(image),
              'files':{n:{'size':len(d),'sha256':sha(d)} for n,d in files.items()}}
    for n,data in files.items():atomic(path/'files'/n,data)
    atomic(path/'directory.bin',image[:ds]);atomic(path/'restore.img',image)
    save(path/'manifest.json',manifest)
    print('Lokaal kaartsnapshot gemaakt:',path,flush=True)

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('command',choices=['backup','restore','verify','import'])
    parser.add_argument('snapshot',type=Path)
    parser.add_argument('--port',help='Serial device path; required for device operations')
    parser.add_argument('--baud',type=int,choices=[57600,115200],default=115200)
    parser.add_argument('--reference',type=Path)
    parser.add_argument('--image',type=Path)
    args=parser.parse_args()
    if args.command in ('backup','import') and (args.snapshot/'manifest.json').exists():
        parser.error('Choose a new snapshot directory; an existing backup is never overwritten')
    if args.command=='import':
        if not args.image:parser.error('import requires --image')
        import_image(args.image,args.snapshot);return
    if not args.port:parser.error('device operations require --port')
    if args.command!='backup':load_snapshot(args.snapshot)
    card=Card(args.port,args.baud)
    try:
        if args.command=='backup':backup(card,args.snapshot,args.reference)
        elif args.command=='restore':restore(card,args.snapshot)
        else:verify(card,args.snapshot)
    finally:card.close()

if __name__=='__main__':main()
