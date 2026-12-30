// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

/// Resolves only the runtime matching this executable's architecture.
/// Paths are derived afresh from Resources so moving the app needs no settings.
public enum BundledRuntime {
    public static var architecture: String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unsupported"
        #endif
    }

    public static func python(in resources: URL?) -> URL? {
        guard let resources, architecture != "unsupported" else { return nil }
        let executable=resources.appendingPathComponent("runtimes/\(architecture)/python/bin/python3.14")
        return FileManager.default.isExecutableFile(atPath:executable.path) ? executable : nil
    }
}
