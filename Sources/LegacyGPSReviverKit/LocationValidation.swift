// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

public enum LocationValidation {
    public static func isCoordinate(latitude: Double,longitude: Double) -> Bool {
        latitude.isFinite && longitude.isFinite && abs(latitude)<=90 && abs(longitude)<=180
    }
    public static func isRecent(latitude: Double,longitude: Double,accuracy: Double,timestamp: Date,now: Date=Date()) -> Bool {
        isCoordinate(latitude:latitude,longitude:longitude) && accuracy.isFinite && accuracy>=0 &&
        abs(now.timeIntervalSince(timestamp))<=120
    }
}
