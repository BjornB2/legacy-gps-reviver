// SPDX-License-Identifier: GPL-2.0-or-later
import AppKit
import SwiftUI
import MapKit
import LegacyGPSReviverKit

/// Captures only an isolated public demo window; never captures the desktop.
/// Foreground capture is explicitly enabled by the invoking environment.
private final class PublicDemoWindow:NSWindow {
    override func constrainFrameRect(_ frameRect:NSRect,to screen:NSScreen?)->NSRect {frameRect}
}

enum PublicDemo {
    static func run(path:String) throws {
        guard ProcessInfo.processInfo.environment["REVIVER_STORE"] == "/tmp/reviver-public-demo",
              ProcessInfo.processInfo.environment["REVIVER_LANGUAGE"] == "en" else {
            throw AppFailure.message("Public demo requires isolated storage and English")
        }
        guard ProcessInfo.processInfo.environment["REVIVER_DEMO_FOREGROUND"] == "1" else {throw AppFailure.message("Foreground demo capture must be explicitly enabled")}
        NSApplication.shared.setActivationPolicy(.regular)
        Task { @MainActor in
            do {try await render(path:path);exit(0)}
            catch {fputs("PUBLIC DEMO FAIL: \(error)\n",stderr);exit(1)}
        }
        // Let SwiftUI own the normal application event loop, including MapKit's
        // rendering and window-update callbacks, while this task captures only
        // the isolated demo window.

    }
    private static func render(path:String) async throws {
        try await Task.sleep(for:.milliseconds(200))
        let root=URL(fileURLWithPath:"/tmp/reviver-public-demo")
        let history=try JSONDecoder().decode([HistoryItem].self,from:Data(contentsOf:root.appendingPathComponent("public-history.json")))
        guard !history.isEmpty,history.allSatisfy({$0.name.hasPrefix("Lisbon") && URL(fileURLWithPath:$0.path).resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path+"/history/") && $0.state == "built" && $0.config?.geometry.allSatisfy({$0.count==2 && (-9.16 ... -9.13).contains($0[0]) && (38.70 ... 38.73).contains($0[1])}) == true}) else {throw AppFailure.message("Demo fixture privacy check failed")}
        let model=AppModel();model.loaded=true;model.history=history;model.selectedID=history.first!.id
        model.ownLocation=nil;model.device=nil;model.ports=[];model.showInspector=true
        guard let config=history.first!.config else {throw AppFailure.message("Missing public map recipe")}
        model.apply(config);model.previewID=history.first!.id
        model.mapPreview=try JSONDecoder().decode(MapPreview.self,from:Data(contentsOf:URL(fileURLWithPath:history.first!.path).appendingPathComponent("preview.json")))
        model.focusSelection();model.status="Kaart gebouwd en bewaard in de geschiedenis."
        let deviceMapDemo=ProcessInfo.processInfo.environment["REVIVER_DEMO_DEVICE_MAPS"] == "1"
        if deviceMapDemo {
            // Deliberately synthetic public inventory, never connected to a GPS.
            let maps=[
                DeviceMapEntry(id:"demo-west",name:"Belém",size:120_000,allocatedSize:121_856,removable:true,bounds:.init(west:-9.225,south:38.692,east:-9.185,north:38.718)),
                DeviceMapEntry(id:"demo-centre",name:"Lisbon centre",size:240_000,allocatedSize:241_664,removable:true,bounds:.init(west:-9.165,south:38.703,east:-9.125,north:38.738)),
                DeviceMapEntry(id:"demo-east",name:"Parque das Nações",size:160_000,allocatedSize:161_792,removable:true,bounds:.init(west:-9.115,south:38.748,east:-9.075,north:38.785))
            ]
            model.device=FoundDevice(name:"eMap Software Version 2.90",productID:111,supported:true,capacity:8_388_608,message:"Kaartupload, backup en herstel getest")
            model.deviceMaps=DeviceMapInventory(capacity:8_388_608,used:530_432,free:7_858_176,sharedBytes:5120,maps:maps,indexHash:"public-demo")
            model.showDeviceMaps=true;model.showInspector=false
            model.selection=AreaSelection();model.mapPreview=nil;model.previewID=nil
            model.mapTarget=MKCoordinateRegion(center:.init(latitude:38.738,longitude:-9.15),latitudinalMeters:15_000,longitudinalMeters:20_000)
            model.mapTargetID=UUID();model.status=""
        }
        NSApp.appearance=NSAppearance(named:ProcessInfo.processInfo.environment["REVIVER_DEMO_DARK"] == "1" ? .darkAqua : .aqua)
        let controller=NSHostingController(rootView:ContentView(model:model).environment(\.locale,L10n.locale).environment(\.controlActiveState,.active).preferredColorScheme(ProcessInfo.processInfo.environment["REVIVER_DEMO_DARK"] == "1" ? .dark : .light))
        let window=PublicDemoWindow(contentRect:NSRect(x:40,y:40,width:1440,height:940),styleMask:[.titled,.resizable],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false;window.contentViewController=controller
        window.title=T(model.page.title)
        window.setFrameOrigin(NSPoint(x:40,y:40))
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        window.setContentSize(NSSize(width:1440,height:940))
        try await Task.sleep(for:.seconds(20))
        controller.view.layoutSubtreeIfNeeded()
        guard model.ownLocation == nil, model.history.allSatisfy({$0.name.hasPrefix("Lisbon")}) else {throw AppFailure.message("Demo privacy gate failed")}
        func capture(_ destination:String) throws {
            let process=Process();process.executableURL=URL(fileURLWithPath:"/usr/sbin/screencapture")
            process.arguments=["-x","-o","-l",String(window.windowNumber),destination]
            try process.run();process.waitUntilExit()
            guard process.terminationStatus==0 else {throw AppFailure.message("Demo window capture failed")}
        }
        NSApp.activate(ignoringOtherApps:true);window.makeKeyAndOrderFront(nil)
        try await Task.sleep(for:.milliseconds(600))
        try capture(path)
        if !deviceMapDemo {
            model.page = .history
            try await Task.sleep(for:.seconds(2))
            try capture(URL(fileURLWithPath:path).deletingLastPathComponent().appendingPathComponent("history.png").path)
        }
        window.orderOut(nil)
        print("PUBLIC DEMO captured in background")
    }
}
