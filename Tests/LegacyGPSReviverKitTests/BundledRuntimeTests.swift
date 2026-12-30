// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Testing
@testable import LegacyGPSReviverKit

@Test func bundledPythonRelocatesAndNeverCrossesArchitectures() throws {
    let fm=FileManager.default
    let temporary=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {try? fm.removeItem(at:temporary)}
    let first=temporary.appendingPathComponent("A")
    let second=temporary.appendingPathComponent("B")
    let relative="runtimes/\(BundledRuntime.architecture)/python/bin/python3.14"
    let binary=first.appendingPathComponent(relative)
    try fm.createDirectory(at:binary.deletingLastPathComponent(),withIntermediateDirectories:true)
    try Data("#!/bin/sh\nexit 0\n".utf8).write(to:binary)
    try fm.setAttributes([.posixPermissions:0o755],ofItemAtPath:binary.path)
    #expect(BundledRuntime.python(in:first)==binary)
    try fm.moveItem(at:first,to:second)
    #expect(BundledRuntime.python(in:first)==nil)
    #expect(BundledRuntime.python(in:second)==second.appendingPathComponent(relative))
    let other=BundledRuntime.architecture == "arm64" ? "x86_64" : "arm64"
    try fm.moveItem(at:second.appendingPathComponent("runtimes/\(BundledRuntime.architecture)"),
                    to:second.appendingPathComponent("runtimes/\(other)"))
    #expect(BundledRuntime.python(in:second)==nil)
    #expect(BundledRuntime.python(in:nil)==nil)
}
