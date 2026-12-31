// SPDX-License-Identifier: GPL-2.0-or-later
// Decode actual Garmin IMG object types and labels with mkgmap MapReader.
import uk.me.parabola.imgfmt.app.map.MapReader;
import uk.me.parabola.imgfmt.app.trergn.*;
public class LabelAudit {
 static boolean includeUnlabelled=false;
 static String safe(String s){return s.replace("\\","\\\\").replace("\t","\\t").replace("\n","\\n").replace("\r","\\r");}
 static void row(String kind,int level,MapObject o){
  if(o.getLabel()==null)return;
  String s=o.getLabel().getText(); if(s==null)s=""; if(s.isEmpty()&&!includeUnlabelled)return;
  System.out.printf("%d\t%s\t0x%04x\t%s%n",level,kind,o.getType(),safe(s));
 }
 public static void main(String[] args)throws Exception{
  includeUnlabelled=args.length>1&&args[1].equals("--all");
  try(MapReader r=new MapReader(args[0])){
   System.out.println("level\tkind\ttype\tlabel");
   for(Zoom z:r.getLevels()){
    int level=z.getLevel();
    for(Point o:r.pointsForLevel(level,true))row("point",level,o);
    for(Polyline o:r.linesForLevel(level))row("line",level,o);
    for(Polygon o:r.shapesForLevel(level,true))row("polygon",level,o);
   }
  }
 }
}
