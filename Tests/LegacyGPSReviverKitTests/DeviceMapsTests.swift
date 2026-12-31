import Foundation
import Testing
@testable import LegacyGPSReviverKit

@Test func deviceInventoryDecodesActualSpaceAndOptionalBounds() throws {
    let data=Data(#"{"event":"deviceMaps","capacity":8388608,"used":1048576,"free":7340032,"sharedBytes":4096,"maps":[{"id":"63000001","name":"Test area","size":1044480,"allocatedSize":1044480,"removable":true,"bounds":{"west":13.4,"south":52.3,"east":13.5,"north":52.4}}],"indexHash":"device-index"}"#.utf8)
    let inventory=try JSONDecoder().decode(DeviceMapInventory.self,from:data)
    #expect(inventory.capacity==inventory.used+inventory.free)
    #expect(inventory.usedFraction==0.125)
    #expect(inventory.maps.first?.bounds?.west==13.4)
    #expect(inventory.snapshotID==nil)
}

@Test func inventoryWithoutMapBoundsRemainsReadable() throws {
    let data=Data(#"{"capacity":8388608,"used":4096,"free":8384512,"sharedBytes":4096,"maps":[{"id":"unknown","name":"External map","size":0,"allocatedSize":0,"removable":false}],"indexHash":"read-from-device"}"#.utf8)
    let inventory=try JSONDecoder().decode(DeviceMapInventory.self,from:data)
    #expect(inventory.maps.first?.bounds==nil)
    #expect(inventory.maps.first?.removable==false)
}

@Test func deviceSpaceProgressClampsInvalidCapacityValues() {
    let empty=DeviceMapInventory(capacity:0,used:1,free:0,sharedBytes:0,maps:[],indexHash:"")
    let full=DeviceMapInventory(capacity:10,used:11,free:0,sharedBytes:0,maps:[],indexHash:"")
    #expect(empty.usedFraction==0)
    #expect(full.usedFraction==1)
}

@Test func mapAdditionPreviewUsesExactCombinedCardSize() throws {
    let data=Data(#"{"event":"additionPreview","incomingID":"incoming","name":"My area","totalSize":8388608,"capacity":8388608,"free":0,"indexHash":"live-index","preparedID":"prepared-map-set"}"#.utf8)
    let preview=try JSONDecoder().decode(MapAdditionPreview.self,from:data)
    #expect(preview.fits)
    #expect(preview.incomingID=="incoming")
    let tooLarge=MapAdditionPreview(incomingID:"incoming",name:"My area",totalSize:8389120,capacity:8388608,free:-512,indexHash:"live-index",preparedID:"prepared-map-set")
    #expect(!tooLarge.fits)
}

@Test func GPSMapNamesStayWithinDeviceEncodingAndLength() {
    #expect(DeviceMapName.isValid("  Côte d’Azur  "))
    #expect(DeviceMapName.normalized("  Côte d’Azur  ")=="Côte d’Azur")
    #expect(DeviceMapName.isValid(String(repeating:"a",count:50)))
    #expect(!DeviceMapName.isValid(String(repeating:"a",count:51)))
    #expect(!DeviceMapName.isValid(" "))
    #expect(!DeviceMapName.isValid("Harbour ⛵"))
    #expect(!DeviceMapName.isValid("Area\nName"))
}
