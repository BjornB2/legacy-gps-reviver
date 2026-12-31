#!/usr/bin/env python3
"""Generate synthetic, individually identifiable Garmin label-type fixtures.

No network or serial operations. Coordinates come from a supplied JSON file.
Outputs are fictional test data, never a navigation chart.
SPDX-License-Identifier: GPL-2.0-or-later
"""
import argparse
import json
import math
from pathlib import Path
import xml.etree.ElementTree as ET

TYPES = [
 ('R01','lines','0x01','Autoweg','Roads'),
 ('R02','lines','0x02','Hoofdweg','Roads'),
 ('R06','lines','0x06','Straat','Roads'),
 ('R07','lines','0x07','Dienstweg / pad','Roads'),
 ('P2A00','points','0x2a00','Horeca','Points of Interest'),
 ('P2C00','points','0x2c00','Plaatsnaam','Points of Interest'),
 ('P2E00','points','0x2e00','Winkel','Points of Interest'),
 ('P2F00','points','0x2f00','Brug / sluis / baken','Points of Interest'),
 ('P2F08','points','0x2f08','Station','Points of Interest'),
 ('P2F09','points','0x2f09','Haven / ligplaats','Points of Interest'),
 ('P2F0B','points','0x2f0b','Parkeren','Points of Interest'),
 ('G6505','points','0x6505','Geografische kanaalnaam','Landcover? onbevestigd'),
 ('G6512','points','0x6512','Geografische stroomnaam','Landcover? onbevestigd'),
 ('A13','polygons','0x13','Gebouw','Landcover? onbevestigd'),
 ('A17','polygons','0x17','Park / gras','Landcover? onbevestigd'),
 ('A3C','polygons','0x3c','Vijver / meer','Niet schakelbaar gemeld'),
 ('A50','polygons','0x50','Bos','Landcover? onbevestigd'),
 ('A51','polygons','0x51','Moeras (extra controle)','Landcover? controletype'),
 ('G6513','points','0x6513','Moerasnaam (extra controle)','Landcover? controletype'),
]

def generate(center,out):
 out.mkdir(parents=True,exist_ok=True)
 lat,lon=center['latitude'],center['longitude']
 root=ET.Element('osm',version='0.6',generator='Legacy GPS Reviver FICTIONAL LABEL TEST')
 counter=0
 def node(x,y,tags=None):
  nonlocal counter
  counter+=1
  n=ET.SubElement(root,'node',id=str(counter),version='1',lat=f'{lat+y/111320:.8f}',lon=f'{lon+x/(111320*math.cos(math.radians(lat))):.8f}')
  for k,v in (tags or {}).items():ET.SubElement(n,'tag',k=k,v=v)
  return str(counter)
 style={kind:[] for kind in ('lines','points','polygons')}
 layout=[]
 for index,(label,kind,code,meaning,intended) in enumerate(TYPES):
  row,col=divmod(index,3);x=(col-1)*260;y=(3-row)*170
  tags={'reviver:test':label,'name':label}
  if kind=='points':node(x,y,tags)
  else:
   coords=[(x-85,y),(x+85,y)] if kind=='lines' else [(x-85,y-45),(x+85,y-45),(x+85,y+45),(x-85,y+45)]
   refs=[node(*p) for p in coords]
   if kind=='polygons':refs.append(refs[0]);tags['area']='yes'
   counter+=1;w=ET.SubElement(root,'way',id=str(counter),version='1')
   for ref in refs:ET.SubElement(w,'nd',ref=ref)
   for k,v in tags.items():ET.SubElement(w,'tag',k=k,v=v)
  style[kind].append(f"reviver:test={label} {{ name '${{name}}' }} [{code} resolution 16]")
  layout.append({'label':label,'kind':kind,'type':code,'meaning':meaning,'intended':intended,'row':row+1,'column':col+1,'extraControl':index>=17})
 ET.ElementTree(root).write(out/'fictional.osm',encoding='utf-8',xml_declaration=True)
 folder=out/'style';folder.mkdir(exist_ok=True)
 for kind,rules in style.items():(folder/kind).write_text('\n'.join(rules)+'\n')
 (folder/'version').write_text('0\n');(folder/'info').write_text('summary=FICTIONAL EMAP LABEL TEST\nversion=1\n');(folder/'relations').write_text('')
 (out/'layout.json').write_text(json.dumps({'fictional':True,'objects':layout},indent=2))
 lines=['# Fictieve eMap-labeltest','', 'Geen navigatiekaart. 17 gebruikte objecttypen en 2 extra moerascontroles.','', 'Leesvolgorde: links naar rechts, van noord naar zuid. Labels zijn bewust alleen codes.','', '| Rij | Links | Midden | Rechts |','|---|---|---|---|']
 for row in range(7):lines.append('| '+str(row+1)+' | '+' | '.join([v['label'] for v in layout if v['row']==row+1]+['']*(3-len([v for v in layout if v['row']==row+1])))+' |')
 lines+=['','## Betekenis en bedoeld gedrag','', '| Label | Type | Onderdeel | Bedoelde instelling, nog te testen |','|---|---|---|---|']
 for item in layout:lines.append(f"| {item['label']} | {item['kind']} `{item['type']}` | {item['meaning']} | {item['intended']} |")
 lines+=['','## Testvolgorde','', 'Houd dezelfde zoomstand en Detail op Most. Houd de tekstgrootte gelijk. Zet telkens de labeltekst op None of Off en niet alleen een Zoom-grens. Laat de kaart na elke wijziging hertekenen.','', '1. Basis: Roads, Points of Interest, Waypoints en Landcover allemaal aan. Noteer welke codes zichtbaar zijn. Zoom verder in als een code al in deze basis ontbreekt; een ontbrekende basiscode bewijst geen werking van een schakelaar.', '2. Zet alleen Roads uit. Noteer welke basislabels verdwijnen. Zet Roads terug aan.', '3. Zet alleen Points of Interest uit. Noteer welke basislabels verdwijnen. Zet het terug aan.', '4. Zet alleen Landcover uit. Noteer welke basislabels verdwijnen. Zet het terug aan.', '5. Zet alleen Waypoints uit. Noteer welke basislabels verdwijnen. Zet het terug aan.', '6. Zet alle vier uit. Noteer welke codes desondanks zichtbaar blijven.','', 'Informatie over Waypoints: deze kaart maakt geen gebruikerswaypoints aan. Deze controle bevestigt of de kaartlabels onafhankelijk blijven van die instelling.','', '| Test | Codes die verdwijnen / zichtbaar blijven |','|---|---|','| Basis: alle vier aan | zichtbaar: |','| Alleen Roads uit | verdwenen: |','| Alleen POI uit | verdwenen: |','| Alleen Landcover uit | verdwenen: |','| Alleen Waypoints uit | verdwenen: |','| Alle vier uit | nog zichtbaar: |']
 (out/'TESTINSTRUCTIES.md').write_text('\n'.join(lines)+'\n')
 print(f'Generated {len(layout)} fictional labeled objects, without network or device access.')

if __name__=='__main__':
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--position-jsonl',required=True,type=Path);p.add_argument('--output',required=True,type=Path);a=p.parse_args()
 positions=[v for line in a.position_jsonl.read_text().splitlines() if (v:=json.loads(line)).get('event')=='position']
 if not positions:raise SystemExit('No GPS position in supplied file')
 generate(positions[-1],a.output)
