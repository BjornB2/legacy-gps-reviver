#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Package exact upstream sources and this release's source without Git history."""
import argparse,hashlib,importlib.util,io,json,shutil,subprocess,tarfile,tempfile
from pathlib import Path
PROJECT=Path(__file__).resolve().parent.parent
spec=importlib.util.spec_from_file_location('release_runtime',PROJECT/'scripts/package-runtime.py')
helper=importlib.util.module_from_spec(spec);spec.loader.exec_module(helper)

def main():
    p=argparse.ArgumentParser();p.add_argument('--app',type=Path,required=True);p.add_argument('--output',type=Path,required=True);p.add_argument('--version',required=True);a=p.parse_args()
    a.output.mkdir(parents=True,exist_ok=True)
    report={'valid':False,'version':a.version,'errors':[],'sources':[]}
    try:
        lock=json.loads((PROJECT/'packaging/source-lock.json').read_text())
        if not lock.get('distribution_ready') or lock.get('blockers'):raise ValueError('Source catalog has unresolved blockers')
        dirty=subprocess.check_output(['git','status','--porcelain'],cwd=PROJECT,text=True)
        if dirty.strip():raise ValueError('Commit the exact release sources before source packaging')
        cache=Path.home()/'Library/Caches/LegacyGPSReviver/release-downloads'
        with tempfile.TemporaryDirectory(prefix='reviver-sources-') as name:
            root=Path(name)/'LegacyGPSReviver-Sources';root.mkdir()
            (root/'upstream').mkdir();project=root/'project';project.mkdir()
            raw=subprocess.check_output(['git','archive','HEAD'],cwd=PROJECT)
            with tarfile.open(fileobj=io.BytesIO(raw)) as archive:archive.extractall(project,filter='data')
            entries=[]
            for item in lock['sources']:
                if item.get('status')!='pinned':raise ValueError('Unpinned corresponding source: '+item['name'])
                entries.append(item)
                recipe=item.get('build_recipe')
                if recipe and 'url' in recipe and 'sha256' in recipe:
                    entries.append({**recipe,'name':item['name']+'-build-recipe','archive_name':item['name']+'-build-recipe.rb'})
            notice_root=root/'notices';notice_root.mkdir()
            for item in lock.get('notices',[]):
                local=item.get('local_path')
                if local:
                    path=(PROJECT/local).resolve()
                    if not path.is_relative_to(PROJECT) or not path.is_file():raise ValueError('Missing local notice: '+str(local))
                    if item.get('local_sha256') and helper.digest(path)!=item['local_sha256']:raise ValueError('Notice checksum mismatch: '+str(local))
                    shutil.copy2(path,notice_root/path.name)
                elif not item.get('derived_from_archive'):
                    entries.append(item)
            for item in entries:
                if not item.get('url') or not item.get('sha256'):continue
                filename=item.get('archive_name') or item.get('filename') or item['name']+'.txt'
                if Path(filename).name!=filename:raise ValueError('Unsafe source filename')
                downloaded=helper.fetch(item,cache);target=root/'upstream'/filename
                shutil.copyfile(downloaded,target)
                report['sources'].append({'name':item['name'],'file':filename,'sha256':helper.digest(target)})
            shutil.copy2(PROJECT/'packaging/source-lock.json',root/'source-lock.json')
            (root/'README.txt').write_text('Legacy GPS Reviver '+a.version+' corresponding sources.\n\nproject/ contains the exact release source, build and installation scripts.\nupstream/ contains hash-verified original component sources, required patches\nand build recipes. Consult source-lock.json, individual component licenses,\nand project/docs/RELEASING.md. These sources accompany the binary release.\nNo private Git history, user maps, device backups or runtime caches are included.\n')
            output=a.output/'Sources.tar.gz'
            with tarfile.open(output,'w:gz') as archive:archive.add(root,arcname=root.name)
            with tarfile.open(output) as archive:
                names=set(archive.getnames())
                for item in report['sources']:
                    if root.name+'/upstream/'+item['file'] not in names:raise ValueError('Source archive is incomplete')
            report.update(valid=True,archive=output.name,sha256=helper.digest(output))
        notices=PROJECT/'packaging/notices'
        if not notices.is_dir():raise ValueError('Required notices directory missing')
        shutil.copytree(notices,a.app/'Contents/Resources/Licenses/third-party',dirs_exist_ok=True)
        shutil.copy2(PROJECT/'packaging/source-lock.json',a.app/'Contents/Resources/Licenses/source-lock.json')
    except Exception as error:report['valid']=False;report['errors'].append(str(error))
    (a.output/'source-validation.json').write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps({'valid':report['valid'],'errors':report['errors']}))
    raise SystemExit(0 if report['valid'] else 1)

if __name__=='__main__':main()
