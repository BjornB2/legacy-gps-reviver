import Foundation
import Testing
@testable import LegacyGPSReviverKit

@Test func locationRejectsInvalidOrStaleFixes() {
    let date=Date(timeIntervalSince1970:1_000_000)
    #expect(LocationValidation.isRecent(latitude:52.37,longitude:4.9,accuracy:100,timestamp:date,now:date))
    #expect(!LocationValidation.isRecent(latitude:52.37,longitude:4.9,accuracy:-1,timestamp:date,now:date))
    #expect(!LocationValidation.isRecent(latitude:52.37,longitude:4.9,accuracy:100,timestamp:date.addingTimeInterval(-3600),now:date))
    #expect(!LocationValidation.isCoordinate(latitude:.nan,longitude:4.9))
    #expect(!LocationValidation.isCoordinate(latitude:91,longitude:4.9))
    #expect(!LocationValidation.isCoordinate(latitude:52,longitude:181))
}
