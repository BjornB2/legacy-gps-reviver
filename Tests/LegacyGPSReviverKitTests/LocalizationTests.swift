import Foundation
import Testing
@testable import LegacyGPSReviverKit

@Test func supportedLanguageResolution() {
    #expect(L10n.resolvedLanguage(preference:"de",preferred:["nl-NL"]) == "de")
    #expect(L10n.resolvedLanguage(preference:"system",preferred:["it-IT","fr-CA"]) == "fr")
    #expect(L10n.resolvedLanguage(preference:"system",preferred:["es_MX"]) == "es")
    #expect(L10n.resolvedLanguage(preference:"system",preferred:["ja"]) == "en")
}
@Test func everyCatalogContainsAllKeysAndPreservesArguments() {
    #expect(L10n.keys.count >= 400)
    for language in ["en","fr","de","es"] {
        #expect(L10n.tr("Kaart maken",language:language) != "Kaart maken")
    }
    let regex=try! NSRegularExpression(pattern:#"\{\d+\}"#)
    for language in L10n.supported {
        #expect(L10n.missingKeys(language:language).isEmpty)
        for key in L10n.keys {
            let translated=L10n.tr(key,language:language)
            func tokens(_ text:String)->[String] {
                regex.matches(in:text,range:NSRange(text.startIndex...,in:text)).map{(text as NSString).substring(with:$0.range)}.sorted()
            }
            #expect(tokens(key) == tokens(translated))
        }
        #expect(L10n.tr("Lisbon private {7}.img",language:language) == "Lisbon private {7}.img")
    }
}
