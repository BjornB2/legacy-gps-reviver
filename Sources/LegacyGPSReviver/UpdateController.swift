// SPDX-License-Identifier: GPL-2.0-or-later
import AppKit
import Foundation
import Observation
import LegacyGPSReviverKit

@Observable final class UpdateController {
    private(set) var checking=false
    var showingAlert=false
    private(set) var release:AppRelease?
    private(set) var message=""
    var title:String {release == nil ? T("Zoek naar updates") : T("Update beschikbaar")}

    func check(manual:Bool) async {
        guard !checking else{return}
        let defaults=UserDefaults.standard
        if !manual {
            guard defaults.object(forKey:"automaticallyCheckForUpdates") as? Bool ?? true else{return}
            if let last=defaults.object(forKey:"lastSuccessfulUpdateCheck") as? Date,Date().timeIntervalSince(last)<86400 {return}
        }
        checking=true
        defer {checking=false}
        do {
            var request=URLRequest(url:URL(string:"https://api.github.com/repos/BjornB2/legacy-gps-reviver/releases?per_page=30")!)
            request.timeoutInterval=20
            request.setValue("application/vnd.github+json",forHTTPHeaderField:"Accept")
            request.setValue("LegacyGPSReviver",forHTTPHeaderField:"User-Agent")
            let (data,response)=try await URLSession.shared.data(for:request)
            guard let http=response as? HTTPURLResponse,http.statusCode == 200 else {throw URLError(.badServerResponse)}
            let releases=try JSONDecoder().decode([AppRelease].self,from:data)
            defaults.set(Date(),forKey:"lastSuccessfulUpdateCheck")
            let current=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.1.0"
            release=AppRelease.newest(in:releases,current:current,skipped:defaults.string(forKey:"skippedUpdateVersion"),manual:manual)
            if let release {
                message=L10n.tr("Versie {0} is beschikbaar. Je gebruikt {1}. De downloadpagina wordt in je browser geopend; installeren doe je zelf.").replacingOccurrences(of:"{0}",with:release.tag_name).replacingOccurrences(of:"{1}",with:current)
            } else {message=T("Je gebruikt de nieuwste beschikbare versie.")}
            // Keep a pending notice until the app is active and the GPS operation has finished.
            if !manual,release != nil {
                while MenuState.shared.busy || !NSApp.isActive {
                    try await Task.sleep(for:.seconds(2))
                }
                guard !Task.isCancelled else{return}
            }
            if manual || release != nil {showingAlert=true}
        } catch is CancellationError {
            return
        } catch {
            release=nil
            message=T("Controleren op updates is niet gelukt. Probeer het later opnieuw.")
            if manual {showingAlert=true}
        }
    }
    func skip() {
        if let release {UserDefaults.standard.set(release.tag_name,forKey:"skippedUpdateVersion")}
    }
    func openDownload() {
        if let url=release?.pageURL {NSWorkspace.shared.open(url)}
    }
}
