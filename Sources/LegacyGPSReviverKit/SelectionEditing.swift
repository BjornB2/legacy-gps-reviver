// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

public enum SelectionHandle: Equatable, Sendable {
    case vertex(Int), edge(Int), center, radius
}

extension AreaSelection {
    /// Applies a drag to the original selection, avoiding cumulative drift.
    public func moving(_ handle: SelectionHandle,to point: GeoPoint,from origin: GeoPoint?=nil) -> AreaSelection {
        guard LocationValidation.isCoordinate(latitude:point.latitude,longitude:point.longitude),abs(point.latitude)<89 else{return self}
        var result=self
        switch (shape,handle) {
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
    private static func wrapped(_ longitude: Double) -> Double {
        (longitude+540).truncatingRemainder(dividingBy:360)-180
    }
}
