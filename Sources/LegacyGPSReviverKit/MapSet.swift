// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

/// One locally staged map. A device-only entry deliberately has no editable
/// recipe: rectangular metadata cannot reconstruct its source layers.
public struct MapSetEntry: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var recipe: MapRecipe?
    public var snapshotID: String?
    public var deviceMapID: String?
    public var deviceBounds: DeviceMapBounds?
    public var sourceIndexHash: String?
    public var removed: Bool

    public init(id:String=UUID().uuidString,name:String="Nieuwe kaart",recipe:MapRecipe?=nil,
                snapshotID:String?=nil,deviceMapID:String?=nil,deviceBounds:DeviceMapBounds?=nil,
                sourceIndexHash:String?=nil,removed:Bool=false) {
        self.id=id;self.name=name;self.recipe=recipe;self.snapshotID=snapshotID
        self.deviceMapID=deviceMapID;self.deviceBounds=deviceBounds
        self.sourceIndexHash=sourceIndexHash;self.removed=removed
    }

    public var editable: Bool {recipe != nil}
    public var hasBuild: Bool {snapshotID.map{!$0.isEmpty} ?? false}

    /// Bounds of the editable draft take precedence over the original device
    /// footprint. An invalid edited recipe must not display stale device bounds.
    public var bounds: DeviceMapBounds? {
        if recipe != nil {return selection.flatMap(Self.bounds(of:))}
        return deviceBounds.flatMap{Self.valid($0) ? $0 : nil}
    }

    public var selection: AreaSelection? {
        if let recipe {
            if let saved=recipe.selection,let rectangle=Self.rectangle(saved) {return rectangle}
            guard recipe.geometry.count>=3,
                  recipe.geometry.allSatisfy({$0.count==2 && LocationValidation.isCoordinate(latitude:$0[1],longitude:$0[0])}) else{return nil}
            var geometry=AreaSelection();geometry.shape = .polygon;geometry.closed=true
            geometry.vertices=recipe.geometry.map{GeoPoint($0[0],$0[1])}
            return Self.rectangle(geometry)
        }
        guard let bounds=deviceBounds,Self.valid(bounds) else{return nil}
        var result=AreaSelection();result.closed=true
        result.vertices=[GeoPoint(bounds.west,bounds.south),GeoPoint(bounds.east,bounds.south),
                         GeoPoint(bounds.east,bounds.north),GeoPoint(bounds.west,bounds.north)]
        return result.isReady ? result : nil
    }

    private static func valid(_ value:DeviceMapBounds)->Bool {
        LocationValidation.isCoordinate(latitude:value.south,longitude:value.west) &&
        LocationValidation.isCoordinate(latitude:value.north,longitude:value.east) &&
        value.south<value.north && value.west != value.east
    }

    private static func rectangle(_ source:AreaSelection)->AreaSelection? {
        guard source.closed,source.ring.count>=3,
              source.ring.allSatisfy({LocationValidation.isCoordinate(latitude:$0.latitude,longitude:$0.longitude)}) else{return nil}
        let result=source.enclosingRectangle()
        return result.isReady ? result : nil
    }

    private static func bounds(of selection:AreaSelection)->DeviceMapBounds? {
        let ring=selection.ring
        guard let first=ring.first else{return nil}
        let longitudes=ring.map { point -> Double in
            var longitude=point.longitude
            while longitude-first.longitude>180 {longitude-=360}
            while longitude-first.longitude < -180 {longitude+=360}
            return longitude
        }
        guard let west=longitudes.min(),let east=longitudes.max(),
              let south=ring.map(\.latitude).min(),let north=ring.map(\.latitude).max(),
              west<east,south<north else{return nil}
        func wrap(_ value:Double)->Double {(value+540).truncatingRemainder(dividingBy:360)-180}
        return DeviceMapBounds(west:wrap(west),south:south,east:wrap(east),north:north)
    }

    public static func == (lhs:Self,rhs:Self)->Bool {
        lhs.id==rhs.id && lhs.name==rhs.name && lhs.snapshotID==rhs.snapshotID &&
        lhs.deviceMapID==rhs.deviceMapID && lhs.deviceBounds==rhs.deviceBounds &&
        lhs.sourceIndexHash==rhs.sourceIndexHash && lhs.removed==rhs.removed &&
        sameRecipe(lhs.recipe,rhs.recipe)
    }

    private static func sameRecipe(_ lhs:MapRecipe?,_ rhs:MapRecipe?)->Bool {
        switch (lhs,rhs) {
        case (nil,nil):return true
        case let (.some(a),.some(b)):
            return a.styleVersion==b.styleVersion && a.name==b.name && a.geometry==b.geometry &&
            a.shape==b.shape && a.selection==b.selection && a.profile==b.profile && a.detail==b.detail &&
            a.categories==b.categories && a.sourceMode==b.sourceMode && a.sourceFile==b.sourceFile &&
            a.endpoint==b.endpoint && a.refresh==b.refresh
        default:return false
        }
    }
}

/// The editor document is independent of the connected GPS. Removed entries
/// remain in the document so Undo can restore their source and device identity.
public struct MapSetDraft: Codable, Equatable, Sendable {
    public var version: Int
    public var name: String
    public var entries: [MapSetEntry]
    public var baselineIndexHash: String?
    public var dirty: Bool

    public init(version:Int=1,name:String="Kaartset",entries:[MapSetEntry]=[],
                baselineIndexHash:String?=nil,dirty:Bool=false) {
        self.version=version;self.name=name;self.entries=entries
        self.baselineIndexHash=baselineIndexHash;self.dirty=dirty
    }

    public var activeEntries: [MapSetEntry] {entries.filter{!$0.removed}}
}
