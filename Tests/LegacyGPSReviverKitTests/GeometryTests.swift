import Testing
@testable import LegacyGPSReviverKit

@Test func rectangleAreaAndDateLine() {
    var s=AreaSelection(); s.draw(from:GeoPoint(13.40,52.33),to:GeoPoint(13.44,52.37))
    #expect(s.ring.count == 4); #expect(s.isReady)
    #expect(s.areaKm2 > 11 && s.areaKm2 < 13)
    s.draw(from:GeoPoint(179.99,10),to:GeoPoint(-179.99,10.02))
    #expect(s.areaKm2 > 4 && s.areaKm2 < 6)
}
@Test func geodesicCircle() {
    var s=AreaSelection(); s.shape = .circle
    s.draw(from:GeoPoint(4,52),to:GeoPoint(4.015,52))
    #expect(s.ring.count == 96); #expect(s.radius > 1000 && s.radius < 1100)
    #expect(abs(s.areaKm2 - .pi*s.radius*s.radius/1_000_000) < 0.01)
}
@Test func profilesPreserveWaterInformation() {
    let water=InfoCategory.defaults(for:"water")
    #expect(water.contains("seamarks")); #expect(!water.contains("buildings"))
    #expect(Set(InfoCategory.all.map(\.id)).count == InfoCategory.all.count)
}

@Test func combinedProfileIncludesLandAndWaterWithoutOptionalClutter() {
    let combined=InfoCategory.defaults(for:"combined")
    #expect(combined==InfoCategory.defaults(for:"land").union(InfoCategory.defaults(for:"water")))
    #expect(combined.isSuperset(of:["roads","paths","landuse","water","places","marinas","mooring","bridges","seamarks"]))
    #expect(combined.isDisjoint(with:["buildings","food","shops","transport"]))
}

@Test func newMapDefaultsEnablePlacesRoadsWaterAndGroupsCoverEveryToggle() {
    #expect(InfoCategory.defaultSelection==["places","roads","water"])
    let land=Set(InfoCategory.all.filter{!$0.water}.map(\.id))
    let water=Set(InfoCategory.all.filter(\.water).map(\.id))
    #expect(water==["water","marinas","mooring","bridges","seamarks"])
    #expect(land.isDisjoint(with:water))
    #expect(land.union(water)==Set(InfoCategory.all.map(\.id)))
    #expect(InfoCategory.defaultSelection.isSubset(of:land.union(water)))
}


@Test func oldNonrectangularSelectionsNormalizeToTheirRectangularFootprint() {
    var circle=AreaSelection();circle.shape = .circle
    circle.draw(from:GeoPoint(13.42,52.35),to:GeoPoint(13.43,52.35))
    let rectangle=circle.enclosingRectangle()
    #expect(rectangle.shape == .rectangle)
    #expect(rectangle.vertices.count==4)
    #expect(rectangle.isReady)
    #expect(rectangle.areaKm2>circle.areaKm2)
    #expect(circle.shape == .circle)
    var crossing=AreaSelection();crossing.shape = .polygon;crossing.closed=true
    crossing.vertices=[GeoPoint(179.9,10),GeoPoint(-179.9,10),GeoPoint(-179.95,10.1)]
    let wrapped=crossing.enclosingRectangle()
    #expect(wrapped.shape == .rectangle)
    #expect(wrapped.isReady)
    #expect(wrapped.areaKm2<300)
    #expect(wrapped.enclosingRectangle()==wrapped)
}
