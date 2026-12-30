#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Sign nested native code inside-out, then the outer app; never blanket --deep sign."""
import argparse,os,plistlib,subprocess,tempfile
from pathlib import Path

MAGIC={bytes.fromhex(v) for v in ('feedface','cefaedfe','feedfacf','cffaedfe','cafebabe','bebafeca','cafebabf','bfbafeca')}

def native(path):
    with path.open('rb') as stream:return stream.read(4) in MAGIC

def sign(app,identity):
    app=app.resolve();distribution=identity!='-'
    with tempfile.TemporaryDirectory(prefix='reviver-entitlements-') as name:
        jit=Path(name)/'java.plist';jit.write_bytes(plistlib.dumps({'com.apple.security.cs.allow-jit':True}))
        files=[p for p in app.rglob('*') if p.is_file() and not p.is_symlink() and native(p)]
        for path in sorted(files,key=lambda p:len(p.parts),reverse=True):
            args=['/usr/bin/codesign','--force','--sign',identity]
            if distribution:
                args+=['--options','runtime','--timestamp']
                if path.name=='java' and path.parent.name=='bin':args+=['--entitlements',str(jit)]
            subprocess.run([*args,str(path)],check=True,stdout=subprocess.DEVNULL,stderr=subprocess.PIPE)
        # Executable bundle containers must be sealed after their nested code.
        for path in sorted(app.rglob('*'),key=lambda p:len(p.parts),reverse=True):
            if path.is_dir() and path.suffix in ('.framework','.bundle','.app'):
                infos=[path/'Contents/Info.plist',path/'Resources/Info.plist']
                if not any(p.is_file() and plistlib.loads(p.read_bytes()).get('CFBundleExecutable') for p in infos):continue
                args=['/usr/bin/codesign','--force','--sign',identity]
                if distribution:args+=['--options','runtime','--timestamp']
                subprocess.run([*args,str(path)],check=True,stdout=subprocess.DEVNULL,stderr=subprocess.PIPE)
        args=['/usr/bin/codesign','--force','--sign',identity]
        if distribution:args+=['--options','runtime','--timestamp']
        subprocess.run([*args,str(app)],check=True)
    subprocess.run(['/usr/bin/codesign','--verify','--deep','--strict',str(app)],check=True)
    print('Signed',len(files),'native files; distribution identity:',distribution)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--app',type=Path,required=True);p.add_argument('--identity',default=os.environ.get('REVIVER_SIGN_IDENTITY','-'));a=p.parse_args();sign(a.app,a.identity)
