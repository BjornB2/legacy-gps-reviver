// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

public struct MapPreview: Decodable, Sendable {
    public struct Feature: Decodable, Sendable {
        public let kind: String
        public let code: String
        public let resolution: Int
        public let name: String
        public let coordinates: [[Double]]
        public let holes: [[[Double]]]
    }
    public let version: Int
    public let detail: String
    public let boundary: [[Double]]
    public let boundaries: [[[Double]]]?
    public let features: [Feature]
}
