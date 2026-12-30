import Testing
@testable import LegacyGPSReviverKit

private func rectangle() -> AreaSelection {
    var result=AreaSelection();result.draw(from:GeoPoint(4,52),to:GeoPoint(5,53));return result
}

@Test func rectangleEdgesResizeOnlyTheDraggedSide() {
    let original=rectangle()
    let moved=original.moving(.edge(1),to:GeoPoint(5.5,52.4))
    #expect(moved.vertices[0]==original.vertices[0])
    #expect(moved.vertices[3]==original.vertices[3])
    #expect(moved.vertices[1]==GeoPoint(5.5,52))
    #expect(moved.vertices[2]==GeoPoint(5.5,53))
    #expect(moved.isReady && moved.areaKm2>original.areaKm2)
}

@Test func rectangleCornersPreserveRightAnglesAndOppositeCorner() {
    let original=rectangle()
    for i in 0..<4 {
        let moved=original.moving(.vertex(i),to:GeoPoint(4.4,52.4))
        #expect(moved.vertices[i]==GeoPoint(4.4,52.4))
        #expect(moved.vertices[(i+2)%4]==original.vertices[(i+2)%4])
        #expect(moved.vertices[0].latitude==moved.vertices[1].latitude)
        #expect(moved.vertices[1].longitude==moved.vertices[2].longitude)
        #expect(moved.vertices[2].latitude==moved.vertices[3].latitude)
        #expect(moved.vertices[3].longitude==moved.vertices[0].longitude)
    }
}

@Test func circleCenterAndRadiusAreIndependent() {
    var circle=AreaSelection();circle.shape = .circle
    circle.draw(from:GeoPoint(4,52),to:GeoPoint(4.01,52))
    let moved=circle.moving(.center,to:GeoPoint(4.1,52.1))
    #expect(moved.center==GeoPoint(4.1,52.1));#expect(moved.radius==circle.radius)
    let resized=circle.moving(.radius,to:GeoPoint(4.02,52))
    #expect(resized.center==circle.center);#expect(resized.radius>circle.radius)
}

@Test func polygonEdgeMovesTwoVerticesWithoutDrift() {
    var polygon=rectangle();polygon.shape = .polygon
    let moved=polygon.moving(.edge(0),to:GeoPoint(4.2,52.2),from:GeoPoint(4.1,52.1))
    #expect(abs(moved.vertices[0].longitude-4.1)<1e-10)
    #expect(abs(moved.vertices[1].longitude-5.1)<1e-10)
    #expect(moved.vertices[2]==polygon.vertices[2])
    #expect(moved.vertices[3]==polygon.vertices[3])
    #expect(polygon.moving(.vertex(0),to:GeoPoint(.nan,52))==polygon)
}

@Test func rectangleEditingPreservesDateLineShortInterval() {
    var area=AreaSelection();area.draw(from:GeoPoint(179.8,10),to:GeoPoint(-179.8,11))
    let originalArea=area.areaKm2
    let moved=area.moving(.edge(1),to:GeoPoint(-179.7,10.5))
    #expect(moved.isReady && moved.areaKm2>originalArea)
    #expect(moved.areaKm2<10000)
}
