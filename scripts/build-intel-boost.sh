#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Build only the two Boost dylibs needed by Osmium, without installing Homebrew.
# Usage: build-intel-boost.sh /path/to/boost-1.92.0 /isolated/Cellar/boost/1.92.0
# Source archive: boost-1.92.0-b2-nodocs.tar.xz
# SHA256: ea7b982002cc9dfbe59b0b217b206f470dc75f3de0bb2973d844118934d82411
# This script expects already verified/extracted source; it does not download.
set -eu
if [ "$#" -ne 2 ]; then
  echo "Usage: $0 BOOST_SOURCE PREFIX" >&2
  exit 2
fi
exec python3 - "$1" "$2" <<'PY'
from pathlib import Path
import concurrent.futures
import json
import shutil
import subprocess
import sys
import tempfile

source=Path(sys.argv[1]).resolve(strict=True)
prefix=Path(sys.argv[2]).absolute()
version=(source/'boost/version.hpp').read_text()
if '#define BOOST_VERSION 109200' not in version:
    raise SystemExit('Expected pinned Boost 1.92.0 source')
lib=prefix/'lib'
if lib.exists():
    raise SystemExit('Refusing to overwrite an existing library directory')
lib.mkdir(parents=True)
base=['-arch','x86_64','-mmacosx-version-min=26.0','-O2','-fPIC','-I'+str(source)]
commands=[]
with tempfile.TemporaryDirectory(prefix='reviver-intel-boost-') as temporary:
    objects=Path(temporary)
    def compile_one(item):
        library,path=item
        obj=objects/(library+'-'+path.stem+'.o')
        args=['/usr/bin/clang' if path.suffix=='.c' else '/usr/bin/clang++',*base]
        if path.suffix!='.c':args+=['-std=c++17']
        args+=['-DBOOST_'+library.upper()+'_DYN_LINK=1','-DBOOST_'+library.upper()+'_NO_LIB=1',
               '-c',str(path),'-o',str(obj)]
        subprocess.run(args,check=True)
        return library,obj,args
    sources=[('container',source/'libs/container/src/alloc_lib.c')]
    for library in ('container','program_options'):
        sources.extend((library,path) for path in sorted((source/'libs'/library/'src').glob('*.cpp')))
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        results=list(pool.map(compile_one,sources))
    for library in ('container','program_options'):
        destination=lib/('libboost_'+library+'.dylib')
        args=['/usr/bin/clang++','-arch','x86_64','-mmacosx-version-min=26.0','-dynamiclib',
              '-install_name','@loader_path/'+destination.name,
              *[str(obj) for key,obj,_ in results if key==library]]
        if library=='program_options':args+=[str(lib/'libboost_container.dylib')]
        args+=['-o',str(destination)]
        subprocess.run(args,check=True)
        commands.append(args)
    # Store generic paths for redistribution rather than personal build paths.
    def portable(value):
        return value.replace(str(source),'${BOOST_SOURCE}').replace(str(prefix),'${PREFIX}').replace(str(objects),'${OBJECTS}')
    metadata={'version':'1.92.0','architecture':'x86_64','deployment_target':'26.0',
              'source_sha256':'ea7b982002cc9dfbe59b0b217b206f470dc75f3de0bb2973d844118934d82411',
              'compile':[[portable(arg) for arg in args] for _,_,args in results],
              'link':[[portable(arg) for arg in args] for args in commands]}
    (prefix/'build-provenance.json').write_text(json.dumps(metadata,indent=2)+'\n')
shutil.copy2(source/'LICENSE_1_0.txt',prefix/'LICENSE_1_0.txt')
print('Built Boost 1.92.0 program_options and container for x86_64 in',prefix)
PY
