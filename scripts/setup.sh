#!/bin/zsh
set -euo pipefail
project=${0:A:h:h}
python=${REVIVER_PYTHON_BOOTSTRAP:-}
if [[ -z "$python" ]]; then
    for candidate in /opt/homebrew/bin/python3.14 /usr/local/bin/python3.14; do
        if [[ -x "$candidate" ]]; then python="$candidate"; break; fi
    done
fi
[[ -x "$python" ]] || { echo 'Install Python 3.14 first: brew install python@3.14'; exit 1; }
"$python" -m venv "$project/.venv"
"$project/.venv/bin/python" -m pip install -r "$project/backend/requirements-lock.txt"
"$project/.venv/bin/python" - "$project" <<'PY'
from pathlib import Path
import hashlib,sys,urllib.request,zipfile,io,shutil
project=Path(sys.argv[1]);dest=project/'tools/mkgmap'
if not (dest/'mkgmap.jar').exists():
    url='https://www.mkgmap.org.uk/download/mkgmap-r4924.zip'
    data=urllib.request.urlopen(url,timeout=90).read()
    wanted='b2170799b61a95d4fc258e8e4fb4e21396809e0390789178f94c77109f8e0d84'
    if hashlib.sha256(data).hexdigest()!=wanted: raise SystemExit('mkgmap checksum mismatch')
    dest.mkdir(parents=True,exist_ok=True)
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        for item in archive.infolist():
            parts=Path(item.filename).parts[1:]
            if not parts or item.is_dir(): continue
            target=dest.joinpath(*parts)
            if dest.resolve() not in target.resolve().parents: raise SystemExit('Unsafe archive path')
            target.parent.mkdir(parents=True,exist_ok=True)
            with archive.open(item) as src,target.open('wb') as out: shutil.copyfileobj(src,out)
    print('mkgmap r4924 installed and checksum verified')
PY
echo 'Ready. Build with scripts/build.sh; Java 17 and osmium-tool are required for map compilation and local PBF extraction.'
