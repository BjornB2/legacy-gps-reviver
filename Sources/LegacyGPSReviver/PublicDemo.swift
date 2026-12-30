// SPDX-License-Identifier: GPL-2.0-or-later
import AppKit
import SwiftUI
import MapKit
import LegacyGPSReviverKit

/// Renders only an isolated public demo. Never orders a window on screen.
enum PublicDemo {
    static func run(path:String) throws {
        guard ProcessInfo.processInfo.environment["REVIVER_STORE"] == "/tmp/reviver-public-demo",
              ProcessInfo.processInfo.environment["REVIVER_LANGUAGE"] == "en" else {
            throw AppFailure.message("Public demo requires isolated storage and English")
        }
        NSApplication.shared.setActivationPolicy(.prohibited)
        let model=AppModel();model.loaded=true;model.name="Lisbon demo"
        model.ownLocation=nil;model.device=nil;model.history=[];model.ports=[]
        model.selection.draw(from:GeoPoint(-9.18,38.69),to:GeoPoint(-9.10,38.75))
        model.mapTarget=MKCoordinateRegion(center:.init(latitude:38.72,longitude:-9.14),latitudinalMeters:10500,longitudinalMeters:12500)
        let view=NSHostingView(rootView:ContentView(model:model).environment(\.locale,L10n.locale).preferredColorScheme(.light))
        let window=NSWindow(contentRect:NSRect(x:-10000,y:-10000,width:1440,height:940),styleMask:[.titled,.resizable],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false;window.contentView=view
        view.frame=NSRect(x:0,y:0,width:1440,height:940)
        let end=Date().addingTimeInterval(12)
        while Date()<end {RunLoop.main.run(until:Date().addingTimeInterval(0.1))}
        view.layoutSubtreeIfNeeded()
        guard !window.isVisible, model.ownLocation == nil, model.history.isEmpty else {throw AppFailure.message("Demo privacy gate failed")}
        guard let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) else {throw AppFailure.message("No offscreen bitmap")}
        view.cacheDisplay(in:view.bounds,to:bitmap)
        guard let data=bitmap.representation(using:.png,properties:[:]) else {throw AppFailure.message("No PNG")}
        try data.write(to:URL(fileURLWithPath:path))
        print("PUBLIC DEMO rendered offscreen")
    }
}
