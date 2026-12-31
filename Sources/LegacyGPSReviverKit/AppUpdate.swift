// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

/// Semantic release ordering, including prerelease precedence.
public struct AppVersion: Comparable, Sendable {
    private let numbers: [Int]
    private let prerelease: [String]
    public init?(_ tag: String) {
        let value=tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard let core=value.split(separator:"+",maxSplits:1).first else{return nil}
        let parts=core.split(separator:"-",maxSplits:1,omittingEmptySubsequences:false)
        let components=parts[0].split(separator:".",omittingEmptySubsequences:false)
        guard components.count == 3 else {return nil}
        var numbers:[Int]=[]
        for component in components {
            guard !component.isEmpty,component.allSatisfy({$0.isASCII && $0.isNumber}),let number=Int(component) else{return nil}
            numbers.append(number)
        }
        self.numbers=numbers
        prerelease=parts.count>1 ? parts[1].split(separator:".").map(String.init) : []
        if parts.count>1 && prerelease.isEmpty {return nil}
    }
    public static func < (lhs:Self,rhs:Self)->Bool {
        if lhs.numbers != rhs.numbers {return lhs.numbers.lexicographicallyPrecedes(rhs.numbers)}
        if lhs.prerelease.isEmpty {return false}
        if rhs.prerelease.isEmpty {return true}
        for (a,b) in zip(lhs.prerelease,rhs.prerelease) where a != b {
            if let ai=Int(a),let bi=Int(b) {return ai<bi}
            if Int(a) != nil {return true}
            if Int(b) != nil {return false}
            return a<b
        }
        return lhs.prerelease.count<rhs.prerelease.count
    }
}

public struct AppRelease: Decodable, Sendable, Equatable {
    public let tag_name: String
    public let html_url: String
    public let draft: Bool
    public let prerelease: Bool
    public struct Asset: Decodable, Sendable, Equatable {public let name:String}
    public let assets: [Asset]
    public var pageURL: URL? {
        guard let url=URL(string:html_url),url.scheme == "https",url.host == "github.com",
              url.path.hasPrefix("/BjornB2/legacy-gps-reviver/releases/tag/") else{return nil}
        return url
    }
    /// Manual checks may show skipped versions; source-only releases are not app updates.
    public static func newest(in releases:[Self],current:String,skipped:String?,manual:Bool)->Self? {
        guard let installed=AppVersion(current) else{return nil}
        return releases.filter { release in
            guard !release.draft,release.pageURL != nil,
                  release.assets.contains(where:{$0.name.hasSuffix("-universal.dmg")}),
                  let version=AppVersion(release.tag_name),version>installed else{return false}
            return true
        }.max {AppVersion($0.tag_name)! < AppVersion($1.tag_name)!}
        .flatMap { manual || $0.tag_name != skipped ? $0 : nil }
    }
}
