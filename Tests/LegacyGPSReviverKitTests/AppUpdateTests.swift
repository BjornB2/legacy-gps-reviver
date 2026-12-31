import Foundation
import Testing
@testable import LegacyGPSReviverKit

private func release(_ version:String,draft:Bool=false,prerelease:Bool=false,url:String?=nil,assets:Bool=true)->AppRelease {
    AppRelease(tag_name:version,html_url:url ?? "https://github.com/BjornB2/legacy-gps-reviver/releases/tag/\(version)",draft:draft,prerelease:prerelease,assets:assets ? [.init(name:"Legacy-GPS-Reviver-\(version)-universal.dmg")] : [])
}
@Test func releaseVersionsUseSemanticOrdering() {
    #expect(AppVersion("v0.10.0")! > AppVersion("0.9.9")!)
    #expect(AppVersion("1.0.0-beta.10")! > AppVersion("1.0.0-beta.2")!)
    #expect(AppVersion("1.0.0")! > AppVersion("1.0.0-rc.1")!)
    #expect(AppVersion("invalid") == nil)
    #expect(AppVersion("1.0") == nil)
    #expect(AppVersion("1.0.0-") == nil)
}
@Test func currentPreviewReleaseIsNotAnUpdate() {
    #expect(AppRelease.newest(in:[release("v0.1.0",prerelease:true)],current:"0.1.0",skipped:nil,manual:false) == nil)
}
@Test func skippedVersionIsSuppressedUntilANewerReleaseOrManualCheck() {
    let next=release("v0.2.0"),future=release("v0.3.0")
    #expect(AppRelease.newest(in:[next],current:"0.1.0",skipped:"v0.2.0",manual:false) == nil)
    #expect(AppRelease.newest(in:[next],current:"0.1.0",skipped:"v0.2.0",manual:true) == next)
    #expect(AppRelease.newest(in:[next,future],current:"0.1.0",skipped:"v0.2.0",manual:false) == future)
}
@Test func releaseSelectionRejectsDraftsMissingDownloadsAndExternalURLs() {
    let valid=release("v0.2.0")
    let candidates=[valid,release("v0.3.0",draft:true),release("v0.4.0",assets:false),release("v0.5.0",url:"https://example.com/download")]
    #expect(AppRelease.newest(in:candidates,current:"0.1.0",skipped:nil,manual:false) == valid)
}
