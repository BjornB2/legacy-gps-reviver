// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

public enum L10n {
    public static let supported=["nl","en","fr","de","es"]
    public static let languageNames=["nl":"Nederlands","en":"English","fr":"Français","de":"Deutsch","es":"Español"]
    public static func resolvedLanguage(preference: String,preferred: [String]) -> String {
        if supported.contains(preference) {return preference}
        for value in preferred {
            let code=value.lowercased().split(whereSeparator:{$0 == "-" || $0 == "_"}).first.map(String.init) ?? value
            if supported.contains(code) {return code}
        }
        return "en"
    }
    public static var language: String {
        if let override=ProcessInfo.processInfo.environment["REVIVER_LANGUAGE"],supported.contains(override) {return override}
        let global=UserDefaults.standard.persistentDomain(forName:UserDefaults.globalDomain)?["AppleLanguages"] as? [String]
        return resolvedLanguage(preference:UserDefaults.standard.string(forKey:"appLanguage") ?? "system",preferred:global ?? Locale.preferredLanguages)
    }
    public static var locale: Locale {Locale(identifier:language)}
    public static func applyPreference(_ value: String) {
        if value == "system" {UserDefaults.standard.removeObject(forKey:"AppleLanguages")}
        else if supported.contains(value) {UserDefaults.standard.set([value],forKey:"AppleLanguages")}
    }
    public static let resourceBundle: Bundle = {
        if let url=Bundle.main.resourceURL?.appendingPathComponent("LegacyGPSReviver_LegacyGPSReviverKit.bundle"),let bundle=Bundle(url:url) {return bundle}
        #if DEBUG
        return Bundle.module
        #else
        return Bundle.main
        #endif
    }()
    private static let bundles: [String:Bundle] = Dictionary(uniqueKeysWithValues:supported.compactMap { code in
        guard let path=resourceBundle.path(forResource:code,ofType:"lproj"),let bundle=Bundle(path:path) else{return nil}
        return (code,bundle)
    })
    public static let keys: [String] = {
        guard let url=resourceBundle.url(forResource:"LocalizationKeys",withExtension:"json"),let data=try? Data(contentsOf:url),let value=try? JSONDecoder().decode([String].self,from:data) else{return []}
        return value
    }()
    private static let keySet=Set(keys)
    private struct Pattern: Sendable {
        let key: String
        let regex: NSRegularExpression
        let indices: [Int]
    }
    private static let placeholder=try! NSRegularExpression(pattern:#"\{(\d+)\}"#)
    private static let patterns: [Pattern] = keys.filter{$0.contains("{0}")}.sorted{$0.count>$1.count}.compactMap { key in
        let value=key as NSString
        let matches=placeholder.matches(in:key,range:NSRange(location:0,length:value.length))
        var pattern="^",offset=0,indices:[Int]=[]
        for match in matches {
            pattern+=NSRegularExpression.escapedPattern(for:value.substring(with:NSRange(location:offset,length:match.range.location-offset)))+"(.*?)"
            indices.append(Int(value.substring(with:match.range(at:1))) ?? 0)
            offset=match.range.location+match.range.length
        }
        pattern+=NSRegularExpression.escapedPattern(for:value.substring(from:offset))+"$"
        guard let regex=try? NSRegularExpression(pattern:pattern,options:[.dotMatchesLineSeparators]) else{return nil}
        return Pattern(key:key,regex:regex,indices:indices)
    }
    private static let prefixes=keys.filter{!$0.contains("{0}") && ($0.hasSuffix(":") || $0.hasSuffix(" ")) && $0.trimmingCharacters(in:.whitespaces).count>4}.sorted{$0.count>$1.count}
    private static func lookup(_ key: String,_ code: String) -> String {
        bundles[code]?.localizedString(forKey:key,value:key,table:nil) ?? key
    }
    public static func missingKeys(language: String) -> [String] {
        keys.filter{bundles[language]?.localizedString(forKey:$0,value:"__missing_translation__",table:nil)=="__missing_translation__" || bundles[language]==nil}
    }
    public static func tr(_ text: String,language code: String?=nil) -> String {
        translate(text,code:code ?? language,depth:0)
    }
    private static func translate(_ text: String,code: String,depth: Int) -> String {
        guard depth<4 else{return text}
        if keySet.contains(text) {return lookup(text,code)}
        let original=text as NSString,range=NSRange(location:0,length:original.length)
        for pattern in patterns {
            guard let match=pattern.regex.firstMatch(in:text,range:range) else{continue}
            var args: [Int:String]=[:]
            for (position,index) in pattern.indices.enumerated() {
                var value=original.substring(with:match.range(at:position+1))
                if index==0 && (pattern.key.hasPrefix("Overdracht gestopt bij") || pattern.key.hasPrefix("Online bron niet beschikbaar") || pattern.key == "{0}: nog {1} seconden.") {
                    value=translate(value,code:code,depth:depth+1)
                }
                args[index]=value
            }
            let result=NSMutableString(string:lookup(pattern.key,code))
            for token in placeholder.matches(in:result as String,range:NSRange(location:0,length:result.length)).reversed() {
                let index=Int(result.substring(with:token.range(at:1))) ?? -1
                if let value=args[index] {result.replaceCharacters(in:token.range,with:value)}
            }
            return result as String
        }
        for prefix in prefixes where text.hasPrefix(prefix) {
            return lookup(prefix,code)+translate(String(text.dropFirst(prefix.count)),code:code,depth:depth+1)
        }
        return text
    }
}
