#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Remove unusable build-machine rpaths from bundled runtimes; re-sign afterward.

Actual external absolute library dependencies are errors, never silently removed.
All files are inspected before any binary is modified.
"""
import argparse
from pathlib import Path
import re
import subprocess

MAGIC={bytes.fromhex(value) for value in ('feedface','cefaedfe','feedfacf','cffaedfe','cafebabe','bebafeca','cafebabf','bfbafeca')}


def system(path):
    return path.startswith(('/usr/lib/','/System/Library/'))


def native(path):
    with path.open('rb') as source:
        return source.read(4) in MAGIC


def run(*args):
    return subprocess.check_output([str(arg) for arg in args],text=True,stderr=subprocess.PIPE,timeout=60)


def load_commands(text):
    result=[]
    for block in re.split(r'^Load command \d+\s*$',text,flags=re.MULTILINE):
        kind=re.search(r'^\s*cmd (LC_\w+)\s*$',block,re.MULTILINE)
        if not kind:continue
        command=kind.group(1)
        if command=='LC_RPATH':
            value=re.search(r'^\s*path (.*?) \(offset \d+\)\s*$',block,re.MULTILINE)
        elif command.endswith('_DYLIB') or command=='LC_LOAD_DYLINKER':
            value=re.search(r'^\s*name (.*?) \(offset \d+\)\s*$',block,re.MULTILINE)
        else:continue
        if not value:raise RuntimeError('Cannot parse '+command)
        result.append((command,value.group(1)))
    return result


def relocate(app):
    app=app.resolve(strict=True)
    runtimes=app/'Contents/Resources/runtimes'
    if not runtimes.is_dir():raise RuntimeError('Missing runtimes directory')
    plans=[];seen=set()
    for entry in sorted(runtimes.rglob('*')):
        if not entry.is_file():continue
        path=entry.resolve()
        if not path.is_relative_to(app):raise RuntimeError(f'Runtime symlink escapes app: {entry}')
        if path in seen or not native(path):continue
        seen.add(path)
        commands=load_commands(run('/usr/bin/otool','-l',path))
        bad=[value for kind,value in commands if kind!='LC_ID_DYLIB' and kind!='LC_RPATH'
             and value.startswith('/') and not system(value)]
        if bad:raise RuntimeError(f'External library dependencies in {entry}: {bad}')
        rpaths=sorted({value for kind,value in commands if kind=='LC_RPATH' and value.startswith('/') and not system(value)})
        identities={value for kind,value in commands if kind=='LC_ID_DYLIB' and value.startswith('/')}
        plans.append((path,rpaths,bool(identities)))
    changes=[]
    for path,rpaths,identity in plans:
        arguments=[]
        for value in rpaths:arguments.extend(['-delete_rpath',value])
        if identity:arguments.extend(['-id','@rpath/'+path.name])
        if not arguments:continue
        path.chmod(path.stat().st_mode | 0o200)
        run('/usr/bin/install_name_tool',*arguments,path)
        changes.append({'file':str(path.relative_to(app)),'removedRpaths':rpaths,'normalizedID':identity})
    print(f'Inspected {len(plans)} runtime Mach-O files; updated {len(changes)}. Re-sign the app before use.')
    for change in changes:print(change)
    return changes


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--app',type=Path,required=True)
    args=parser.parse_args()
    try:relocate(args.app)
    except (OSError,RuntimeError,subprocess.SubprocessError) as error:parser.exit(1,f'relocate-runtimes: {error}\n')
