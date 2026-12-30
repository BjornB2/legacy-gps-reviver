"""Read/write Apple's UTF-8 Localizable.strings format for localization work."""
import json,re
from pathlib import Path

def read(path):
    text=Path(path).read_text()
    return {json.loads(a):json.loads(b) for a,b in re.findall(r'("(?:[^"\\]|\\.)*")\s*=\s*("(?:[^"\\]|\\.)*")\s*;',text)}

def write(path,values):
    path=Path(path);path.parent.mkdir(parents=True,exist_ok=True)
    path.write_text('// SPDX-License-Identifier: GPL-2.0-or-later\n'+''.join(json.dumps(k,ensure_ascii=False)+' = '+json.dumps(v,ensure_ascii=False)+';\n' for k,v in sorted(values.items())))
