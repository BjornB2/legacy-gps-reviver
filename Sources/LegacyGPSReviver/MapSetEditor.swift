// SPDX-License-Identifier: GPL-2.0-or-later
import AppKit
import Foundation
import MapKit
import LegacyGPSReviverKit

private struct SavedMapSetWorkspace: Codable {
    var draft:MapSetDraft
    var selectedID:String?
    var baselineID:String?
    var baselineEntries:[MapSetEntry]
    var preparedID:String?
    var totalSize:Int?
    var preparedEntryMapIDs:[String:[String]]
}

extension AppModel {
    var mapSetEntries:[MapSetEntry] {mapSet.entries}
    var selectedMapSetEntry:MapSetEntry? {mapSet.entries.first{$0.id==selectedMapSetEntryID && !$0.removed}}
    var mapSetDirty:Bool {mapSet.dirty}
    var mapSetUndoAvailable:Bool {!busy && !mapSetUndoStack.isEmpty}
    var mapSetRedoAvailable:Bool {!busy && !mapSetRedoStack.isEmpty}
    var mapSetCanBuild:Bool {
        !busy && !mapSetPipelineActive && !mapSet.entries.isEmpty && mapSet.activeEntries.allSatisfy {
            DeviceMapName.isValid($0.name) && ($0.snapshotID != nil || $0.recipe != nil && $0.selection?.isReady == true)
        }
    }
    var mapSetCanWrite:Bool {
        !busy && !mapSetPipelineActive && mapSetPreparedID != nil && mapSetTotalSize.map{$0<=cardCapacity} == true
    }
    var editorMapEntries:[DeviceMapEntry] {
        mapSet.activeEntries.compactMap {entry in
            guard let bounds=entry.bounds else{return nil}
            let size=mapSetEntrySize(entry) ?? 0
            return DeviceMapEntry(id:entry.id,name:entry.name,size:size,allocatedSize:size,removable:true,bounds:bounds)
        }
    }
    /// Exact compiled maps plus estimates for every map that needs rebuilding.
    var mapSetSizeEstimate:(likely:Int,lower:Int,upper:Int)? {
        guard mapSetTotalSize==nil,!mapSet.activeEntries.isEmpty else{return nil}
        var likely=4096,lower=4096,upper=4096
        for entry in mapSet.activeEntries {
            if let exact=mapSetEntrySize(entry) {
                likely+=exact;lower+=exact;upper+=exact
            } else {
                guard let config=entry.recipe,let area=entry.selection,area.isReady else{return nil}
                if config.categories.isEmpty {likely+=4096;lower+=4096;upper+=4096;continue}
                guard let estimate=MapSizer.estimate(config,areaKm2:area.areaKm2,history:history) else{return nil}
                likely+=estimate.likely;lower+=estimate.lower;upper+=estimate.upper
            }
        }
        return (likely,lower,upper)
    }
    var mapSetTransferMinutes:Int? {
        guard let size=mapSetTotalSize ?? mapSetSizeEstimate?.likely else{return nil}
        return max(1,Int(ceil(Double(size)/(8500*Double(baud)/115200)/60)))
    }
    func focusMapSet() {
        let points=mapSet.activeEntries.flatMap{$0.selection?.ring ?? []}
        guard let first=points.first else{return}
        var rect=MKMapRect.null
        for point in points {
            var longitude=point.longitude
            while longitude-first.longitude>180 {longitude-=360}
            while longitude-first.longitude < -180 {longitude+=360}
            let p=MKMapPoint(CLLocationCoordinate2D(latitude:point.latitude,longitude:longitude))
            rect=rect.union(MKMapRect(x:p.x,y:p.y,width:1,height:1))
        }
        mapTarget=MKCoordinateRegion(rect.insetBy(dx:-rect.width*0.2,dy:-rect.height*0.2));mapTargetID=UUID()
    }
    func mapSetEntryStatus(_ entry:MapSetEntry)->String {
        if entry.removed {return "Wordt verwijderd"}
        if entry.recipe != nil && entry.snapshotID == nil {return entry.deviceMapID == nil ? "Nieuw, nog te bouwen" : "Gewijzigd, nog te bouwen"}
        if let original=mapSetBaselineEntries.first(where:{$0.id==entry.id}) {
            return entry==original ? "Op GPS" : "Gewijzigd"
        }
        return "Nieuw"
    }
    func mapSetEntrySize(_ entry:MapSetEntry)->Int? {
        if let id=entry.snapshotID {
            if let mapID=entry.deviceMapID,let files=mapSetManifest(id)?["files"] as? [String:[String:Any]] {
                let sizes=files.filter{$0.key.hasPrefix(mapID+".")}.values.compactMap{$0["size"] as? Int}
                if !sizes.isEmpty {return sizes.reduce(0,+)}
            }
            if let value=history.first(where:{$0.id==id}) {return value.size}
            return mapSetManifest(id)?["image_size"] as? Int
        }
        return nil
    }
    private func mapSetManifest(_ id:String)->[String:Any]? {
        guard id.range(of:#"^[A-Za-z0-9._-]+$"#,options:.regularExpression) != nil,id != ".",id != ".." else{return nil}
        let file=root.appendingPathComponent("history/"+id+"/manifest.json")
        guard let data=try? Data(contentsOf:file) else{return nil}
        return (try? JSONSerialization.jsonObject(with:data)) as? [String:Any]
    }
    private func sameMapContent(_ first:MapRecipe,_ second:MapRecipe)->Bool {
        var a=first;var b=second;a.name="";b.name=""
        return a.hasSameContents(as:b)
    }
    private func checkpointMapSet(coalescing:Bool=false) {
        let now=Date()
        if !coalescing || now.timeIntervalSince(mapSetLastUndoTime)>0.6 || mapSetUndoStack.isEmpty {
            mapSetUndoStack.append(mapSet)
            if mapSetUndoStack.count>80 {mapSetUndoStack.removeFirst()}
        }
        mapSetLastUndoTime=now;mapSetRedoStack=[]
    }
    private func invalidateMapSetBuild() {
        mapSetPreparedID=nil;mapSetTotalSize=nil;mapSetPreparedEntryMapIDs=[:];mapSet.dirty=true
    }
    func syncSelectedMapSetDraft() {
        guard !mapSetApplyingEditor,let id=selectedMapSetEntryID,let index=mapSet.entries.firstIndex(where:{$0.id==id && !$0.removed}) else{return}
        var next=mapSet.entries[index]
        next.name=name
        if let previous=next.recipe {
            let updated=recipe
            if !sameMapContent(previous,updated) {next.snapshotID=nil;mapPreview=nil;previewID=nil}
            next.recipe=updated
        }
        guard next != mapSet.entries[index] else{return}
        checkpointMapSet(coalescing:true);mapSet.entries[index]=next;invalidateMapSetBuild();writeMapSetDraftFile()
    }
    func saveMapSetDraft() {
        syncSelectedMapSetDraft();writeMapSetDraftFile();status="Kaartset lokaal bewaard."
    }
    private func writeMapSetDraftFile() {
        let workspace=SavedMapSetWorkspace(draft:mapSet,selectedID:selectedMapSetEntryID,baselineID:mapSetBaselineID,
            baselineEntries:mapSetBaselineEntries,preparedID:mapSetPreparedID,totalSize:mapSetTotalSize,preparedEntryMapIDs:mapSetPreparedEntryMapIDs)
        do {try JSONEncoder().encode(workspace).write(to:root.appendingPathComponent("mapset.json"),options:.atomic)}
        catch {self.error="Kaartset opslaan mislukt: \(error.localizedDescription)"}
    }
    func restoreMapSetDraft() {
        let file=root.appendingPathComponent("mapset.json")
        guard FileManager.default.fileExists(atPath:file.path) else{return}
        do {
            let workspace=try JSONDecoder().decode(SavedMapSetWorkspace.self,from:Data(contentsOf:file))
            guard workspace.draft.version==1 else{throw AppFailure.message("Deze kaartsetversie wordt niet ondersteund.")}
            mapSet=workspace.draft;mapSetBaselineID=workspace.baselineID;mapSetBaselineEntries=workspace.baselineEntries
            mapSetPreparedID=workspace.preparedID;mapSetTotalSize=workspace.totalSize;mapSetPreparedEntryMapIDs=workspace.preparedEntryMapIDs
            if let id=mapSetPreparedID,mapSetManifest(id)==nil {mapSetPreparedID=nil;mapSetTotalSize=nil}
            selectMapSetEntry(workspace.selectedID ?? mapSet.activeEntries.first?.id ?? "")
        } catch {self.error="Kaartset openen mislukt: \(error.localizedDescription)"}
    }
    func selectMapSetEntry(_ id:String) {
        guard !busy else{return}
        syncSelectedMapSetDraft()
        mapSetApplyingEditor=true;defer{mapSetApplyingEditor=false;MenuState.shared.sync(self)}
        selectedMapSetEntryID=mapSet.entries.first(where:{$0.id==id && !$0.removed})?.id
        drawing=false;mapPreview=nil;previewID=nil
        guard let entry=selectedMapSetEntry else {selection=AreaSelection();writeMapSetDraftFile();return}
        if let config=entry.recipe {apply(config)}
        else {selection=entry.selection ?? AreaSelection();categories=[]}
        name=entry.name
        if entry.recipe != nil,let snapshot=entry.snapshotID,let item=history.first(where:{$0.id==snapshot}) {loadPreview(for:item)}
        writeMapSetDraftFile()
    }
    func addMapSetRectangle() {
        guard !busy else{return}
        syncSelectedMapSetDraft();checkpointMapSet()
        let rectangle=AreaSelection()
        let title=T("Nieuwe kaart")+" \(mapSet.entries.count+1)"
        let config=MapRecipe(name:title,selection:rectangle,profile:"land",detail:"balanced",categories:InfoCategory.defaultSelection,
            sourceFile:"",endpoint:endpoint,refresh:false,sourceMode:"extract")
        let entry=MapSetEntry(name:title,recipe:config)
        mapSet.entries.append(entry);invalidateMapSetBuild();selectMapSetEntry(entry.id);drawing=true;page = .compose
        writeMapSetDraftFile()
    }
    func removeMapSetEntry(_ id:String) {
        guard !busy,let index=mapSet.entries.firstIndex(where:{$0.id==id && !$0.removed}) else{return}
        syncSelectedMapSetDraft();checkpointMapSet();mapSet.entries[index].removed=true;invalidateMapSetBuild()
        if selectedMapSetEntryID==id {selectedMapSetEntryID=nil;selection=AreaSelection();drawing=false;mapPreview=nil;previewID=nil}
        writeMapSetDraftFile()
    }
    func restoreMapSetEntry(_ id:String) {
        guard !busy,let index=mapSet.entries.firstIndex(where:{$0.id==id && $0.removed}) else{return}
        checkpointMapSet();mapSet.entries[index].removed=false;invalidateMapSetBuild();selectMapSetEntry(id);writeMapSetDraftFile()
    }
    func undoMapSetEdit() {
        guard !busy,let previous=mapSetUndoStack.popLast() else{return}
        mapSetRedoStack.append(mapSet);mapSet=previous;mapSetApplyingEditor=true
        selectedMapSetEntryID=nil;mapSetApplyingEditor=false
        mapSetPreparedID=nil;mapSetTotalSize=nil;selectMapSetEntry(mapSet.activeEntries.first?.id ?? "");writeMapSetDraftFile()
    }
    func redoMapSetEdit() {
        guard !busy,let next=mapSetRedoStack.popLast() else{return}
        mapSetUndoStack.append(mapSet);mapSet=next;selectedMapSetEntryID=nil
        mapSetPreparedID=nil;mapSetTotalSize=nil;selectMapSetEntry(mapSet.activeEntries.first?.id ?? "");writeMapSetDraftFile()
    }
    func rebuildSelectedDeviceMap() {
        guard !busy,let entry=selectedMapSetEntry,entry.recipe==nil,let area=entry.selection,
              let index=mapSet.entries.firstIndex(where:{$0.id==entry.id}) else{return}
        checkpointMapSet()
        mapSet.entries[index].recipe=MapRecipe(name:entry.name,selection:area,profile:"land",detail:"balanced",categories:InfoCategory.defaultSelection,
            sourceFile:"",endpoint:endpoint,refresh:false,sourceMode:"extract")
        mapSet.entries[index].snapshotID=nil;invalidateMapSetBuild();selectedMapSetEntryID=nil;selectMapSetEntry(entry.id);writeMapSetDraftFile()
    }
    func addHistoryMapToSet(_ item:HistoryItem) {
        guard !busy,item.complete,let files=mapSetManifest(item.id)?["files"] as? [String:[String:Any]] else{return}
        syncSelectedMapSetDraft()
        let ids=files.keys.filter{$0.hasSuffix(".TRE")}.map{String($0.dropLast(4))}.sorted()
        guard !ids.isEmpty else {error="Dit kaartformaat kan niet aan de kaartset worden toegevoegd.";return}
        checkpointMapSet()
        for tile in ids {
            if let existing=mapSet.activeEntries.first(where:{$0.snapshotID==item.id && $0.deviceMapID==tile}) {selectMapSetEntry(existing.id);continue}
            let config=ids.count==1 ? item.config : nil
            let entry=MapSetEntry(name:ids.count==1 ? item.name : item.name+" "+tile,recipe:config,snapshotID:item.id,deviceMapID:tile,
                deviceBounds:boundsFromSnapshot(item.id,tile:tile))
            mapSet.entries.append(entry);selectedMapSetEntryID=nil;selectMapSetEntry(entry.id)
        }
        invalidateMapSetBuild();page = .compose;focusSelection();writeMapSetDraftFile()
    }
    private func boundsFromSnapshot(_ snapshot:String,tile:String)->DeviceMapBounds? {
        let url=root.appendingPathComponent("history/\(snapshot)/files/\(tile).TRE")
        guard let data=try? Data(contentsOf:url),data.count>=33 else{return nil}
        func degree(_ offset:Int)->Double {
            let bytes=[UInt8](data[offset..<offset+3]);var value=Int(bytes[0]) | Int(bytes[1])<<8 | Int(bytes[2])<<16
            if value & 0x800000 != 0 {value-=1<<24};return Double(value)*360/Double(1<<24)
        }
        return DeviceMapBounds(west:degree(30),south:degree(27),east:degree(24),north:degree(21))
    }
    private func recipeForDeviceMap(_ mapID:String,baseline:String)->(MapRecipe,String)? {
        guard let actual=mapSetManifest(baseline)?["files"] as? [String:[String:Any]] else{return nil}
        let members=actual.filter{$0.key.hasPrefix(mapID+".")}
        guard !members.isEmpty else{return nil}
        for item in history where item.complete && item.config != nil {
            guard let files=mapSetManifest(item.id)?["files"] as? [String:[String:Any]],
                  members.allSatisfy({name,value in (files[name]?["sha256"] as? String)==(value["sha256"] as? String)}) else{continue}
            return (item.config!,item.id)
        }
        return nil
    }
    func loadDeviceMapSet() {
        guard !busy,!mapSetPipelineActive else{return}
        mapSetPipelineActive=true
        Task {defer{mapSetPipelineActive=false};_ = await importDeviceMapSet()}
    }
    private func importDeviceMapSet() async -> Bool {
        if port.isEmpty {await run("ports")}
        guard !port.isEmpty else {error="Geen seriële poort gevonden";return false}
        await run("probe",config:["port":port])
        guard error==nil,device?.supported==true else{return false}
        await run("load-set",config:["port":port,"baud":baud])
        guard error==nil,let inventory=deviceMaps,let baseline=inventory.snapshotID else{return false}
        await run("list")
        applyLoadedMapSet(inventory,baseline:baseline)
        return true
    }
    func applyLoadedMapSet(_ inventory:DeviceMapInventory,baseline:String) {
        let imported=inventory.maps.map {map -> MapSetEntry in
            let source=recipeForDeviceMap(map.id,baseline:baseline)
            var config=source?.0;config?.name=map.name
            return MapSetEntry(name:map.name,recipe:config,snapshotID:source?.1 ?? baseline,deviceMapID:map.id,
                deviceBounds:map.bounds,sourceIndexHash:inventory.indexHash)
        }
        checkpointMapSet();mapSetBaselineID=baseline;mapSetBaselineEntries=imported
        mapSet=MapSetDraft(entries:imported,baselineIndexHash:inventory.indexHash,dirty:false)
        mapSetPreparedID=nil;mapSetTotalSize=inventory.used;mapSetPreparedEntryMapIDs=[:]
        selectedMapSetEntryID=nil;selectMapSetEntry(imported.first?.id ?? "");page = .compose;focusMapSet();writeMapSetDraftFile()
    }
    func stageDeviceMapRemoval(_ maps:[DeviceMapEntry]) {
        guard !busy,!mapSetPipelineActive else{return}
        mapSetPipelineActive=true
        Task {
            defer{mapSetPipelineActive=false}
            if mapSetBaselineID==nil {guard await importDeviceMapSet() else{return}}
            for map in maps {
                if let entry=mapSet.entries.first(where:{$0.deviceMapID==map.id}) {removeMapSetEntry(entry.id)}
            }
            page = .compose
        }
    }
    func buildMapSet() {
        guard mapSetCanBuild else{return}
        syncSelectedMapSetDraft();mapSetPipelineActive=true
        mapSetBuildUnits=mapSet.activeEntries.filter{$0.snapshotID==nil}.count+1
        mapSetBuildUnit=0;mapSetBuildProgress=0
        Task {
            defer{mapSetPipelineActive=false;mapSetBuildProgress=nil;mapSetBuildStep=""}
            for id in mapSet.activeEntries.map(\.id) {
                guard let entry=mapSet.entries.first(where:{$0.id==id}),entry.snapshotID==nil else{continue}
                guard let config=entry.recipe,entry.selection?.isReady==true else {error="Teken eerst een geldig rechthoekig gebied.";return}
                do {
                    mapSetBuildStep="\(entry.name) · \(mapSetBuildUnit+1)/\(mapSetBuildUnits)"
                    mapSetBuildEntryID=id;defer{mapSetBuildEntryID=nil}
                    let object=try JSONSerialization.jsonObject(with:JSONEncoder().encode(config)) as? [String:Any] ?? [:]
                    await run("build",config:object)
                    guard error==nil,lastWorkerResult != nil else{return}
                    mapSetBuildUnit+=1;mapSetBuildProgress=Double(mapSetBuildUnit)/Double(mapSetBuildUnits)
                } catch {self.error=error.localizedDescription;return}
            }
            var config:[String:Any]=["entries":mapSet.activeEntries.map {entry -> [String:Any] in
                var value:[String:Any]=["id":entry.id,"name":entry.name]
                if let id=entry.snapshotID {value["snapshotID"]=id}
                if let tile=entry.deviceMapID {value["deviceMapID"]=tile}
                return value
            }]
            if let baseline=mapSetBaselineID {config["baselineID"]=baseline}
            if let hash=mapSet.baselineIndexHash {config["baselineIndexHash"]=hash}
            mapSetBuildStep=T("Kaartset")+" · \(mapSetBuildUnits)/\(mapSetBuildUnits)"
            await run("assemble-set",config:config)
            if error==nil {writeMapSetDraftFile()}
        }
    }
    func requestWriteMapSet() {
        guard mapSetCanWrite else{return}
        Task {
            if port.isEmpty {await run("ports")}
            guard !port.isEmpty else {error="Geen seriële poort gevonden";return}
            if device==nil {await run("probe",config:["port":port])}
            guard error==nil,device?.supported==true else{return}
            guard mapSetTotalSize.map({$0<=cardCapacity})==true else {error="De kaartset past niet op de datakaart.";return}
            showSetWriteConfirmation=true
        }
    }
    func writeMapSet() {
        guard canTransfer,let id=mapSetPreparedID,mapSetCanWrite else{return}
        pendingWritePage = .compose
        Task {await run("write-set",config:["port":port,"baud":baud,"preparedID":id]);if error==nil {await run("list")}}
    }
    func finishMapSetWrite(_ item:HistoryItem) {
        guard item.state=="written_restart_required" else{return}
        for index in mapSet.entries.indices {
            if let tile=mapSetPreparedEntryMapIDs[mapSet.entries[index].id]?.first {mapSet.entries[index].deviceMapID=tile}
        }
        mapSet.entries.removeAll{$0.removed};mapSet.dirty=false;mapSetBaselineID=item.id;mapSetBaselineEntries=mapSet.entries
        mapSetUndoStack=[];mapSetRedoStack=[];selectedMapSetEntryID=nil;selection=AreaSelection();drawing=false;mapPreview=nil;previewID=nil
        writeMapSetDraftFile()
    }
}
