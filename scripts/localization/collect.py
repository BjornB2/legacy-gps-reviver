"""Collect human-readable literals; interpolation becomes positional placeholders."""
import ast,json,re
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]

def swift_strings(text):
    found=[]
    def string(i):
        start=i;i+=1;out='';count=0
        while i<len(text):
            c=text[i]
            if c=='"':
                found.append((start,i+1,out));return i+1,out
            if c=='\\' and i+1<len(text):
                if text[i+1]=='(':
                    depth=1;i+=2
                    while i<len(text) and depth:
                        if text[i]=='"':i,_=string(i);continue
                        if text[i]=='(':depth+=1
                        elif text[i]==')':depth-=1
                        i+=1
                    out+='{'+str(count)+'}';count+=1;continue
                out+= {'n':'\n','t':'\t','r':'\r'}.get(text[i+1],text[i+1]);i+=2;continue
            out+=c;i+=1
        return i,out
    i=0
    while i<len(text):
        if text.startswith('//',i):
            e=text.find('\n',i);i=e if e>=0 else len(text)
        elif text[i]=='"':i,_=string(i)
        else:i+=1
    return found

def template(node):
    if isinstance(node,ast.Constant) and isinstance(node.value,str):return node.value
    if isinstance(node,ast.JoinedStr):
        parts=[];count=0
        for value in node.values:
            if isinstance(value,ast.Constant):parts.append(value.value)
            elif isinstance(value,ast.FormattedValue):parts.append('{'+str(count)+'}');count+=1
        return ''.join(parts)

def human(value):
    if not value or value.isspace() or value.startswith(('http','/','--','<','name=*','name!=','summary=','[out:')):return False
    if len(value)>1200:return False
    return bool(re.search(r'[A-Za-zÀ-ÿ]',value) and (re.search(r'\s',value) or (value[0].isupper() and not value.isupper())))

def main():
    keys=set()
    for path in list((ROOT/'Sources/LegacyGPSReviver').glob('*.swift'))+[ROOT/'Sources/LegacyGPSReviverKit/MapRecipe.swift']:
        if path.stem in ('Snapshot','PreviewCheck','SelectionCheck'):continue
        for a,b,key in swift_strings(path.read_text()):
            if human(key) and not key.startswith(('HEADLESS ','Smoke:')):keys.add(key)
    for path in (ROOT/'backend').glob('*.py'):
        if path.name.startswith('test_') or path.name in ('preview.py','styles.py'):continue
        tree=ast.parse(path.read_text())
        parents={child:node for node in ast.walk(tree) for child in ast.iter_child_nodes(node)}
        for node in ast.walk(tree):
            if isinstance(node,ast.Constant) and isinstance(parents.get(node),ast.JoinedStr):continue
            parent=parents.get(node)
            if isinstance(parent,ast.Expr) and isinstance(node,ast.Constant):continue
            value=template(node)
            if value and human(value) and '\n' not in value:keys.add(value)
    keys=sorted(keys)
    (ROOT/'scripts/localization/keys.json').write_text(json.dumps(keys,ensure_ascii=False,indent=2))
    for i,key in enumerate(keys):print(f'{i}: {key}')

if __name__=='__main__':main()
