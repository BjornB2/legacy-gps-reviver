"""One-off migration of display text; stable tags/identifiers remain unchanged."""
from pathlib import Path
import re
from collect import swift_strings
ROOT=Path(__file__).resolve().parents[2]
CALLS={'Text','Label','Button','Toggle','Picker','Section','TextField','LabeledContent','GroupBox','Menu','CommandMenu','Link','ContentUnavailableView','navigationTitle','help','accessibilityLabel','accessibilityHelp','setAccessibilityLabel','setAccessibilityHelp'}
RAW=re.compile(r'^(?:item\.name|item\.id|model\.port|port|file|name|model\.sourceFile|text|path|URL\()')

def migrate(path):
    text=path.read_text();strings={a:b for a,b,key in swift_strings(text)};edits=[]
    def arguments(start):
        items=[];part=start;depth=0;i=start
        while i<len(text):
            if i in strings:i=strings[i];continue
            c=text[i]
            if c in '([{':depth+=1
            elif c in ')]}':
                if depth==0:
                    items.append((part,i));return items
                depth-=1
            elif c==',' and depth==0:items.append((part,i));part=i+1
            i+=1
        return []
    for match in re.finditer(r'\b([A-Za-z]+)\(',text):
        call=match.group(1)
        if call not in CALLS:continue
        if any(a<match.start()<b for a,b in strings.items()):continue
        args=arguments(match.end())
        for index,(a,b) in enumerate(args):
            value=text[a:b];stripped=value.strip()
            if index==0 and not re.match(r'^\w+\s*:',stripped):pass
            elif call=='LabeledContent' and stripped.startswith('value:'):
                offset=value.index('value:')+6;a+=offset;value=text[a:b];stripped=value.strip()
            else:continue
            if not stripped or stripped.startswith('T(') or RAW.match(stripped):continue
            left=a+len(value)-len(value.lstrip());right=b-len(value)+len(value.rstrip())
            edits.append((left,right,'T('+stripped+')'))
    for a,b,value in sorted(set(edits),reverse=True):text=text[:a]+value+text[b:]
    # Native panels/alerts do not consult SwiftUI's environment.
    text=re.sub(r'((?:alert|panel)\.(?:messageText|informativeText|message)\s*=)([^\n;]+)',lambda m:m[1]+'T('+m[2].strip()+')',text)
    text=re.sub(r'(addButton\(withTitle:)("(?:[^"\\]|\\.)*")',r'\1T(\2)',text)
    text=text.replace('.number.precision(','.number.locale(L10n.locale).precision(')
    path.write_text(text)
for path in (ROOT/'Sources/LegacyGPSReviver').glob('*.swift'):
    if path.stem not in ('Snapshot','PreviewCheck','SelectionCheck'):migrate(path)
