// Original vector app icon; no third-party imagery. GPL-2.0-or-later.
import AppKit
import Foundation

let destination=CommandLine.arguments[1]
let folder=URL(fileURLWithPath:destination,isDirectory:true)
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
func render(_ pixels: Int) throws -> Data {
    let image=NSImage(size:NSSize(width:1024,height:1024))
    image.lockFocus()
    NSColor(calibratedRed:0.11,green:0.25,blue:0.39,alpha:1).setFill()
    NSBezierPath(roundedRect:NSRect(x:40,y:40,width:944,height:944),xRadius:212,yRadius:212).fill()
    func panel(_ points: [NSPoint], _ color: NSColor) {
        let p=NSBezierPath();p.move(to:points[0]);points.dropFirst().forEach{p.line(to:$0)};p.close();color.setFill();p.fill()
    }
    panel([.init(x:208,y:275),.init(x:400,y:335),.init(x:400,y:752),.init(x:208,y:692)],.init(calibratedWhite:0.93,alpha:1))
    panel([.init(x:400,y:335),.init(x:608,y:275),.init(x:608,y:692),.init(x:400,y:752)],.init(calibratedRed:0.64,green:0.79,blue:0.85,alpha:1))
    panel([.init(x:608,y:275),.init(x:800,y:335),.init(x:800,y:752),.init(x:608,y:692)],.init(calibratedWhite:0.96,alpha:1))
    let path=NSBezierPath();path.move(to:.init(x:270,y:415));path.line(to:.init(x:365,y:535));path.line(to:.init(x:485,y:490));path.line(to:.init(x:680,y:635))
    path.lineWidth=28;path.lineCapStyle = .round;path.lineJoinStyle = .round
    NSColor(calibratedRed:0.18,green:0.51,blue:0.47,alpha:1).setStroke();path.stroke()
    let badge=NSBezierPath(ovalIn:NSRect(x:594,y:146,width:280,height:280))
    NSColor(calibratedRed:0.19,green:0.57,blue:0.48,alpha:1).setFill();badge.fill()
    let arrow=NSBezierPath();arrow.appendArc(withCenter:.init(x:734,y:286),radius:80,startAngle:45,endAngle:320,clockwise:false)
    arrow.lineWidth=24;arrow.lineCapStyle = .round;NSColor.white.setStroke();arrow.stroke()
    panel([.init(x:808,y:215),.init(x:804,y:280),.init(x:745,y:244)],.white)
    image.unlockFocus()
    let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let context=NSGraphicsContext(bitmapImageRep:bitmap)!
    NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=context
    image.draw(in:NSRect(x:0,y:0,width:pixels,height:pixels),from:.zero,operation:.copy,fraction:1)
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using:.png,properties:[:])!
}
for size in [16,32,128,256,512] {
    try render(size).write(to:folder.appendingPathComponent("icon_\(size)x\(size).png"))
    try render(size*2).write(to:folder.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
