import Testing
import Foundation
@testable import LegacyGPSReviverKit

private func sampleRecipe(_ profile: String="land", _ detail: String="balanced") -> MapRecipe {
    var selection=AreaSelection()
    selection.draw(from:GeoPoint(13.40,52.33),to:GeoPoint(13.44,52.37))
    return MapRecipe(name:"Test",selection:selection,profile:profile,detail:detail,
                     categories:InfoCategory.defaults(for:profile),sourceFile:"",
                     endpoint:"https://overpass-api.de/api/interpreter",refresh:false)
}

@Test func sizeRespondsToAreaDetailAndBuildings() throws {
    let standard=sampleRecipe()
    let small=try #require(MapSizer.estimate(standard,areaKm2:12))
    let large=try #require(MapSizer.estimate(standard,areaKm2:24))
    #expect(large.likely>small.likely)
    var detailed=sampleRecipe("land","full")
    #expect(!detailed.categories.contains("buildings"))
    detailed.categories.append("buildings")
    let withBuildings=try #require(MapSizer.estimate(detailed,areaKm2:12))
    #expect(withBuildings.likely>small.likely)
    detailed.categories.removeAll{$0=="buildings"}
    let withoutBuildings=try #require(MapSizer.estimate(detailed,areaKm2:12))
    #expect(withBuildings.likely>withoutBuildings.likely)
}

@Test func heldOutTokyoBuildFallsInIndicativeRange() throws {
    // Independent live-build observation, not one of the calibration builds:
    // 0.251077 km², roads/places/water, standard detail, 7680-byte IMG.
    var recipe=sampleRecipe();recipe.categories=["roads","places","water"]
    let estimate=try #require(MapSizer.estimate(recipe,areaKm2:0.2510771214314663))
    #expect(estimate.lower<7680 && estimate.upper>7680)
    #expect(!estimate.usesNearbyMap)
}

@Test func nearbyHistoryImprovesTheReference() throws {
    let recipe=sampleRecipe("water")
    let map=HistoryItem(id:"sample",path:"",name:"Test",size:32256,complete:true,created:"",
                        origin:"local_build",state:"built",config:recipe,areaKm2:12.084146490947115)
    let estimate=try #require(MapSizer.estimate(recipe,areaKm2:12.084146490947115,history:[map]))
    #expect(estimate.usesNearbyMap)
    #expect(abs(estimate.likely-32256)<=1)
}

@Test func changedRecipeCannotReuseAnExactSize() {
    let original=sampleRecipe()
    var changed=original;changed.detail="full"
    #expect(!original.hasSameContents(as:changed))
    changed=original;changed.geometry[0][0]+=0.01
    #expect(!original.hasSameContents(as:changed))
    changed=original;changed.categories.removeAll{$0=="roads"}
    #expect(!original.hasSameContents(as:changed))
    changed=original;changed.categories.reverse()
    #expect(original.hasSameContents(as:changed))
    changed=original;changed.styleVersion=1
    #expect(!original.hasSameContents(as:changed))
    #expect(MapSizer.estimate(original,areaKm2:0)==nil)
}

@Test func sourceMethodIsStoredAndInvalidatesExactResults() throws {
    let recipe=sampleRecipe()
    #expect(recipe.sourceMode=="extract")
    let data=try JSONEncoder().encode(recipe)
    let decoded=try JSONDecoder().decode(MapRecipe.self,from:data)
    #expect(decoded.sourceMode=="extract")
    var object=try #require(JSONSerialization.jsonObject(with:data) as? [String:Any])
    object.removeValue(forKey:"sourceMode")
    let old=try JSONDecoder().decode(MapRecipe.self,from:JSONSerialization.data(withJSONObject:object))
    #expect(old.sourceMode=="overpass")
    #expect(!old.hasSameContents(as:recipe))
}

@Test func combinedEstimateAccountsForAddedWaterCategories() throws {
    for detail in ["overview","balanced","full"] {
        let land=try #require(MapSizer.estimate(sampleRecipe("land",detail),areaKm2:12))
        let combined=try #require(MapSizer.estimate(sampleRecipe("combined",detail),areaKm2:12))
        #expect(combined.likely>land.likely)
    }
}

@Test func obsoletePresetDoesNotChangeContentsOrEstimate() throws {
    let first=sampleRecipe()
    var second=first;second.profile="water"
    #expect(first.hasSameContents(as:second))
    let a=try #require(MapSizer.estimate(first,areaKm2:12))
    let b=try #require(MapSizer.estimate(second,areaKm2:12))
    #expect(a.likely==b.likely)
}


@Test func labelStyleUpdateRetainsUsefulSizeCalibrationWithoutReusingOldBuild() throws {
    var current=sampleRecipe("water","full")
    current.styleVersion=6
    var previous=current;previous.styleVersion=5
    // Actual comparable large-map measurements before/after the label update.
    let historical=HistoryItem(id:"previous",path:"",name:"Previous",size:7247872,complete:true,created:"2026-12-31",origin:"local_build",state:"built",config:previous,areaKm2:2009.65)
    let estimate=try #require(MapSizer.estimate(current,areaKm2:2009.65,history:[historical]))
    #expect(estimate.usesNearbyMap)
    #expect(abs(estimate.likely-7262208)<7262208/20)
    #expect(!current.hasSameContents(as:previous))
}

@Test func calibrationChoosesMatchingContentsInsteadOfFirstRecentMap() throws {
    let recipe=sampleRecipe("water","full")
    var different=recipe;different.categories.append("buildings")
    let recent=HistoryItem(id:"recent",path:"",name:"Other contents",size:600000,complete:true,created:"2026-12-31",origin:"local_build",state:"built",config:different,areaKm2:12)
    let matching=HistoryItem(id:"matching",path:"",name:"Same contents",size:70000,complete:true,created:"2026-12-30",origin:"local_build",state:"built",config:recipe,areaKm2:12)
    let forward=try #require(MapSizer.estimate(recipe,areaKm2:12,history:[recent,matching]))
    let reverse=try #require(MapSizer.estimate(recipe,areaKm2:12,history:[matching,recent]))
    #expect(abs(forward.likely-70000)<=1)
    #expect(forward.likely==reverse.likely)
}

@Test func unknownStyleChangesAndForeignBackupsAreNotSizeCalibration() throws {
    var current=sampleRecipe();current.styleVersion=7
    var old=current;old.styleVersion=6
    let oldMap=HistoryItem(id:"old",path:"",name:"Old",size:70000,complete:true,created:"",origin:"local_build",state:"built",config:old,areaKm2:12)
    let backup=HistoryItem(id:"backup",path:"",name:"Backup",size:8000000,complete:true,created:"",origin:"device_backup",state:"built",config:current,areaKm2:12)
    let estimate=try #require(MapSizer.estimate(current,areaKm2:12,history:[oldMap,backup]))
    #expect(!estimate.usesNearbyMap)
}
