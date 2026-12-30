#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Validate one architecture of a relocated standalone app, without GPS or UI."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import re
import signal
import subprocess
import tempfile
import time

MACHO = {bytes.fromhex(value) for value in ('feedface','cefaedfe','feedfacf','cffaedfe','cafebabe','bebafeca','cafebabf','bfbafeca')}


def native(path):
    with path.open('rb') as source:
        return source.read(4) in MACHO


def allowed_system(path):
    return path.startswith(('/usr/lib/', '/System/Library/'))


def dependency_load_paths(load_commands):
    """Read actual loader references, excluding LC_ID_DYLIB identity metadata.

    otool -L mixes a dylib's own install ID with its dependencies. Parse load
    commands instead so an external LC_LOAD_* path is still rejected even if
    its text happens to equal the library's own ID.
    """
    paths=[]
    for block in re.split(r'^Load command \d+\s*$', load_commands, flags=re.MULTILINE):
        kind=re.search(r'^\s*cmd (LC_\w+)\s*$', block, re.MULTILINE)
        if not kind:
            continue
        command=kind.group(1)
        if command=='LC_ID_DYLIB':
            continue
        if command.endswith('_DYLIB') or command=='LC_LOAD_DYLINKER':
            name=re.search(r'^\s*name (.*?) \(offset \d+\)\s*$', block, re.MULTILINE)
            if not name:
                raise RuntimeError(f'Cannot parse dependency command {command}')
            paths.append(name.group(1))
    return paths


def validate(app, architecture):
    report={'app': str(app), 'architecture': architecture, 'valid': False, 'checks': [], 'errors': []}
    env={'PATH':'/usr/bin:/bin:/usr/sbin:/sbin','PYTHONNOUSERSITE':'1',
         'PYTHONDONTWRITEBYTECODE':'1','LANG':'en_US.UTF-8','LC_ALL':'en_US.UTF-8'}
    def command(args, timeout=60, extra=None):
        process=subprocess.Popen([str(x) for x in args],env={**env,**(extra or {})},
                                 stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True,start_new_session=True)
        try:
            stdout,stderr=process.communicate(timeout=timeout)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid,signal.SIGKILL)
            process.communicate()
            raise RuntimeError(f'Command timed out after {timeout} seconds')
        output=(stdout+'\n'+stderr).strip()
        if process.returncode:
            raise RuntimeError(f'exit {process.returncode}: {output[-5000:]}')
        return output
    def check(name, operation):
        started=time.monotonic()
        try:
            detail=operation()
            report['checks'].append({'name':name,'passed':True,'seconds':round(time.monotonic()-started,3),'detail':detail})
            return detail
        except Exception as error:
            message=f'{name}: {error}'
            report['errors'].append(message)
            report['checks'].append({'name':name,'passed':False,'seconds':round(time.monotonic()-started,3),'error':str(error)})
            return None
    resources=app/'Contents/Resources'
    runtime=resources/'runtimes'/architecture
    python=runtime/'python/bin/python3.14'
    java=runtime/'java/bin/java'
    osmium=runtime/'osmium/bin/osmium'
    executable=None
    def metadata():
        nonlocal executable
        info=plistlib.loads((app/'Contents/Info.plist').read_bytes())
        executable=app/'Contents/MacOS'/info['CFBundleExecutable']
        config=json.loads((resources/'Runtime.json').read_text())
        if config.get('distribution')!='standalone':
            raise RuntimeError('Runtime.json distribution must be standalone')
        return {'executable':str(executable.relative_to(app)), 'runtime':str(runtime.relative_to(app))}
    check('standalone metadata',metadata)
    def architecture_and_linkage():
        if executable is None:
            raise RuntimeError('Main executable unavailable')
        required=[executable,python,java,osmium]
        for path in required:
            if not path.is_file() or not native(path):
                raise RuntimeError(f'Missing Mach-O executable: {path}')
        if re.search(rb'/Users/[^/\s\x00]+/(?:Documents|Library/Developer)/',executable.read_bytes()):
            raise RuntimeError('Main executable embeds a private build-machine path')
        paths=set(required)
        for path in runtime.rglob('*'):
            if path.is_file():
                if not path.resolve().is_relative_to(app.resolve()):
                    raise RuntimeError(f'Runtime symlink escapes app: {path}')
                if native(path):paths.add(path)
        if len(paths)<4:
            raise RuntimeError('Runtime native files missing')
        for path in sorted(paths):
            arches=command(['/usr/bin/lipo','-archs',path]).split()
            if architecture not in arches:
                raise RuntimeError(f'{path.relative_to(app)} lacks {architecture}: {arches}')
            loads=command(['/usr/bin/otool','-arch',architecture,'-l',path])
            for dependency in dependency_load_paths(loads):
                if dependency.startswith('/') and not allowed_system(dependency):
                    raise RuntimeError(f'External absolute load path in {path.relative_to(app)}: {dependency}')
            for entry in re.findall(r'cmd LC_RPATH\s+cmdsize \d+\s+path (.*?) \(offset',loads):
                if entry.startswith('/') and not allowed_system(entry):
                    raise RuntimeError(f'External absolute rpath in {path.relative_to(app)}: {entry}')
        return {'nativeFiles':len(paths),'architecture':architecture}
    check('Mach-O architectures and relocation',architecture_and_linkage)
    prefix=['/usr/bin/arch','-'+architecture]
    with tempfile.TemporaryDirectory(prefix='reviver-release-check-') as temporary:
        temporary=Path(temporary)
        env.update({'HOME':str(temporary),'TMPDIR':str(temporary),'REVIVER_STORE':str(temporary/'app-store')})
        def imports():
            code="""import importlib, importlib.metadata, json, pathlib, sys, platform
names={'shapely':'shapely','numpy':'numpy','pygarmin':'pygarmin','serial':'pyserial','usb':'pyusb','PIL':'pillow','gpxpy':'gpxpy','rawutil':'rawutil','tabulate':'tabulate','tqdm':'tqdm','fit_tool':'fit-tool','microbmp':'microbmp'}
root=pathlib.Path(sys.argv[1]).resolve(); versions={}
for module,distribution in names.items():
 value=importlib.import_module(module); path=pathlib.Path(value.__file__).resolve()
 if not path.is_relative_to(root): raise RuntimeError('External Python module: '+str(path))
 versions[distribution]=importlib.metadata.version(distribution)
if platform.machine()!=sys.argv[2]: raise RuntimeError('Wrong running Python architecture: '+platform.machine())
print(json.dumps({'python':sys.version,'architecture':platform.machine(),'packages':versions}))"""
            return json.loads(command([*prefix,python,'-B','-u','-c',code,runtime,architecture]))
        check('bundled Python imports and versions',imports)
        check('bundled Java version',lambda:command([*prefix,java,'-version']))
        check('bundled Osmium version',lambda:command([*prefix,osmium,'--version']))
        def build_fixture():
            # Artificial geometry and names only; no private location or external data.
            fixture=temporary/'public-synthetic.osm'
            fixture.write_text('''<?xml version="1.0" encoding="UTF-8"?>
<osm version="0.6" generator="Legacy GPS Reviver release validation">
<node id="1" lat="0.002" lon="0.002" version="1"/><node id="2" lat="0.008" lon="0.008" version="1"/>
<node id="3" lat="0.005" lon="0.005" version="1"><tag k="place" v="village"/><tag k="name" v="Public Synthetic Test"/></node>
<way id="1" version="1"><nd ref="1"/><nd ref="2"/><tag k="highway" v="residential"/><tag k="name" v="Synthetic Test Road"/></way></osm>''')
            pbf=temporary/'public-synthetic.osm.pbf'
            command([*prefix,osmium,'cat',fixture,'-o',pbf])
            config=temporary/'config.json'
            config.write_text(json.dumps({'name':'Public Synthetic Release Test','geometry':[[0,0],[0.01,0],[0.01,0.01],[0,0.01]],
                'profile':'land','detail':'full','categories':['roads','places'],'sourceFile':str(pbf),'sourceMode':'extract','refresh':False}))
            # Run the actual bundled worker. Block Python networking defensively;
            # a local-PBF build must succeed without a network connection.
            bootstrap="""import runpy,sys
worker=sys.argv[1];sys.argv=sys.argv[1:];sys.path.insert(0,str(__import__('pathlib').Path(worker).parent))
def audit(event,args):
 if event in ('socket.connect','socket.getaddrinfo'): raise RuntimeError('Network forbidden during release validation')
sys.addaudithook(audit);runpy.run_path(worker,run_name='__main__')"""
            output=command([*prefix,python,'-B','-u','-c',bootstrap,resources/'backend/worker.py','build',
                            '--root',temporary/'maps','--config',config],timeout=180)
            events=[json.loads(line) for line in output.splitlines() if line.startswith('{')]
            result=next((event for event in reversed(events) if event.get('event')=='result'),None)
            if not result:raise RuntimeError('Worker produced no result: '+output[-5000:])
            images=list((temporary/'maps').rglob('restore.img'))
            if not images or not all(path.stat().st_size>0 for path in images):
                raise RuntimeError('No nonempty compiled restore.img')
            return {'source':'generated public synthetic OSM converted to local PBF','compiledBytes':sum(path.stat().st_size for path in images),'result':result}
        check('offline local-PBF worker and compiler build',build_fixture)
        if executable is not None:
            check('headless app localization',lambda:command([*prefix,executable],timeout=60,
                extra={'REVIVER_LOCALIZATION_CHECK':'1','REVIVER_LANGUAGE':'en'}))
    report['valid']=not report['errors']
    return report


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--app',type=Path,required=True)
    parser.add_argument('--arch',choices=('arm64','x86_64'),required=True)
    parser.add_argument('--output',type=Path,required=True)
    args=parser.parse_args()
    try:
        report=validate(args.app.expanduser().absolute(),args.arch)
    except Exception as error:
        report={'app':str(args.app),'architecture':args.arch,'valid':False,'checks':[],'errors':[str(error)]}
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps({'valid':report['valid'],'errors':report['errors'],'report':str(args.output)}))
    raise SystemExit(0 if report['valid'] else 1)


if __name__=='__main__':main()
