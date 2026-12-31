// SPDX-License-Identifier: GPL-2.0-or-later
import AppKit
import LegacyGPSReviverKit

/// Offline integration of the real build and assembly workers; no GPS APIs.
enum MapSetBuildCheck {
    static func run() throws {
        let env=ProcessInfo.processInfo.environment
        guard let store=env["REVIVER_STORE"],store.hasPrefix("/tmp/") || store.hasPrefix("/private/tmp/") || store.hasPrefix(NSTemporaryDirectory()),
              let python=env["REVIVER_PYTHON"],python.contains(".venv/") else {throw AppFailure.message("Offline build check requires temporary store and explicit venv Python")}
        func check(_ value:Bool,_ message:String) throws {if !value {throw AppFailure.message(message)}}
        let model=AppModel();model.port="";model.mapSet=MapSetDraft();model.selectedMapSetEntryID=nil
        let fixture=model.root.appendingPathComponent("lisbon-fixture.osm")
        try """
        <?xml version="1.0" encoding="UTF-8"?>
        <osm version="0.6" generator="offline-check">
        <node id="1" lat="38.7101" lon="-9.1499"/><node id="2" lat="38.7109" lon="-9.1491"/>
        <node id="3" lat="38.7121" lon="-9.1479"/><node id="4" lat="38.7129" lon="-9.1471"/>
        <node id="5" lat="38.7105" lon="-9.1495"><tag k="place" v="village"/><tag k="name" v="Fixture west"/></node>
        <node id="6" lat="38.7125" lon="-9.1475"><tag k="place" v="village"/><tag k="name" v="Fixture east"/></node>
        <way id="10"><nd ref="1"/><nd ref="2"/><tag k="highway" v="residential"/><tag k="name" v="Fixture west road"/></way>
        <way id="11"><nd ref="3"/><nd ref="4"/><tag k="highway" v="residential"/><tag k="name" v="Fixture east road"/></way>
        </osm>
        """.write(to:fixture,atomically:true,encoding:.utf8)
        for index in 0..<2 {
            model.addMapSetRectangle();model.name="Lisbon fixture \(index+1)"
            var area=AreaSelection();let delta=Double(index)*0.002
            area.draw(from:GeoPoint(-9.15+delta,38.71+delta),to:GeoPoint(-9.149+delta,38.711+delta))
            model.sourceFile=fixture.path;model.sourceMode="overpass";model.refresh=false;model.categories=InfoCategory.defaultSelection
            model.updateSelection(area);model.persist()
        }
        func build() throws {
            model.error=nil;model.buildMapSet()
            let deadline=Date(timeIntervalSinceNow:30)
            var previous=0.0
            while (model.busy || model.mapSetPipelineActive) && Date()<deadline {
                if let progress=model.mapSetBuildProgress {
                    try check(progress>=previous && progress<=1,"Whole-set progress moved backwards")
                    previous=progress
                }
                RunLoop.current.run(until:Date(timeIntervalSinceNow:0.01))
            }
            try check(!model.busy && !model.mapSetPipelineActive,"Offline build timed out")
            try check(model.error==nil,"Offline build failed: \(model.error ?? "")")
            try check(model.mapSetPreparedID != nil && (model.mapSetTotalSize ?? 0)>0,"Missing assembled card")
            try check(model.port.isEmpty && model.process==nil && model.device==nil,"Offline build touched device state")
            let cardURL=model.root.appendingPathComponent("history/\(model.mapSetPreparedID!)/card.json")
            let card=try JSONSerialization.jsonObject(with:Data(contentsOf:cardURL)) as? [String:Any]
            let members=card?["mapSetEntries"] as? [[String:Any]]
            try check(members?.count==model.mapSet.activeEntries.count,"Prepared card provenance does not match staged entries")
            if model.mapSet.activeEntries.isEmpty {try check(card?["emptyCard"] as? Bool==true,"Empty-card sentinel missing")}

        }
        try build()
        let snapshots=model.mapSet.entries.compactMap(\.snapshotID)
        try check(snapshots.count==2 && Set(snapshots).count==2,"Build did not create independent snapshots")
        for id in snapshots {
            let url=model.root.appendingPathComponent("history/\(id)/preview.json")
            let data=try Data(contentsOf:url)
            _=try JSONDecoder().decode(MapPreview.self,from:data)
        }
        let originalEntries=model.mapSet.activeEntries
        let actualMaps=originalEntries.map {entry in
            DeviceMapEntry(id:model.mapSetPreparedEntryMapIDs[entry.id]!.first!,name:entry.name,
                size:model.mapSetEntrySize(entry) ?? 0,allocatedSize:model.mapSetEntrySize(entry) ?? 0,removable:true,bounds:entry.bounds)
        }
        let imported=AppModel();imported.port="";imported.history=model.history
        let total=model.mapSetTotalSize!
        imported.applyLoadedMapSet(DeviceMapInventory(capacity:8_388_608,used:total,free:8_388_608-total,sharedBytes:0,maps:actualMaps,indexHash:"fixture"),baseline:model.mapSetPreparedID!)
        try check(imported.mapSet.activeEntries.count==2 && imported.mapSet.activeEntries.allSatisfy{$0.recipe != nil},"Existing map recipes were not recovered from matching tile hashes")
        imported.selectMapSetEntry(imported.mapSet.entries[0].id);imported.categories.insert("buildings");imported.persist()
        try check(imported.mapSet.entries[0].snapshotID==nil && imported.mapSet.entries[1].snapshotID != nil,"Existing map layer change affected another map")
        let prepared=model.mapSetPreparedID
        model.selectMapSetEntry(model.mapSet.entries[0].id);model.name="Lisbon renamed fixture";model.persist()
        try check(model.mapSet.entries.compactMap(\.snapshotID)==snapshots,"Rename invalidated geometry snapshot")
        try build()
        try check(model.mapSet.entries.compactMap(\.snapshotID)==snapshots && model.mapSetPreparedID != prepared,"Reassembly did not reuse snapshots")
        model.removeMapSetEntry(model.mapSet.entries[1].id);try build()
        try check(model.mapSet.activeEntries.count==1,"Staged removal lost remaining map")
        model.removeMapSetEntry(model.mapSet.entries[0].id);try build()
        try check(model.mapSet.activeEntries.isEmpty,"Empty card assembly retained maps")
        print("HEADLESS MAP SET BUILD PASS: offline builds, previews, snapshot reuse after rename, staged removal, empty-card assembly; no GPS")
    }
}
