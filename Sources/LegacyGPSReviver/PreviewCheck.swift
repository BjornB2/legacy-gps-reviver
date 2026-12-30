// SPDX-License-Identifier: GPL-2.0-or-later
import AppKit
import MapKit
import LegacyGPSReviverKit

/// Headless rendering verification; exits before any app window is constructed.
enum PreviewCheck {
    static func run(path: String) throws {
        let data=try Data(contentsOf:URL(fileURLWithPath:path))
        let preview=try JSONDecoder().decode(MapPreview.self,from:data)
        guard !preview.features.isEmpty else {throw AppFailure.message("Preview has no features")}
        let overlay=MapPreviewOverlay(preview)
        let renderer=MapPreviewRenderer(overlay:overlay)
        let whole=overlay.boundingMapRect
        for (name,rect) in [("overview",whole),("detail",MKMapRect(x:whole.midX-whole.width/24,y:whole.midY-whole.height/24,width:whole.width/12,height:whole.height/12))] {
            let width=900,height=Int(ceil(900*rect.height/rect.width))
            guard let context=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,
                                        space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {throw AppFailure.message("No bitmap context")}
            context.setFillColor(NSColor.systemPink.cgColor);context.fill(CGRect(x:0,y:0,width:width,height:height))
            let target=renderer.rect(for:rect)
            let scale=min(Double(width)/target.width,Double(height)/target.height)
            context.translateBy(x:0,y:Double(height));context.scaleBy(x:scale,y:-scale)
            context.translateBy(x:-target.minX,y:-target.minY)
            context.clip(to:target)
            renderer.draw(rect,zoomScale:scale,in:context)
            guard let image=context.makeImage(),let pixels=context.data else {throw AppFailure.message("No rendered image")}
            let bytes=pixels.assumingMemoryBound(to:UInt8.self)
            let center=(height/2*width+width/2)*4
            guard !(bytes[center]>220 && bytes[center+1]<100 && bytes[center+2]>100) else {throw AppFailure.message("Preview did not cover its boundary")}
            let bitmap=NSBitmapImageRep(cgImage:image)
            guard let png=bitmap.representation(using:.png,properties:[:]) else {throw AppFailure.message("No PNG")}
            try png.write(to:URL(fileURLWithPath:"/tmp/reviver-preview-\(name).png"))
        }
        print("HEADLESS PREVIEW PASS: \(preview.features.count) styled features; overview/detail rendered without windows")
    }
}
