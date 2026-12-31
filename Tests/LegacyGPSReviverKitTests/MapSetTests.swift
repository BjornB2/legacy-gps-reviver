import Foundation
import Testing
@testable import LegacyGPSReviverKit

private func mapSetRecipe(_ name:String="Centrum") -> MapRecipe {
    var selection=AreaSelection();selection.draw(from:GeoPoint(13.40,52.33),to:GeoPoint(13.44,52.37))
    return MapRecipe(name:name,selection:selection,profile:"land",detail:"balanced",categories:["roads","places"],
                     sourceFile:"",endpoint:"https://example.test/overpass",refresh:false)
}

@Test func mapSetDocumentRoundTripPreservesAllEntriesAndBaseline() throws {
    let editable=MapSetEntry(id:"draft",name:"Centrum",recipe:mapSetRecipe(),snapshotID:"built-centre",deviceMapID:"12345678",sourceIndexHash:"original")
    let unknown=MapSetEntry(id:"device-only",name:"Andere kaart",deviceMapID:"87654321",
                            deviceBounds:.init(west:13.5,south:52.3,east:13.6,north:52.4),sourceIndexHash:"original")
    let draft=MapSetDraft(name:"Weekend",entries:[editable,unknown],baselineIndexHash:"original",dirty:true)
    let data=try JSONEncoder().encode(draft)
    let decoded=try JSONDecoder().decode(MapSetDraft.self,from:data)
    #expect(decoded==draft)
    #expect(decoded.activeEntries.count==2)
    #expect(decoded.entries[0].editable)
    #expect(!decoded.entries[1].editable)
    #expect(decoded.entries[1].selection?.isReady==true)
    #expect(decoded.entries[0].hasBuild)
}

@Test func mapSetStagedRemovalDoesNotDiscardSourceOrDeviceIdentity() {
    let original=MapSetEntry(id:"kept",name:"Centrum",recipe:mapSetRecipe(),snapshotID:"built",deviceMapID:"12345678")
    var removed=original;removed.removed=true
    var draft=MapSetDraft(entries:[removed],baselineIndexHash:"device",dirty:true)
    #expect(draft.activeEntries.isEmpty)
    #expect(draft.entries[0].recipe?.geometry==original.recipe?.geometry)
    #expect(draft.entries[0].snapshotID==original.snapshotID)
    #expect(draft.entries[0].deviceMapID==original.deviceMapID)
    draft.entries[0].removed=false
    #expect(draft.activeEntries==[original])
}

@Test func mapSetRecipeBoundsOverrideOriginalDeviceFootprint() throws {
    let entry=MapSetEntry(name:"Centrum",recipe:mapSetRecipe(),deviceBounds:.init(west:1,south:1,east:2,north:2))
    let bounds=try #require(entry.bounds)
    #expect(abs(bounds.west-13.4)<0.000001)
    #expect(abs(bounds.east-13.44)<0.000001)
    #expect(bounds.south==52.33)
    #expect(bounds.north==52.37)
    #expect(entry.selection?.shape == .rectangle)
}

@Test func mapSetLegacyGeometryRestoresASelectionWithoutSavedHandles() throws {
    var recipe=mapSetRecipe();recipe.selection=nil;recipe.shape="polygon"
    let entry=MapSetEntry(recipe:recipe)
    let selection=try #require(entry.selection)
    #expect(selection.shape == .rectangle)
    #expect(selection.isReady)
    #expect(selection.vertices.count==4)
    #expect(abs(selection.areaKm2-12.0841)<0.01)
}

@Test func mapSetDateLineFootprintsKeepCrossingCoordinates() throws {
    let device=MapSetEntry(deviceBounds:.init(west:179.9,south:10,east:-179.9,north:10.1))
    #expect(device.bounds?.west==179.9)
    #expect(device.bounds?.east == -179.9)
    #expect(device.selection?.isReady==true)
    #expect((device.selection?.areaKm2 ?? 0)<300)
    var recipe=mapSetRecipe();var selection=AreaSelection()
    selection.draw(from:GeoPoint(179.9,10),to:GeoPoint(-179.9,10.1))
    recipe.selection=selection;recipe.geometry=selection.ring.map(\.pair)
    let draft=MapSetEntry(recipe:recipe)
    let bounds=try #require(draft.bounds)
    #expect(abs(bounds.west-179.9)<0.000001)
    #expect(abs(bounds.east+179.9)<0.000001)
}

@Test func mapSetInvalidRecipesNeverReuseStaleDeviceBounds() {
    var recipe=mapSetRecipe();recipe.selection=nil;recipe.geometry=[[13.4,52.3],[13.5],[13.6,52.4]]
    let invalid=MapSetEntry(recipe:recipe,deviceBounds:.init(west:1,south:1,east:2,north:2))
    #expect(invalid.selection==nil)
    #expect(invalid.bounds==nil)
    #expect(MapSetEntry(deviceBounds:.init(west:1,south:5,east:2,north:4)).selection==nil)
    #expect(MapSetEntry(deviceBounds:.init(west:181,south:1,east:2,north:2)).bounds==nil)
}

@Test func mapSetEqualityDetectsPersistedRecipeAndRenameChanges() {
    let original=MapSetEntry(id:"one",recipe:mapSetRecipe())
    var edited=original;edited.name="Nieuwe naam"
    #expect(edited != original)
    edited=original;edited.recipe?.profile="water"
    #expect(edited != original)
    edited=original;edited.recipe?.refresh=true
    #expect(edited != original)
    #expect(MapSetDraft().entries.isEmpty)
    #expect(MapSetDraft().version==1)
    #expect(MapSetEntry().id != MapSetEntry().id)
}
