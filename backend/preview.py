"""Map-content preview from the compiler input and the actual generated style.
This is not an IMG decoder or an emulator of a particular GPS screen.
SPDX-License-Identifier: GPL-2.0-or-later
"""
import re
import xml.etree.ElementTree as ET
from pathlib import Path
from shapely.geometry import LineString, Polygon
from geometry import tags, selection, world_parts
from styles import label_category


def predicate(expression):
    tokens=re.findall(r"\(|\)|[&|]|(?:[^\s()&|']|'[^']*')+",expression)
    position=0
    def atom():
        nonlocal position
        token=tokens[position];position+=1
        if token=='(':
            test=union()
            if tokens[position]!=')': raise ValueError('Ongeldige stijlvoorwaarde.')
            position+=1;return test
        match=re.fullmatch(r"([^!=~]+)(!=|=|~)(.*)",token)
        if not match: raise ValueError('Onbekende stijlvoorwaarde: '+token)
        key,op,value=match.groups();value=value.strip("'")
        if op=='~':
            pattern=re.compile(value)
            return lambda t: bool(pattern.fullmatch(t.get(key,'')))
        def test(t):
            equal=key in t if value=='*' else t.get(key)==value
            return not equal if op=='!=' else equal
        return test
    def intersection():
        nonlocal position
        tests=[atom()]
        while position<len(tokens) and tokens[position]=='&':
            position+=1;tests.append(atom())
        return lambda t: all(test(t) for test in tests)
    def union():
        nonlocal position
        tests=[intersection()]
        while position<len(tokens) and tokens[position]=='|':
            position+=1;tests.append(intersection())
        return lambda t: any(test(t) for test in tests)
    result=union()
    if position!=len(tokens): raise ValueError('Onvolledige stijlvoorwaarde.')
    return result


def style_rules(path):
    result={}
    for kind in ('lines','polygons','points'):
        rules=[]
        for line in (Path(path)/kind).read_text().splitlines():
            match=re.search(r'\[(0x[0-9a-fA-F]+) resolution (\d+)\]',line)
            if not match: continue
            expression=line[:match.start()].split('{')[0].strip()
            rules.append((predicate(expression),match[1],int(match[2])))
        result[kind]=rules
    return result


def make_preview(source,style,config):
    root=ET.parse(source).getroot()
    nodes={n.get('id'):(float(n.get('lon')),float(n.get('lat'))) for n in root.findall('node')}
    ways={w.get('id'):w for w in root.findall('way')}
    rules=style_rules(style)
    resolution={'overview':20,'balanced':22,'full':24}[config['detail']]
    grid=360/(2**resolution)
    features=[]
    def match(kind,values):
        return next(((code,res) for test,code,res in rules[kind] if test(values)),None)
    def ring(way): return [nodes[n.get('ref')] for n in way.findall('nd')]
    def quantize(coords,closed=False):
        result=[]
        for x,y in coords:
            point=[round(round(x/grid)*grid,8),round(round(y/grid)*grid,8)]
            if not result or point!=result[-1]: result.append(point)
        if closed and result and result[-1]!=result[0]: result.append(result[0])
        return result
    def add(kind,coords,values,holes=()):
        rule=match(kind,values)
        if not rule: return
        if kind=='points': geometry=[list(coords[0])]
        elif kind=='lines':
            geometry=quantize(LineString(coords).simplify(grid/2).coords)
            if len(geometry)<2:return
        else:
            geometry=quantize(coords,True)
            if len(geometry)<4:return
        name=(values.get('name') or values.get('seamark:name') or values.get('ref') or '') if label_category(kind,rule[0]) else ''
        features.append({'kind':kind,'code':rule[0],'resolution':rule[1],
                         'name':name,'coordinates':geometry,
                         'holes':[q for h in holes if len(q:=quantize(h,True))>=4]})
    def pois(coords,values,polygon=False):
        if not match('points',values):return
        if len(coords)==1:point=coords[0]
        else:
            geom=Polygon(coords) if polygon else LineString(coords)
            if geom.is_empty:return
            p=geom.representative_point() if polygon else geom.interpolate(.5,normalized=True)
            point=(p.x,p.y)
        add('points',[point],values)
    for node in root.findall('node'):
        if tags(node): pois([nodes[node.get('id')]],tags(node))
    relation_members=set()
    for rel in root.findall('relation'):
        values=tags(rel)
        if values.get('type')!='multipolygon':continue
        members=rel.findall('member')
        outer=[ring(ways[m.get('ref')]) for m in members if m.get('role')!='inner']
        inner=[ring(ways[m.get('ref')]) for m in members if m.get('role')=='inner']
        for coords in outer:
            add('polygons',coords,values,inner);pois(coords,values,True)
        relation_members.update(m.get('ref') for m in members)
    for ident,way in ways.items():
        values=tags(way)
        if not values or ident in relation_members:continue
        coords=ring(way)
        if len(coords)<2:continue
        closed=len(coords)>=4 and coords[0]==coords[-1]
        # The input has already flattened/cut areas and lines; style determines
        # which of them is renderable, exactly as with the compiler.
        if closed: add('polygons',coords,values)
        add('lines',coords,values);pois(coords,values,closed)
    return {'version':1,'detail':config['detail'],'boundary':config['geometry'],
            'boundaries':[[list(p) for p in part.exterior.coords] for part in world_parts(selection(config))],
            'features':features,'attribution':'© OpenStreetMap contributors · ODbL',
            'description':'Kaartinhoud uit compilerinvoer; geen exacte Garmin-schermweergave.'}
