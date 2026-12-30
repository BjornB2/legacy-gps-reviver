// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import LegacyGPSReviverKit

enum LocalizationCheck {
    static func run() throws {
        guard L10n.resourceBundle.bundleURL.path.hasPrefix(Bundle.main.bundleURL.path) else {
            throw AppFailure.message("Localization resources are outside the installed app")
        }
        guard L10n.keys.count >= 400 else {throw AppFailure.message("Localization keys missing")}
        for code in L10n.supported {
            guard L10n.missingKeys(language:code).isEmpty,
                  Bundle.main.path(forResource:"InfoPlist",ofType:"strings",inDirectory:nil,forLocalization:code) != nil else {
                throw AppFailure.message("Incomplete localization: \(code)")
            }
            print("\(code): \(L10n.tr("Kaart maken",language:code)) — \(L10n.keys.count) keys")
        }
        print("HEADLESS LOCALIZATION PASS")
    }
}
