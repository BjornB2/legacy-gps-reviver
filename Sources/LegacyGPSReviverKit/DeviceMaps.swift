// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

public struct DeviceMapBounds: Codable, Sendable, Equatable {
    public let west: Double
    public let south: Double
    public let east: Double
    public let north: Double
    public init(west:Double,south:Double,east:Double,north:Double) {
        self.west=west;self.south=south;self.east=east;self.north=north
    }
}

public struct DeviceMapEntry: Codable, Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let size: Int
    public let allocatedSize: Int
    public let removable: Bool
    public let bounds: DeviceMapBounds?
    public init(id:String,name:String,size:Int,allocatedSize:Int,removable:Bool,bounds:DeviceMapBounds?=nil) {
        self.id=id;self.name=name;self.size=size;self.allocatedSize=allocatedSize;self.removable=removable;self.bounds=bounds
    }
}

public struct DeviceMapInventory: Codable, Sendable, Equatable {
    public let capacity: Int
    public let used: Int
    public let free: Int
    public let sharedBytes: Int
    public let maps: [DeviceMapEntry]
    public let indexHash: String
    public let snapshotID: String?
    public init(capacity:Int,used:Int,free:Int,sharedBytes:Int,maps:[DeviceMapEntry],indexHash:String,snapshotID:String?=nil) {
        self.capacity=capacity;self.used=used;self.free=free;self.sharedBytes=sharedBytes
        self.maps=maps;self.indexHash=indexHash;self.snapshotID=snapshotID
    }
    public var usedFraction: Double {
        guard capacity>0 else{return 0}
        return min(1,max(0,Double(used)/Double(capacity)))
    }
}

public struct MapAdditionPreview: Codable, Sendable, Equatable {
    public let incomingID:String
    public let name:String
    public let totalSize:Int
    public let capacity:Int
    public let free:Int
    public let indexHash:String
    public let preparedID:String
    public init(incomingID:String,name:String,totalSize:Int,capacity:Int,free:Int,indexHash:String,preparedID:String) {
        self.incomingID=incomingID;self.name=name;self.totalSize=totalSize;self.capacity=capacity
        self.free=free;self.indexHash=indexHash;self.preparedID=preparedID
    }
    public var fits:Bool {totalSize>=0 && totalSize<=capacity && free>=0}
}

public enum DeviceMapName {
    public static func normalized(_ value:String)->String {value.trimmingCharacters(in:.whitespacesAndNewlines)}
    public static func isValid(_ value:String)->Bool {
        let name=normalized(value)
        guard !name.isEmpty,name.unicodeScalars.count<=50,
              name.unicodeScalars.allSatisfy({!CharacterSet.controlCharacters.contains($0)}),
              name.data(using:.windowsCP1252,allowLossyConversion:false) != nil else{return false}
        return true
    }
}
