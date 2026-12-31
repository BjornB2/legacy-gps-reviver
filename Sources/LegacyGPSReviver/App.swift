// SPDX-License-Identifier: GPL-2.0-or-later
import AppKit
import SwiftUI
import LegacyGPSReviverKit

// The macOS 27 CLT SDK exposes a State macro without its plugin.
// An alias selects the supported property wrapper, also available on macOS 26.
typealias ViewState<Value> = SwiftUI.State<Value>

func T(_ text: String) -> String {L10n.tr(text)}

@main struct ReviverApp: App {
    @NSApplicationDelegateAdaptor(ReviverDelegate.self) private var delegate
    @ViewState<AppModel> private var model=AppModel()
    @ViewState<UpdateController> private var updates=UpdateController()
    @ObservedObject private var menu=MenuState.shared
    @AppStorage("accent") private var accent="blue"
    @AppStorage("appLanguage") private var language="system"
    init() {
        if let path=ProcessInfo.processInfo.environment["REVIVER_PUBLIC_DEMO"] {
            do {try PublicDemo.run(path:path)}
            catch {fputs("PUBLIC DEMO FAIL: \(error)\n",stderr);exit(1)}
        }
        if ProcessInfo.processInfo.environment["REVIVER_LOCALIZATION_CHECK"] == "1" {
            do {try LocalizationCheck.run();exit(0)}
            catch {fputs("HEADLESS LOCALIZATION FAIL: \(error)\n",stderr);exit(1)}
        }
        if ProcessInfo.processInfo.environment["REVIVER_SELECTION_CHECK"] == "1" {
            do {try SelectionCheck.run();exit(0)}
            catch {fputs("HEADLESS SELECTION FAIL: \(error)\n",stderr);exit(1)}
        }
        if ProcessInfo.processInfo.environment["REVIVER_MAPSET_BUILD_CHECK"] == "1" {
            do {try MapSetBuildCheck.run();exit(0)}
            catch {fputs("HEADLESS MAPSET BUILD FAIL: \(error)\n",stderr);exit(1)}
        }
        if let path=ProcessInfo.processInfo.environment["REVIVER_MAPSET_CHECK"] {
            do {try MapSetCheck.run(path:path);exit(0)}
            catch {fputs("HEADLESS MAPSET FAIL: \(error)\n",stderr);exit(1)}
        }
        if let path=ProcessInfo.processInfo.environment["REVIVER_DEVICE_VIEW_CHECK"] {
            do {try DeviceViewCheck.run(path:path);exit(0)}
            catch {fputs("HEADLESS DEVICE FAIL: \(error)\n",stderr);exit(1)}
        }
        if let path=ProcessInfo.processInfo.environment["REVIVER_RENDER_CHECK"] {
            do {try PreviewCheck.run(path:path);exit(0)}
            catch {fputs("HEADLESS PREVIEW FAIL: \(error)\n",stderr);exit(1)}
        }
    }
    var body: some Scene {
        Window("Legacy GPS Reviver",id:"main") {
            ContentView(model:model).tint(accentColor)
                .environment(\.locale,L10n.locale).id(language)
                .background(WindowFocusFix())
                .task {
                    try? await Task.sleep(for:.seconds(8))
                    guard !Task.isCancelled else{return}
                    await updates.check(manual:false)
                }
                .alert(updates.title,isPresented:$updates.showingAlert) {
                    if updates.release != nil {
                        Button(T("Open downloadpagina")){updates.openDownload()}
                        Button(T("Sla deze versie over")){updates.skip()}
                        Button(T("Later"),role:.cancel){}
                    } else {Button(T("OK"),role:.cancel){}}
                } message: {Text(updates.message)}
        }
        .defaultSize(width:1360,height:840)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after:.appInfo) {
                Button(T("Zoek naar updates…")){Task {await updates.check(manual:true)}}
                    .disabled(updates.checking || menu.busy)
            }
            SidebarCommands()
            InspectorCommands()
            ToolbarCommands()
            CommandGroup(replacing:.newItem) {
                Button(T("Nieuwe kaart")){model.addMapSetRectangle()}.keyboardShortcut("n").disabled(menu.busy)
                Button(T("Importeer kaartbestand…")){model.importImage()}.keyboardShortcut("o").disabled(menu.busy)
                Button(T("Importeer backupmap…")){model.importBackup()}.disabled(menu.busy)
            }
            CommandMenu(T("Kaart")) {
                Button(T("Bouw kaartset")){model.buildMapSet()}.keyboardShortcut("b",modifiers:[.shift,.command]).disabled(!model.mapSetCanBuild)
                Button(T("Kaartgeschiedenis")){model.page = .history}.keyboardShortcut("h",modifiers:[.shift,.command])
                Button(T("GPS-apparaat")){model.page = .device}.keyboardShortcut("d",modifiers:[.shift,.command])
                Button(T("Mijn locatie")){model.goToMyLocation()}.keyboardShortcut("l",modifiers:[.shift,.command]).disabled(menu.busy)
                Divider()
                Button(T("Ga naar GPS-positie")){model.goToGPSLocation()}.disabled(menu.busy)
                Button(T("Toon selectie")){model.focusSelection()}
                Button(T("Stop tekenen")){model.drawing=false}
            }
            CommandGroup(replacing:.help) {
                Link(T("OpenStreetMap-bronvermelding"),destination:URL(string:"https://www.openstreetmap.org/copyright")!)
            }
        }
        Settings { PreferencesView(model:model).tint(accentColor).environment(\.locale,L10n.locale).id(language).background(WindowFocusFix()) }
            .windowResizability(.contentSize)
    }
    private var accentColor: Color {
        switch accent {case "green": .green;case "orange": .orange;case "purple": .purple;default: .blue}
    }
}

final class ReviverDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard MenuState.shared.busy && ["restore","remove-map","add-map","write-map-set","write-set"].contains(MenuState.shared.operation) else {return .terminateNow}
        let alert=NSAlert();alert.messageText=T("De kaartoverdracht loopt nog")
        alert.informativeText=T("Laat de overdracht afronden voordat je de app afsluit. Anders kan de kaartset onvolledig achterblijven.")
        alert.addButton(withTitle:T("Laat overdracht afronden"));alert.runModal()
        return .terminateCancel
    }
}

struct PreferencesView: View {
    @Bindable var model: AppModel
    @AppStorage("overpassEndpoint") private var endpoint="https://overpass-api.de/api/interpreter"
    @AppStorage("pythonPath") private var python=""
    @AppStorage("baud") private var baud=115200
    @AppStorage("accent") private var accent="blue"
    @AppStorage("appLanguage") private var language="system"
    @AppStorage("automaticallyCheckForUpdates") private var automaticUpdates=true
    var body: some View {
        TabView(selection:$model.settingsTab) {
            Form {
                Picker(T("Taal"),selection:$language) {
                    Text(T("Automatisch (macOS)")).tag("system")
                    ForEach(L10n.supported,id:\.self) {code in
                        Text(L10n.languageNames[code] ?? code).tag(code)
                    }
                }.onChange(of:language){L10n.applyPreference(language)}
                    .disabled(model.busy || model.locations.isLocating)
                Text(T("Systeemvensters kunnen een herstart van de app vereisen.")).font(.caption).foregroundStyle(.secondary)
                Picker(T("Accentkleur"),selection:$accent) {
                    Text(T("Blauw")).tag("blue");Text(T("Groen")).tag("green")
                    Text(T("Oranje")).tag("orange");Text(T("Paars")).tag("purple")
                }
                LabeledContent(T("Weergave"),value:T("Volgt macOS"))
                LabeledContent(T("App"),value:"Legacy GPS Reviver · \(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.2.0")")
                Toggle(T("Automatisch naar updates zoeken"),isOn:$automaticUpdates)
                Text(T("New maps for legacy Garmin GPS devices.")).foregroundStyle(.secondary)
                Text(T("Onafhankelijk open-sourceproject. Niet verbonden aan of goedgekeurd door Garmin."))
                    .font(.caption).foregroundStyle(.secondary)
            }.formStyle(.grouped).tabItem{Label(T("Algemeen"),systemImage:"gearshape")}.tag("general")
            Form {
                Section(T("OpenStreetMap")) {
                    Text(T("Standaard bewaart de app regionale extracten op deze Mac. Gebieden en kaartinhoud worden daarna lokaal verwerkt."))
                        .font(.caption).foregroundStyle(.secondary)
                    TextField(T("Alternatieve online server"),text:$endpoint)
                    Text(T("Wereldwijde open data; dekking verschilt per gebied. Voor lokaal persoonlijk gebruik kun je een publieke server gebruiken. Kies voor grootschalig gebruik een eigen server of lokale extracten."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section(T("Lokale verwerking")) {
                    TextField(T("Python-omgeving"),text:$python,prompt:Text(T("Automatisch uit buildconfiguratie")))
                    Text(T("Een Python 3.14-omgeving met de pakketten uit backend/requirements.txt. De kaartcompiler wordt met de app gebundeld."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.formStyle(.grouped).tabItem{Label(T("Kaartbronnen"),systemImage:"globe")}.tag("sources")
            Form {
                Picker(T("Overdrachtssnelheid"),selection:$baud) {
                    Text(T("115200 baud")).tag(115200);Text(T("57600 baud")).tag(57600)
                }
                Text(T("eMap 2.90 is getest. Andere modellen krijgen pas kaartschrijftoegang na een getest apparaatprofiel."))
                    .font(.callout).foregroundStyle(.secondary)
                Text(T("De GPS moet na kaartschrijven opnieuw worden gestart. Controleer daarna vanuit de kaartgeschiedenis alle bestanden."))
                    .font(.callout).foregroundStyle(.secondary)
            }.formStyle(.grouped).tabItem{Label(T("Verbinding"),systemImage:"cable.connector")}.tag("connection")
        }.padding(Space.sm).frame(width:580,height:tabHeight).fixedSize()
    }
    private var tabHeight: CGFloat {
        switch model.settingsTab {case "sources": 300;case "connection": 212;default: 350}
    }
}

struct WindowFocusFix: NSViewRepresentable {
    func makeNSView(context: Context) -> FocusView { FocusView() }
    func updateNSView(_ view: FocusView, context: Context) {}
    final class FocusView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.initialFirstResponder=nil
            Task { @MainActor [weak window] in
                try? await Task.sleep(for:.milliseconds(150));window?.makeFirstResponder(nil)
            }
        }
    }
}
