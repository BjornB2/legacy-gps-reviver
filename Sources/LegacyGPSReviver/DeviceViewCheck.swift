// SPDX-License-Identifier: GPL-2.0-or-later
import AppKit
import MapKit
import SwiftUI
import LegacyGPSReviverKit

/// Isolated device-page render and footprint checks. No serial or network I/O,
/// no window activation, no real device names or coordinates in the fixture.
enum DeviceViewCheck {
    static func run(path:String) throws {
        UserDefaults.standard.setVolatileDomain(["appLanguage":"nl"],forName:UserDefaults.argumentDomain)
        let model=AppModel()
        model.device=FoundDevice(name:"eMap Software Version 2.90",productID:111,supported:true,capacity:8_388_608,message:"Kaartupload, backup en herstel getest")
        let maps=[
            DeviceMapEntry(id:"fixture-a",name:"Lissabon centrum",size:120_000,allocatedSize:121_856,removable:true,bounds:.init(west:-9.17,south:38.70,east:-9.12,north:38.74)),
            DeviceMapEntry(id:"fixture-b",name:"Omgeving Lissabon en kust",size:2_000_000,allocatedSize:2_002_944,removable:true,bounds:.init(west:-9.40,south:38.60,east:-9.10,north:38.90))
        ]
        model.deviceMaps=DeviceMapInventory(capacity:8_388_608,used:2_128_896,free:6_259_712,sharedBytes:4096,maps:maps,indexHash:"fixture")
        model.showDeviceMaps=true
        model.deviceMapsReadAt=Date(timeIntervalSince1970:1_800_000_000)
        for (suffix,appearance) in [("light",NSAppearance.Name.aqua),("dark",.darkAqua)] {
            let window=NSWindow(contentRect:NSRect(x:0,y:0,width:900,height:1300),styleMask:.borderless,backing:.buffered,defer:false)
            window.isReleasedWhenClosed=false;window.appearance=NSAppearance(named:appearance)
            NSApp.appearance=NSAppearance(named:appearance)
            let host=NSHostingView(rootView:DeviceView(model:model).environment(\.locale,L10n.locale)
                .environment(\.colorScheme,suffix == "light" ? .light : .dark)
                .background(Color(nsColor:.windowBackgroundColor)))
            window.contentView=host;host.frame=NSRect(x:0,y:0,width:900,height:1300)
            host.layoutSubtreeIfNeeded();host.displayIfNeeded()
            RunLoop.current.run(until:Date(timeIntervalSinceNow:0.15))
            guard !window.isVisible,let rep=host.bitmapImageRepForCachingDisplay(in:host.bounds) else {throw AppFailure.message("Device check unexpectedly visible or bitmap missing")}
            host.cacheDisplay(in:host.bounds,to:rep)
            guard let png=rep.representation(using:.png,properties:[:]),png.count>10_000 else {throw AppFailure.message("Empty device-page capture")}
            try png.write(to:URL(fileURLWithPath:path+"-"+suffix+".png"))
            window.close()
        }
        // The upload sheet must keep its outer geometry through serial checks.
        let item=try JSONDecoder().decode(HistoryItem.self,from:Data(#"{"id":"fixture","path":"/tmp/fixture","name":"Lissabon","size":9216,"complete":true,"created":"","origin":"build","state":"built"}"#.utf8))
        let sheet=NSHostingView(rootView:AddMapConfirmation(model:model,item:item))
        let sheetWindow=NSWindow(contentRect:NSRect(x:0,y:0,width:580,height:460),styleMask:.borderless,backing:.buffered,defer:false)
        sheetWindow.isReleasedWhenClosed=false;sheetWindow.contentView=sheet
        for phase in 0..<3 {
            model.busy=phase==0;model.status="Kaartserver benaderen…"
            model.error=phase==2 ? "De kaartset past niet op de datakaart." : nil
            sheet.layoutSubtreeIfNeeded();RunLoop.current.run(until:Date(timeIntervalSinceNow:0.1))
            guard sheet.fittingSize.height==460,sheet.fittingSize.width==580,!sheetWindow.isVisible else {throw AppFailure.message("Upload sheet changed size during checking")}
        }
        if let rep=sheet.bitmapImageRepForCachingDisplay(in:sheet.bounds) {
            sheet.cacheDisplay(in:sheet.bounds,to:rep)
            if let png=rep.representation(using:.png,properties:[:]) {try png.write(to:URL(fileURLWithPath:path+"-upload.png"))}
        }
        sheetWindow.close();model.busy=false;model.error=nil
        // Verify that the MapKit delegate creates an actual interactive badge
        // for device maps rather than treating it as the user's location pin.
        let coordinator=SelectionMap.Coordinator()
        guard let annotation=DeviceMapAnnotation(maps[1]),
              let badge=coordinator.mapView(DrawingMapView(),viewFor:annotation),
              badge.bounds.width>=100,badge.bounds.width<=240,badge.bounds.height>=18,badge.bounds.height<=30 else {throw AppFailure.message("Device-map badge missing")}
        let badgeWindow=NSWindow(contentRect:NSRect(x:0,y:0,width:badge.bounds.width,height:badge.bounds.height),styleMask:.borderless,backing:.buffered,defer:false)
        badgeWindow.isReleasedWhenClosed=false;badgeWindow.contentView=badge
        badge.layoutSubtreeIfNeeded()
        RunLoop.current.run(until:Date(timeIntervalSinceNow:0.1))
        if let rep=badge.bitmapImageRepForCachingDisplay(in:badge.bounds) {
            badge.cacheDisplay(in:badge.bounds,to:rep)
            if let png=rep.representation(using:.png,properties:[:]) {try png.write(to:URL(fileURLWithPath:path+"-map-card.png"))}
        }
        guard !badgeWindow.isVisible else {throw AppFailure.message("Device badge check unexpectedly visible")}
        badgeWindow.close()
        let cluster=MKClusterAnnotation(memberAnnotations:maps.compactMap(DeviceMapAnnotation.init))
        guard let group=coordinator.mapView(DrawingMapView(),viewFor:cluster),
              group.bounds.width>=200,group.bounds.height>50,group.bounds.height<160 else {throw AppFailure.message("Overlapping device maps have no accessible group")}
        let groupWindow=NSWindow(contentRect:NSRect(origin:.zero,size:group.bounds.size),styleMask:.borderless,backing:.buffered,defer:false)
        groupWindow.isReleasedWhenClosed=false;groupWindow.contentView=group
        group.layoutSubtreeIfNeeded();RunLoop.current.run(until:Date(timeIntervalSinceNow:0.1))
        if let rep=group.bitmapImageRepForCachingDisplay(in:group.bounds) {
            group.cacheDisplay(in:group.bounds,to:rep)
            if let png=rep.representation(using:.png,properties:[:]) {try png.write(to:URL(fileURLWithPath:path+"-map-cluster.png"))}
        }
        guard !groupWindow.isVisible else {throw AppFailure.message("Device-map group check unexpectedly visible")}
        groupWindow.close()
        let normal=DeviceMapAreaOverlay.make(for:maps)
        guard normal.count==2 else{throw AppFailure.message("Device map rectangles missing")}
        let crossing=DeviceMapEntry(id:"date-line",name:"Fixture",size:1,allocatedSize:512,removable:true,bounds:.init(west:179.9,south:10,east:-179.9,north:10.1))
        let split=DeviceMapAreaOverlay.make(for:[crossing])
        guard split.count==2,split.allSatisfy({$0.boundingMapRect.width < MKMapRect.world.width/1000}) else{throw AppFailure.message("Device footprint covers the world at the date line")}
        print("HEADLESS DEVICE PASS: light/dark device-page captures; two footprints; antimeridian split; no visible windows")
    }
}
