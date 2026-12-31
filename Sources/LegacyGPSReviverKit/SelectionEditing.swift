// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

public enum SelectionHandle: Equatable, Sendable {
    case vertex(Int), edge(Int), center, radius, body
}

extension AreaSelection {
    /// Applies a drag to the original selection, avoiding cumulative drift.
    public func moving(_ handle: SelectionHandle,to point: GeoPoint,from origin: GeoPoint?=nil) -> AreaSelection {
        guard LocationValidation.isCoordinate(latitude:point.latitude,longitude:point.longitude),abs(point.latitude)<89 else{return self}
        var result=self
        switch (shape,handle) {
        case (.rectangle,.body) where vertices.count==4:
            guard let origin,LocationValidation.isCoordinate(latitude:origin.latitude,longitude:origin.longitude),
                  vertices.allSatisfy({LocationValidation.isCoordinate(latitude:$0.latitude,longitude:$0.longitude)}) else{return self}
            var longitude=point.longitude-origin.longitude
            while longitude>180 {longitude-=360};while longitude < -180 {longitude+=360}
            let latitude=point.latitude-origin.latitude
            let moved=vertices.map {GeoPoint(Self.wrapped($0.longitude+longitude),$0.latitude+latitude)}
            guard moved.allSatisfy({abs($0.latitude)<89}) else{return self}
            result.vertices=moved
        case (.rectangle,.vertex(let index)) where vertices.count==4 && vertices.indices.contains(index):
            result.vertices[index]=point
            let previous=(index+3)%4,next=(index+1)%4
            if index%2==0 {
                result.vertices[previous].longitude=point.longitude
                result.vertices[next].latitude=point.latitude
            } else {
                result.vertices[previous].latitude=point.latitude
                result.vertices[next].longitude=point.longitude
            }
        case (.rectangle,.edge(let index)) where vertices.count==4 && vertices.indices.contains(index):
            let next=(index+1)%4
            if index%2==0 {
                result.vertices[index].latitude=point.latitude;result.vertices[next].latitude=point.latitude
            } else {
                result.vertices[index].longitude=point.longitude;result.vertices[next].longitude=point.longitude
            }
        case (.circle,.center): result.center=point
        case (.circle,.radius):
            if let center {result.radius=center.distance(to:point)}
        case (.polygon,.vertex(let index)) where vertices.indices.contains(index): result.vertices[index]=point
        case (.polygon,.edge(let index)) where vertices.indices.contains(index):
            guard let origin else{return self}
            var delta=point.longitude-origin.longitude
            while delta>180 {delta-=360};while delta < -180 {delta+=360}
            let latitude=point.latitude-origin.latitude
            for i in [index,(index+1)%vertices.count] {
                let lat=vertices[i].latitude+latitude
                guard abs(lat)<89 else{return self}
                result.vertices[i]=GeoPoint(Self.wrapped(vertices[i].longitude+delta),lat)
            }
        default:return self
        }
        return result
    }
    /// Geographic containment avoids treating the date-line gap between
    /// projected corner points as the interior of a narrow rectangle.
    public func containsInterior(_ point:GeoPoint) -> Bool {
        guard shape == .rectangle,isReady,vertices.count==4,
              LocationValidation.isCoordinate(latitude:point.latitude,longitude:point.longitude),
              vertices.allSatisfy({LocationValidation.isCoordinate(latitude:$0.latitude,longitude:$0.longitude)}),
              let anchor=vertices.first?.longitude else{return false}
        func unwrap(_ longitude:Double)->Double {
            var value=longitude
            while value-anchor>180 {value-=360};while value-anchor < -180 {value+=360}
            return value
        }
        let x=unwrap(point.longitude),longitudes=vertices.map{unwrap($0.longitude)}
        let latitudes=vertices.map(\.latitude)
        guard let west=longitudes.min(),let east=longitudes.max(),let south=latitudes.min(),let north=latitudes.max() else{return false}
        return x>west && x<east && point.latitude>south && point.latitude<north
    }
    private static func wrapped(_ longitude: Double) -> Double {
        (longitude+540).truncatingRemainder(dividingBy:360)-180
    }
}
