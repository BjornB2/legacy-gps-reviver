#!/usr/bin/env python3
"""Fetch hash-pinned relocatable runtimes, retaining their license files."""
# SPDX-License-Identifier: GPL-2.0-or-later
import argparse,hashlib,json,os,platform,shutil,subprocess,tarfile,tempfile,urllib.request
from pathlib import Path

PROJECT=Path(__file__).resolve().parent.parent

def digest(path):
    with Path(path).open('rb') as stream:return hashlib.file_digest(stream,'sha256').hexdigest()

def fetch(spec,cache):
    cache.mkdir(parents=True,exist_ok=True)
    path=cache/(spec['sha256']+'.tar.gz')
    if path.exists() and digest(path)==spec['sha256']:return path
    temporary=path.with_suffix('.partial')
    request=urllib.request.Request(spec['url'],headers={'User-Agent':'LegacyGPSReviver-release-builder/0.1'})
    try:
        with urllib.request.urlopen(request,timeout=120) as response,temporary.open('wb') as output:
            total=0
            while chunk:=response.read(1024*1024):
                total+=len(chunk)
                if total>1024**3:raise ValueError('Runtime download exceeded 1 GiB')
                output.write(chunk)
        if digest(temporary)!=spec['sha256']:raise ValueError('Runtime checksum mismatch: '+spec['url'])
        temporary.replace(path)
    finally:temporary.unlink(missing_ok=True)
    return path

def install(archive,target,kind):
    with tempfile.TemporaryDirectory(prefix='reviver-runtime-') as name:
        stage=Path(name)
        with tarfile.open(archive) as stream:stream.extractall(stage,filter='data')
        if kind=='python':source=stage/'python'
        else:
            roots=list(stage.glob('*/Contents/Home'))
            if len(roots)!=1:raise ValueError('Unexpected Java archive layout')
            source=roots[0]
        if not source.is_dir():raise ValueError('Missing runtime root')
        shutil.copytree(source,target,symlinks=True)
    root=target.resolve()
    for path in target.rglob('*'):
        if path.is_symlink() and not path.resolve().is_relative_to(root):raise ValueError('Runtime symlink escapes bundle: '+str(path))

def main():
    p=argparse.ArgumentParser();p.add_argument('--arch',required=True,choices=['arm64','x86_64']);p.add_argument('--destination',required=True,type=Path);p.add_argument('--cache',type=Path,default=Path.home()/'Library/Caches/LegacyGPSReviver/release-downloads');a=p.parse_args()
    if platform.machine()!=a.arch:raise SystemExit('Build each runtime on its native architecture')
    lock=json.loads((PROJECT/'packaging/runtime-lock.json').read_text())['architectures'][a.arch]
    marker=a.destination/'runtime-build.json'
    requirements=(PROJECT/'backend/requirements-lock.txt').read_text()
    fingerprint=hashlib.sha256((json.dumps(lock,sort_keys=True)+requirements).encode()).hexdigest()
    if marker.is_file() and json.loads(marker.read_text()).get('fingerprint')==fingerprint:
        for path in a.destination.rglob('*'):
            if path.is_symlink() and not path.exists():path.unlink()
        print('Reusing validated runtime inputs',a.arch,flush=True);return
    if a.destination.exists():raise SystemExit('Runtime output exists without matching completed marker; choose a fresh destination')
    a.destination.mkdir(parents=True)
    try:
        for kind,spec in lock.items():
            print('Fetching pinned',kind,spec['version'],a.arch,flush=True)
            install(fetch(spec,a.cache),a.destination/kind,kind)
        python=a.destination/'python/bin/python3.14'
        env={**os.environ,'PYTHONDONTWRITEBYTECODE':'1','PYTHONNOUSERSITE':'1','PIP_DISABLE_PIP_VERSION_CHECK':'1'}
        env.pop('PYTHONPATH',None);env.pop('PYTHONHOME',None)
        subprocess.run([str(python),'-B','-m','pip','install','--no-cache-dir','--no-compile','-r',str(PROJECT/'backend/requirements-lock.txt')],env=env,check=True)
        # Console wrappers carry build-prefix shebangs and are not part of the app interface.
        for path in (a.destination/'python/bin').iterdir():
            if path.is_file() and not path.is_symlink() and path.read_bytes()[:2]==b'#!':path.unlink()
        for path in list(a.destination.rglob('__pycache__')):shutil.rmtree(path)
        for path in a.destination.rglob('*.pyc'):path.unlink()
        for path in a.destination.rglob('*'):
            if path.is_symlink() and not path.exists():path.unlink()
        marker.write_text(json.dumps({'architecture':a.arch,'fingerprint':fingerprint,'inputs':lock},indent=2)+'\n')
    except BaseException:
        shutil.rmtree(a.destination);raise

if __name__=='__main__':main()
