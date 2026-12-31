// SPDX-License-Identifier: GPL-2.0-or-later
import AppKit
import SwiftUI
import LegacyGPSReviverKit

/// Local draft-only integration check. Never invokes a worker or serial API.
enum MapSetCheck {
    static func run(path:String) throws {
        let env=ProcessInfo.processInfo.environment
        guard let store=env["REVIVER_STORE"],
              store.hasPrefix("/tmp/") || store.hasPrefix(NSTemporaryDirectory()) || store.hasPrefix("/private/tmp/") else {
            throw AppFailure.message("Map-set check requires an isolated temporary REVIVER_STORE")
        }
        func require(_ value:Bool,_ message:String) throws {if !value {throw AppFailure.message(message)}}
        let model=AppModel()
        model.port="" // Ignore saved port preference; never contact a device.
        try require(!model.busy && model.port.isEmpty,"Check must have no serial port")
        model.mapSet=MapSetDraft();model.selectedMapSetEntryID=nil
        model.addMapSetRectangle()
        guard let first=model.selectedMapSetEntryID else {throw AppFailure.message("Missing first entry")}
        var a=AreaSelection();a.draw(from:GeoPoint(-9.15,38.71),to:GeoPoint(-9.14,38.72))
        model.name="Lisbon west";model.detail="balanced";model.categories=InfoCategory.defaultSelection
        model.updateSelection(a);model.persist()
        let firstRecipe=model.recipe
        model.addMapSetRectangle()
        guard let second=model.selectedMapSetEntryID,second != first else {throw AppFailure.message("Missing independent entry")}
        var b=AreaSelection();b.draw(from:GeoPoint(-9.13,38.73),to:GeoPoint(-9.12,38.74))
        model.name="Lisbon east";model.categories=[];model.updateSelection(b);model.persist()
        try require(model.mapSetSizeEstimate != nil && model.mapSetTransferMinutes != nil,"Missing total estimate before building")
        let bothEstimate=model.mapSetSizeEstimate!.likely
        model.selectMapSetEntry(first)
        try require(model.name==firstRecipe.name && model.categories==Set(firstRecipe.categories) && model.selection==a,"Switch lost first draft")
        model.selectMapSetEntry(second)
        try require(model.name=="Lisbon east" && model.categories.isEmpty && model.selection==b,"Switch lost second draft")
        model.removeMapSetEntry(first)
        try require(model.mapSet.entries.first{$0.id==first}?.removed==true,"Delete was not staged")
        try require(model.mapSetSizeEstimate!.likely<bothEstimate,"Removed map remained in total estimate")
        model.undoMapSetEdit()
        try require(model.mapSet.entries.first{$0.id==first}?.removed==false,"Undo failed")
        model.redoMapSetEdit()
        try require(model.mapSet.entries.first{$0.id==first}?.removed==true,"Redo failed")
        model.restoreMapSetEntry(first)
        try require(model.mapSet.entries.first{$0.id==first}?.removed==false,"Restore failed")
        model.saveMapSetDraft()
        let reloaded=AppModel();reloaded.restoreMapSetDraft()
        try require(reloaded.mapSet.entries==model.mapSet.entries,"Reload lost draft entries")
        try require(reloaded.selectedMapSetEntryID==model.selectedMapSetEntryID,"Reload lost selection")
        let imported=MapSetEntry(name:"Lisbon imported",deviceMapID:"fixture-only",
            deviceBounds:.init(west:-9.17,south:38.70,east:-9.16,north:38.71))
        model.mapSet.entries.append(imported);model.selectMapSetEntry(imported.id)
        try require(model.selectedMapSetEntry?.editable==false,"Unknown device map unexpectedly editable")
        model.name="Lisbon renamed";model.persist();model.saveMapSetDraft()
        let importedReload=AppModel();importedReload.restoreMapSetDraft()
        try require(importedReload.mapSet.entries.first{$0.id==imported.id}?.name=="Lisbon renamed","Device-only rename was not persisted")
        try require(model.selectedMapSetEntry?.recipe==nil && model.selectedMapSetEntry?.bounds==imported.bounds,"Rename rebuilt or moved device-only map")
        let footprint=model.selectedMapSetEntry?.selection
        model.rebuildSelectedDeviceMap()
        try require(model.selectedMapSetEntry?.editable==true && model.selection==footprint && model.categories==InfoCategory.defaultSelection,"Explicit rebuild did not preserve device footprint")
        for (suffix,appearance) in [("light",NSAppearance.Name.aqua),("dark",NSAppearance.Name.darkAqua)] {
            let view=NSHostingView(rootView:MapSetPanel(model:model));view.frame=NSRect(x:0,y:0,width:300,height:520)
            let window=NSWindow(contentRect:view.frame,styleMask:.borderless,backing:.buffered,defer:false)
            window.isReleasedWhenClosed=false;window.appearance=NSAppearance(named:appearance);window.contentView=view
            view.layoutSubtreeIfNeeded();RunLoop.current.run(until:Date(timeIntervalSinceNow:0.1))
            guard let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds) else {throw AppFailure.message("No map-set bitmap")}
            view.cacheDisplay(in:view.bounds,to:rep)
            guard let png=rep.representation(using:.png,properties:[:]) else {throw AppFailure.message("No map-set PNG")}
            try png.write(to:URL(fileURLWithPath:path+"-"+suffix+".png"))
            try require(!window.isVisible,"Check window became visible");window.close()
        }
        try require(!model.busy && model.port.isEmpty,"Check started device work")
        print("HEADLESS MAP SET PASS: independent Lisbon drafts, staged delete, restore, undo/redo, persistence, invisible light/dark panel")
    }
}
