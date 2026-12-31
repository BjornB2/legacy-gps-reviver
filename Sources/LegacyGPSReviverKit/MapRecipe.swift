// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

public struct GeoPoint: Codable, Hashable, Sendable {
    public var longitude: Double
    public var latitude: Double
    public init(_ longitude: Double, _ latitude: Double) {
        self.longitude = longitude; self.latitude = latitude
    }
    public var pair: [Double] { [longitude, latitude] }
    public func distance(to other: GeoPoint) -> Double {
        let a = latitude * .pi / 180, b = other.latitude * .pi / 180
        let dlat = b-a, dlon = (other.longitude-longitude) * .pi / 180
        let h = pow(sin(dlat/2),2)+cos(a)*cos(b)*pow(sin(dlon/2),2)
        return 6_371_008.8 * 2 * asin(sqrt(min(1,h)))
    }
}

public enum SelectionShape: String, Codable, CaseIterable, Sendable {
    case rectangle, circle, polygon
    public var title: String {
        switch self { case .rectangle: "Rechthoek"; case .circle: "Cirkel"; case .polygon: "Veelhoek" }
    }
    public var symbol: String {
        switch self { case .rectangle: "rectangle"; case .circle: "circle"; case .polygon: "pentagon" }
    }
}

public struct AreaSelection: Codable, Equatable, Sendable {
    public var shape: SelectionShape = .rectangle
    public var vertices: [GeoPoint] = []
    public var center: GeoPoint? = nil
    public var radius: Double = 0
    public var closed = false
    public init() {}
    public mutating func draw(from start: GeoPoint, to end: GeoPoint) {
        switch shape {
        case .rectangle:
            // Choose the short longitude interval across the antimeridian.
            var lon = end.longitude
            while lon-start.longitude > 180 { lon -= 360 }
            while lon-start.longitude < -180 { lon += 360 }
            func wrap(_ x: Double) -> Double { (x+540).truncatingRemainder(dividingBy:360)-180 }
            vertices = [start, GeoPoint(wrap(lon),start.latitude), end, GeoPoint(start.longitude,end.latitude)]
            center = nil; radius = 0; closed = true
        case .circle:
            center = start; radius = start.distance(to:end); vertices=[]; closed=true
        case .polygon: break
        }
    }
    /// New selections use the same rectangular footprint as an opaque Garmin
    /// tile. Old recipes remain decodable; normalize only the editable draft.
    public func enclosingRectangle() -> AreaSelection {
        if shape == .rectangle {return self}
        var result=AreaSelection()
        let points=ring
        guard let first=points.first,points.count>=3,
              points.allSatisfy({LocationValidation.isCoordinate(latitude:$0.latitude,longitude:$0.longitude)}) else{return result}
        let longitudes=points.map { point -> Double in
            var longitude=point.longitude
            while longitude-first.longitude>180 {longitude-=360}
            while longitude-first.longitude < -180 {longitude+=360}
            return longitude
        }
        guard let west=longitudes.min(),let east=longitudes.max(),
              let south=points.map(\.latitude).min(),let north=points.map(\.latitude).max(),
              west<east,south<north else{return result}
        func wrap(_ value:Double)->Double {(value+540).truncatingRemainder(dividingBy:360)-180}
        result.draw(from:GeoPoint(wrap(west),south),to:GeoPoint(wrap(east),north))
        return result
    }
    public var ring: [GeoPoint] {
        if shape != .circle { return vertices }
        guard let center, radius > 0 else { return [] }
        let lat = center.latitude * .pi / 180, lon = center.longitude * .pi / 180
        let delta = radius / 6_371_008.8
        return (0..<96).map { i in
            let bearing = Double(i) * 2 * .pi / 96
            let y = asin(sin(lat)*cos(delta)+cos(lat)*sin(delta)*cos(bearing))
            let x = lon+atan2(sin(bearing)*sin(delta)*cos(lat),cos(delta)-sin(lat)*sin(y))
            return GeoPoint((x*180 / .pi+540).truncatingRemainder(dividingBy:360)-180,y*180 / .pi)
        }
    }
    public var isReady: Bool { closed && ring.count >= 3 && areaKm2 > 0.00001 }
    public var areaKm2: Double {
        let points = ring
        guard points.count >= 3 else { return 0 }
        var total = 0.0
        for i in points.indices {
            let a=points[i], b=points[(i+1)%points.count]
            var d=b.longitude-a.longitude
            while d > 180 { d -= 360 }; while d < -180 { d += 360 }
            total += d * .pi / 180 * (2+sin(a.latitude * .pi / 180)+sin(b.latitude * .pi / 180))
        }
        return abs(total)*6371.0088*6371.0088/2
    }
}

public struct InfoCategory: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let symbol: String
    public let water: Bool
    public static let all: [InfoCategory] = [
        .init(id:"water",title:"Water en vaarwegen",symbol:"water.waves",water:true),
        .init(id:"places",title:"Plaatsnamen",symbol:"textformat",water:false),
        .init(id:"roads",title:"Wegen",symbol:"road.lanes",water:false),
        .init(id:"paths",title:"Wandel- en fietspaden",symbol:"figure.walk",water:false),
        .init(id:"buildings",title:"Gebouwen",symbol:"building.2",water:false),
        .init(id:"landuse",title:"Natuur en parken",symbol:"tree",water:false),
        .init(id:"food",title:"Horeca",symbol:"fork.knife",water:false),
        .init(id:"shops",title:"Winkels",symbol:"basket",water:false),
        .init(id:"transport",title:"Stations en parkeren",symbol:"tram",water:false),
        .init(id:"marinas",title:"Havens",symbol:"sailboat",water:true),
        .init(id:"mooring",title:"Ligplaatsen",symbol:"mappin.and.ellipse",water:true),
        .init(id:"bridges",title:"Bruggen en sluizen",symbol:"point.topleft.down.to.point.bottomright.curvepath",water:true),
        .init(id:"seamarks",title:"Bakens en boeien",symbol:"light.beacon.max",water:true)
    ]
    public static let defaultSelection: Set<String>=["places","roads","water"]
    // Retained for old recipe compatibility and measured size calibration.
    public static func defaults(for profile: String) -> Set<String> {
        let land: Set<String>=["water","places","roads","paths","landuse"]
        let water: Set<String>=["water","places","roads","marinas","mooring","bridges","seamarks"]
        switch profile {
        case "water":return water
        case "combined":return land.union(water)
        default:return land
        }
    }
}

public struct MapRecipe: Codable, Sendable {
    public static let currentStyleVersion=6
    public var styleVersion=Self.currentStyleVersion
    public var name: String
    public var geometry: [[Double]]
    public var shape: String
    public var selection: AreaSelection?
    public var profile: String
    public var detail: String
    public var categories: [String]
    public var sourceMode: String
    public var sourceFile: String
    public var endpoint: String
    public var refresh: Bool
    enum CodingKeys: String, CodingKey {
        case name, geometry, shape, selection, profile, detail, categories, sourceFile, sourceMode, endpoint, refresh, styleVersion
    }
    public init(from decoder: Decoder) throws {
        let c=try decoder.container(keyedBy:CodingKeys.self)
        styleVersion=try c.decodeIfPresent(Int.self,forKey:.styleVersion) ?? 1
        name=try c.decode(String.self,forKey:.name)
        geometry=try c.decode([[Double]].self,forKey:.geometry)
        shape=try c.decodeIfPresent(String.self,forKey:.shape) ?? "polygon"
        selection=try c.decodeIfPresent(AreaSelection.self,forKey:.selection)
        profile=try c.decodeIfPresent(String.self,forKey:.profile) ?? "land"
        detail=try c.decodeIfPresent(String.self,forKey:.detail) ?? "balanced"
        categories=try c.decodeIfPresent([String].self,forKey:.categories) ?? []
        sourceMode=try c.decodeIfPresent(String.self,forKey:.sourceMode) ?? "overpass"
        sourceFile=try c.decodeIfPresent(String.self,forKey:.sourceFile) ?? ""
        endpoint=try c.decodeIfPresent(String.self,forKey:.endpoint) ?? "https://overpass-api.de/api/interpreter"
        refresh=try c.decodeIfPresent(Bool.self,forKey:.refresh) ?? false
    }
    public init(name: String, selection: AreaSelection, profile: String, detail: String,
                categories: Set<String>, sourceFile: String, endpoint: String, refresh: Bool, sourceMode: String="extract") {
        self.name=name;self.geometry=selection.ring.map(\.pair);self.shape=selection.shape.rawValue
        self.selection=selection;self.profile=profile;self.detail=detail
        self.categories=categories.sorted();self.sourceMode=sourceMode;self.sourceFile=sourceFile;self.endpoint=endpoint;self.refresh=refresh
    }
    public func hasSameContents(as other: MapRecipe) -> Bool {
        styleVersion == other.styleVersion && name == other.name && geometry == other.geometry && shape == other.shape &&
        detail == other.detail && Set(categories) == Set(other.categories) &&
        sourceMode == other.sourceMode && sourceFile == other.sourceFile && endpoint == other.endpoint && refresh == other.refresh
    }
}

public struct HistoryItem: Codable, Identifiable, Sendable {
    public let id: String
    public let path: String
    public let name: String
    public let size: Int
    public let complete: Bool
    public let created: String
    public let origin: String
    public let state: String
    public let config: MapRecipe?
    public let areaKm2: Double?
    public var stateTitle: String {
        switch state {
        case "verified": "Geverifieerd"
        case "uploaded": "Verzonden"
        case "written_restart_required": "Herstart de GPS"
        case "finish_unconfirmed": "Afronding niet bevestigd"
        case "writing": "Overdracht onderbroken"
        case "failed": "Overdracht mislukt"
        case "verification_failed": "Controle mislukt"
        case "incomplete", "damaged": "Onvolledige backup"
        default: origin == "device_backup" ? "Backup bewaard" : "Klaar voor overdracht"
        }
    }
}
