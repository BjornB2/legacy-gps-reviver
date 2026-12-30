// SPDX-License-Identifier: GPL-2.0-or-later
import AppKit
import SwiftUI
import LegacyGPSReviverKit

enum SnapshotRunner {
    static var started=false
    static func runIfRequested(model: AppModel, openSettings: OpenSettingsAction) {
        let env=ProcessInfo.processInfo.environment
        guard !started,let directory=env["APP_SNAPSHOT"],env["REVIVER_STORE"] != nil else { return }
        started=true
        NSApp.setActivationPolicy(.regular)
        Task {
            do {
                try FileManager.default.createDirectory(atPath:directory,withIntermediateDirectories:true)
                try await Task.sleep(for:.seconds(3))
                let initialSelection=model.selection
                for mode in ["light","dark"] {
                    model.selection=initialSelection
                    NSApp.appearance=NSAppearance(named:mode == "light" ? .aqua : .darkAqua)
                    for page in WorkspacePage.allCases {
                        model.page=page
                        if page == .history {model.selectedID=model.history.first?.id}
                        try await Task.sleep(for:.seconds(1))
                        await capture("\(directory)/\(page.rawValue)-\(mode).png")
                    }
                    model.page = .compose
                    for shape in [SelectionShape.circle,.polygon] {
                        var selection=AreaSelection();selection.shape=shape
                        if shape == .circle {selection.draw(from:GeoPoint(13.42,52.35),to:GeoPoint(13.44,52.36))}
                        else {
                            selection.vertices=[GeoPoint(13.40,52.33),GeoPoint(13.44,52.34),GeoPoint(13.43,52.37),GeoPoint(13.41,52.36)]
                            selection.closed=true
                        }
                        model.selection=selection
                        try await Task.sleep(for:.milliseconds(500))
                        await capture("\(directory)/\(shape.rawValue)-\(mode).png")
                    }
                }
                let main=NSApp.windows.first(where:{$0.canBecomeMain && !$0.isSheet})
                openSettings()
                try await Task.sleep(for:.seconds(1))
                for mode in ["light","dark"] {
                    NSApp.appearance=NSAppearance(named:mode == "light" ? .aqua : .darkAqua)
                    for tab in ["general","sources","connection"] {
                        model.settingsTab=tab
                        try await Task.sleep(for:.milliseconds(500))
                        let window=NSApp.windows.first(where:{$0.isVisible && $0 !== main && !$0.isSheet})
                        await capture("\(directory)/settings-\(tab)-\(mode).png",window:window)
                    }
                }
                fputs("SNAPSHOT done \(directory)\n",stderr)
            } catch { fputs("SNAPSHOT failed: \(error)\n",stderr) }
            NSApp.terminate(nil)
        }
    }
    private static func capture(_ path: String, window selectedWindow: NSWindow? = nil) async {
        guard let window=selectedWindow ?? NSApp.windows.first(where:{$0.canBecomeMain && !$0.isSheet}) else {return}
        if NSApp.isHidden {NSApp.unhideWithoutActivation()}
        NSApp.activate();window.makeKeyAndOrderFront(nil)
        // Activation is asynchronous. Let the run loop make the window key
        // before capturing; inactive controls are intentionally dimmed by macOS.
        try? await Task.sleep(for:.milliseconds(500))
        let process=Process();process.executableURL=URL(fileURLWithPath:"/usr/sbin/screencapture")
        process.arguments=["-x","-o","-l",String(window.windowNumber),path]
        try? process.run();process.waitUntilExit()
        if !FileManager.default.fileExists(atPath:path),let view=window.contentView,
           let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds) {
            view.cacheDisplay(in:view.bounds,to:rep)
            try? rep.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:path))
            fputs("SNAPSHOT fallback \(path)\n",stderr)
        } else {fputs("SNAPSHOT \(path)\n",stderr)}
    }
}

enum SmokeRunner {
    private static func checkDrawing(model: AppModel) async throws {
        func findMap(_ view: NSView) -> DrawingMapView? {
            if let map=view as? DrawingMapView{return map}
            for child in view.subviews {if let map=findMap(child){return map}}
            return nil
        }
        try await Task.sleep(for:.milliseconds(500))
        guard let window=NSApp.windows.first(where:{$0.canBecomeMain}),let content=window.contentView,
              let map=findMap(content) else {throw AppFailure.message("Smoke: kaartvenster ontbreekt")}
        NSApp.activate();window.makeKeyAndOrderFront(nil)
        map.setRegion(.init(center:.init(latitude:52.35,longitude:13.42),latitudinalMeters:7000,longitudinalMeters:9000),animated:false)
        try await Task.sleep(for:.milliseconds(300))
        for shape in [SelectionShape.circle,.rectangle] {
            model.changeShape(shape)
            try await Task.sleep(for:.milliseconds(100))
            guard !map.isScrollEnabled else {throw AppFailure.message("Smoke: kaart kan schuiven tijdens tekenen")}
            let before=GeoPoint(map.centerCoordinate)
            let start=NSPoint(x:map.bounds.midX,y:map.bounds.midY)
            let end=NSPoint(x:start.x+70,y:start.y+50)
            for (index,pair) in [(NSEvent.EventType.leftMouseDown,start),(.leftMouseDragged,end),(.leftMouseUp,end)].enumerated() {
                guard let event=NSEvent.mouseEvent(with:pair.0,location:map.convert(pair.1,to:nil),
                    modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime+Double(index)*0.02,
                    windowNumber:window.windowNumber,context:nil,eventNumber:index,clickCount:1,pressure:1) else {
                    throw AppFailure.message("Smoke: muisgebeurtenis niet aangemaakt")
                }
                window.sendEvent(event)
                try await Task.sleep(for:.milliseconds(40))
            }
            guard model.selection.isReady,model.selection.shape==shape,
                  before.distance(to:GeoPoint(map.centerCoordinate))<0.5 else {
                throw AppFailure.message("Smoke: sleeptekenen \(shape.title) mislukt of kaart verschoof")
            }
        }
        FileHandle.standardOutput.write(Data("SELFTEST PASS: circle and rectangle drag draw without moving map center\n".utf8))
    }
    static func run(model: AppModel) async {
        guard let configPath=ProcessInfo.processInfo.environment["REVIVER_SELF_TEST"],
              ProcessInfo.processInfo.environment["REVIVER_STORE"] != nil else { return }
        do {
            guard !model.locations.isServiceInitialized,!model.locations.isLocating else {
                throw AppFailure.message("Smoke: locatievoorzieningen zijn zonder gebruikersactie gestart")
            }
            let originalSelection=model.selection
            model.centerOnLocation(GeoPoint(4.90,52.37),title:"Locatieproef")
            guard model.ownLocation==GeoPoint(4.90,52.37),model.selection==originalSelection,
                  model.mapTarget?.center.latitude==52.37,!model.locations.isServiceInitialized else {
                throw AppFailure.message("Smoke: locatie centreren wijzigt selectie of vraagt onbedoeld toegang")
            }
            try await checkDrawing(model:model)
            let data=try Data(contentsOf:URL(fileURLWithPath:configPath))
            let recipe=try JSONDecoder().decode(MapRecipe.self,from:data)
            model.apply(recipe)
            guard model.canBuild else { throw AppFailure.message("Smoke: geldige selectie werd niet bouwbaar") }
            let config=try JSONSerialization.jsonObject(with:JSONEncoder().encode(model.recipe)) as! [String:Any]
            await model.run("build",config:config)
            guard model.error == nil,let built=model.built,built.complete,built.size>0 else {
                throw AppFailure.message("Smoke: kaartbouw via UI-model mislukt: \(model.error ?? "geen resultaat")")
            }
            await model.run("list")
            guard let saved=model.history.first(where:{$0.id==built.id}),saved.config != nil else {
                throw AppFailure.message("Smoke: kaartinstellingen niet teruggelezen")
            }
            model.newMap();model.use(saved)
            guard model.name==recipe.name,model.selection.ring == recipe.geometry.map({GeoPoint($0[0],$0[1])}) else {
                throw AppFailure.message("Smoke: gebied of opties zijn niet teruggezet")
            }
            FileHandle.standardOutput.write(Data("SELFTEST PASS: UI-model → worker → clip → compiler → snapshot → history → restore settings; \(built.size) bytes\n".utf8))
            NSApp.terminate(nil)
        } catch {
            FileHandle.standardError.write(Data("SELFTEST FAIL: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
}
