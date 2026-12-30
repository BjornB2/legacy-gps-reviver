// SPDX-License-Identifier: GPL-2.0-or-later
import AppKit
import MapKit
import LegacyGPSReviverKit

nonisolated final class MapPreviewOverlay: NSObject, MKOverlay {
    let preview: MapPreview
    let coordinate: CLLocationCoordinate2D
    let boundingMapRect: MKMapRect
    init(_ preview: MapPreview) {
        self.preview=preview
        let points=(preview.boundaries ?? [preview.boundary]).flatMap{$0}.compactMap(Self.mapPoint)
        boundingMapRect=points.reduce(MKMapRect.null) { $0.union(MKMapRect(origin:$1,size:MKMapSize(width:0,height:0))) }
        coordinate=MKMapPoint(x:boundingMapRect.midX,y:boundingMapRect.midY).coordinate
    }
    static func mapPoint(_ values: [Double]) -> MKMapPoint? {
        guard values.count==2,LocationValidation.isCoordinate(latitude:values[1],longitude:values[0]) else {return nil}
        return MKMapPoint(CLLocationCoordinate2D(latitude:values[1],longitude:values[0]))
    }
}

/// One vector overlay: MapKit supplies camera transforms and clips rendered tiles.
/// Geometry comes from the same clipped input/style as the successful IMG build.
nonisolated final class MapPreviewRenderer: MKOverlayRenderer {
    struct Shape {
        let feature: MapPreview.Feature
        let path: CGPath
        let bounds: CGRect
        let anchor: CGPoint
    }
    private let drawLock=NSLock()
    private var prepared: [Shape]?
    private var boundary: CGPath?
    private func path(_ coords: [[Double]],closed: Bool) -> CGPath {
        let path=CGMutablePath()
        for (index,values) in coords.enumerated() {
            guard let mapPoint=MapPreviewOverlay.mapPoint(values) else {continue}
            let p=point(for:mapPoint)
            if index==0 {path.move(to:p)} else {path.addLine(to:p)}
        }
        if closed {path.closeSubpath()}
        return path
    }
    private func prepare() {
        guard prepared == nil,let overlay=overlay as? MapPreviewOverlay else{return}
        let border=CGMutablePath()
        for ring in overlay.preview.boundaries ?? [overlay.preview.boundary] {border.addPath(path(ring,closed:true))}
        boundary=border
        prepared=overlay.preview.features.map { feature in
            let shape=CGMutablePath()
            shape.addPath(path(feature.coordinates,closed:feature.kind == "polygons"))
            for hole in feature.holes {shape.addPath(path(hole,closed:true))}
            let bounds=feature.kind == "points" ? CGRect(origin:shape.currentPoint,size:.zero) : shape.boundingBoxOfPath
            return Shape(feature:feature,path:shape,bounds:bounds,
                         anchor:feature.kind == "points" ? shape.currentPoint : CGPoint(x:bounds.midX,y:bounds.midY))
        }
    }
    override func draw(_ mapRect: MKMapRect,zoomScale: MKZoomScale,in context: CGContext) {
        drawLock.lock();defer{drawLock.unlock()}
        prepare()
        guard let boundary,let prepared,zoomScale>0 else{return}
        context.saveGState();defer{context.restoreGState()}
        context.addPath(boundary);context.clip(using:.evenOdd)
        context.setFillColor(NSColor(calibratedWhite:0.96,alpha:1).cgColor)
        context.fill(rect(for:mapRect))
        let visible=rect(for:mapRect)
        let resolution=log2(zoomScale)+28
        let shapes=prepared.filter { Double($0.feature.resolution)<=resolution+0.8 &&
            $0.bounds.insetBy(dx:-80/zoomScale,dy:-80/zoomScale).intersects(visible) }
        for shape in shapes where shape.feature.kind == "polygons" {
            let code=shape.feature.code
            let color: NSColor = code == "0x3c" ? NSColor(calibratedRed:0.73,green:0.84,blue:0.90,alpha:1) :
                code == "0x13" ? NSColor(calibratedWhite:0.70,alpha:1) : NSColor(calibratedRed:0.81,green:0.86,blue:0.75,alpha:1)
            context.setFillColor(color.cgColor);context.addPath(shape.path);context.drawPath(using:.eoFill)
        }
        context.setLineCap(.round);context.setLineJoin(.round)
        for shape in shapes where shape.feature.kind == "lines" {
            let code=shape.feature.code
            let water=["0x15","0x1f","0x18","0x1a"].contains(code)
            context.setStrokeColor((water ? NSColor(calibratedRed:0.32,green:0.55,blue:0.70,alpha:1) : NSColor(calibratedWhite:0.35,alpha:1)).cgColor)
            context.setLineWidth((code == "0x01" || code == "0x02" ? 2 : 1)/zoomScale)
            context.setLineDash(phase:0,lengths:code == "0x16" ? [3/zoomScale,3/zoomScale] : [])
            context.addPath(shape.path);context.strokePath()
        }
        context.setLineDash(phase:0,lengths:[])
        for shape in shapes where shape.feature.kind == "points" {
            context.setFillColor(NSColor(calibratedWhite:0.2,alpha:1).cgColor)
            context.fillEllipse(in:CGRect(x:shape.anchor.x-2/zoomScale,y:shape.anchor.y-2/zoomScale,width:4/zoomScale,height:4/zoomScale))
        }
        // Labels are deliberately modest: positions/font are an illustrative
        // preview, not Garmin's device-specific label placement algorithm.
        var occupied: [CGRect]=[]
        for shape in shapes where !shape.feature.name.isEmpty {
            if shape.feature.kind != "points" && resolution<22 {continue}
            let anchor=shape.anchor
            guard visible.contains(anchor) else {continue}
            context.saveGState()
            context.translateBy(x:anchor.x,y:anchor.y);context.scaleBy(x:1/zoomScale,y:-1/zoomScale)
            let text=String(shape.feature.name.prefix(70)) as NSString
            let attrs: [NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:shape.feature.kind == "points" ? 11 : 9),
                                                     .foregroundColor:NSColor(calibratedWhite:0.18,alpha:1)]
            let size=text.size(withAttributes:attrs)
            let screenRect=CGRect(x:anchor.x*zoomScale-size.width/2,y:anchor.y*zoomScale-6,width:size.width,height:14)
            if !occupied.contains(where:{$0.intersects(screenRect)}) {
                occupied.append(screenRect)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current=NSGraphicsContext(cgContext:context,flipped:false)
                text.draw(at:CGPoint(x:-size.width/2,y:-6),withAttributes:attrs)
                NSGraphicsContext.restoreGraphicsState()
            }
            context.restoreGState()
        }
    }
}
