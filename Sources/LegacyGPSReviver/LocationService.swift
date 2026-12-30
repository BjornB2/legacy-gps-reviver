// SPDX-License-Identifier: GPL-2.0-or-later
import CoreLocation
import Foundation
import Observation
import LegacyGPSReviverKit

@Observable final class LocationService: NSObject, CLLocationManagerDelegate {
    private(set) var isLocating=false
    // Deliberately lazy: no Core Location manager or permission request at launch.
    @ObservationIgnored private var manager: CLLocationManager?
    @ObservationIgnored private var completion: ((Result<CLLocation,AppFailure>)->Void)?
    @ObservationIgnored private var timeout: Task<Void,Never>?
    @ObservationIgnored private var askedAuthorization=false
    @ObservationIgnored private var requestedFix=false
    var isServiceInitialized: Bool {manager != nil}

    func request(completion: @escaping (Result<CLLocation,AppFailure>)->Void) {
        guard !isLocating else{return}
        isLocating=true;self.completion=completion
        askedAuthorization=false;requestedFix=false
        if manager == nil {
            let value=CLLocationManager();value.desiredAccuracy=kCLLocationAccuracyHundredMeters
            manager=value;value.delegate=self
        }
        continueRequest()
    }
    private func continueRequest() {
        guard isLocating,let manager else{return}
        switch manager.authorizationStatus {
        case .notDetermined:
            if !askedAuthorization {askedAuthorization=true;manager.requestWhenInUseAuthorization()}
        case .authorizedAlways,.authorizedWhenInUse:
            guard !requestedFix else{return};requestedFix=true
            manager.requestLocation()
            timeout=Task { [weak self] in
                do {try await Task.sleep(for:.seconds(25))} catch{return}
                self?.finish(.failure(.message("Je locatie kon niet worden bepaald. Controleer wifi en Locatievoorzieningen en probeer opnieuw.")))
            }
        case .denied,.restricted:
            finish(.failure(.message("Locatietoegang staat uit. Geef Legacy GPS Reviver toegang via Systeeminstellingen → Privacy en beveiliging → Locatievoorzieningen.")))
        @unknown default:
            finish(.failure(.message("Locatievoorzieningen zijn niet beschikbaar.")))
        }
    }
    private func finish(_ result: Result<CLLocation,AppFailure>) {
        guard isLocating else{return}
        timeout?.cancel();timeout=nil;manager?.stopUpdatingLocation()
        isLocating=false;let callback=completion;completion=nil;callback?(result)
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in self?.continueRequest() }
    }
    nonisolated func locationManager(_ manager: CLLocationManager,didUpdateLocations locations: [CLLocation]) {
        guard let last=locations.last else{return}
        let latitude=last.coordinate.latitude,longitude=last.coordinate.longitude
        let accuracy=last.horizontalAccuracy,date=last.timestamp
        Task { @MainActor [weak self] in
            guard LocationValidation.isRecent(latitude:latitude,longitude:longitude,accuracy:accuracy,timestamp:date) else {
                self?.finish(.failure(.message("macOS leverde geen recente, geldige locatie. Probeer opnieuw.")));return
            }
            self?.finish(.success(CLLocation(coordinate:.init(latitude:latitude,longitude:longitude),altitude:0,
                horizontalAccuracy:accuracy,verticalAccuracy:-1,timestamp:date)))
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager,didFailWithError error: any Error) {
        let denied=(error as NSError).code == CLError.denied.rawValue
        Task { @MainActor [weak self] in
            self?.finish(.failure(.message(denied
                ? "Locatietoegang staat uit. Controleer Locatievoorzieningen in Systeeminstellingen."
                : "Je locatie kon niet worden bepaald. Controleer wifi en probeer opnieuw.")))
        }
    }
}
