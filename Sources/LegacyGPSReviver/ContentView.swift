// SPDX-License-Identifier: GPL-2.0-or-later
import AppKit
import SwiftUI
import LegacyGPSReviverKit

enum Space {
    static let xs: CGFloat=4, sm: CGFloat=8, md: CGFloat=12, lg: CGFloat=16, xl: CGFloat=20, xxl: CGFloat=24
}

struct ContentView: View {
    @Bindable var model: AppModel
    @Environment(\.openSettings) private var openSettings
    var body: some View {
        NavigationSplitView {
            List(selection:$model.page) {
                Section(T("Werkruimte")) {
                    ForEach(WorkspacePage.allCases) { page in
                        Label(T(page.title),systemImage:page.symbol).tag(page)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min:180,ideal:208,max:260)
            .safeAreaInset(edge:.bottom) { sidebarStatus }
        } detail: {
            Group {
                switch model.page {
                case .compose: compose
                case .history: HistoryView(model:model)
                case .device: DeviceView(model:model)
                }
            }
            .navigationTitle(T(model.page.title))
            .safeAreaInset(edge:.bottom,spacing:0) { OperationStatus(model:model) }
        }
        .inspector(isPresented:$model.showInspector) {
            if model.page == .compose { MapInspector(model:model).inspectorColumnWidth(min:284,ideal:304,max:360) }
            else if model.page == .history { HistoryInspector(model:model).inspectorColumnWidth(min:284,ideal:304,max:360) }
            else { DeviceHelp().inspectorColumnWidth(min:284,ideal:304,max:360) }
        }
        .toolbar {
            ToolbarItem(placement:.primaryAction) {
                Button(T("Instellingen tonen"),systemImage:"sidebar.trailing") { model.showInspector.toggle() }
                    .help(T("Toon of verberg de inspector (⌃⌘I)"))
                    .keyboardShortcut("i",modifiers:[.control,.command])
            }
        }
        .frame(minWidth:1100,minHeight:680)
        .task {
            await model.start()
            if let port=ProcessInfo.processInfo.environment["REVIVER_CONNECT_PORT"] {
                model.port=port;await model.run("probe",config:["port":port])
            }
            if ProcessInfo.processInfo.environment["REVIVER_SELF_TEST"] != nil { await SmokeRunner.run(model:model) }
            else { SnapshotRunner.runIfRequested(model:model,openSettings:openSettings) }
        }
        .sheet(item:$model.sendCandidate) { item in TransferConfirmation(model:model,item:item) }
        .sheet(item:$model.removeCandidate) { map in DeviceMapRemovalConfirmation(model:model,map:map) }
        .sheet(isPresented:$model.showingLog) { LogView(model:model) }
        .onExitCommand { model.drawing=false }
    }
    private var sidebarStatus: some View {
        VStack(alignment:.leading,spacing:Space.sm) {
            Divider()
            Label(T(model.device?.name ?? "Geen GPS verbonden"),systemImage:model.device == nil ? "cable.connector" : "checkmark.circle")
                .font(.caption).lineLimit(2)
            Text(T("Legacy GPS Reviver")).font(.caption).foregroundStyle(.secondary)
        }.padding(Space.md)
    }
    private var compose: some View {
        SelectionMap(model:model)
            .overlay(alignment:.bottomTrailing) {
                Button {model.goToMyLocation()} label: {
                    Image(systemName:"scope")
                        .font(.system(size:18,weight:.medium))
                        .frame(width:36,height:36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(.regularMaterial,in:RoundedRectangle(cornerRadius:8))
                .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(.primary.opacity(0.12)))
                .disabled(model.busy || model.locations.isLocating)
                .accessibilityLabel(T("Mijn locatie"))
                .help(T("Ga naar je huidige locatie (⇧⌘L)"))
                .padding(.trailing,10).padding(.bottom,92)
            }
            .overlay(alignment:.topTrailing) {
                VStack(alignment:.trailing,spacing:Space.sm) {
                    if model.mapPreview != nil,model.built?.id == model.previewID {
                        Toggle(T("Kaartvoorbeeld"),isOn:$model.showPreview)
                            .help(T("Kaartinhoud van de laatste build. Geen exacte weergave van het Garmin-scherm."))
                    }
                    Toggle(T("Toon kaarten op GPS"),isOn:Binding(get:{model.showDeviceMaps},set:{model.setDeviceMapsVisible($0)}))
                        .help(T("Rechthoekige kaartgrenzen uit de GPS"))
                        .disabled(model.busy)
                }.toggleStyle(.switch).controlSize(.small)
                    .padding(Space.sm).background(.regularMaterial,in:RoundedRectangle(cornerRadius:8))
                    .padding(Space.lg)
            }
            .overlay(alignment:.topLeading) {
                if model.drawing {
                    HStack(spacing:Space.md) {
                        Image(systemName:model.selection.shape.symbol)
                        Text(T("Sleep tussen twee tegenoverliggende hoeken."))
                        Button(T("Gereed")) { model.drawing=false }
                    }
                    .padding(Space.md).background(.regularMaterial,in:RoundedRectangle(cornerRadius:12))
                    .padding(Space.lg)
                }
            }
            .overlay(alignment:.bottomLeading) {
                HStack(spacing:Space.sm) {
                    Image(systemName:"info.circle")
                    Text(T(model.visiblePreview == nil ? "Voorbeeldkaart van Apple. De GPS-kaart wordt uit OpenStreetMap gebouwd." : "Kaartvoorbeeld: OpenStreetMap · ODbL. Garmin-weergave kan afwijken."))
                }.font(.caption).padding(Space.sm).background(.regularMaterial,in:RoundedRectangle(cornerRadius:8))
                    .padding(.leading,Space.lg).padding(.bottom,32)
            }
            .toolbar {
                ToolbarItem(placement:.principal) {
                    HStack(spacing:Space.sm) {
                        Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                        TextField(T("Zoek een plaats, wereldwijd"),text:$model.searchText)
                            .textFieldStyle(.plain).frame(width:240).onSubmit{model.search()}
                            .accessibilityLabel(T("Zoek een plaats"))
                        if model.searchBusy { ProgressView().controlSize(.small) }
                        else { Button(T("Zoeken"),systemImage:"arrow.forward"){model.search()}.labelStyle(.iconOnly).buttonStyle(.plain).help(T("Zoek de ingevoerde plaats")) }
                    }.padding(.horizontal,Space.sm)
                }

            }
    }
}

struct MapInspector: View {
    @Bindable var model: AppModel
    @ViewState<Bool> private var showCoordinates=false
    var body: some View {
        VStack(spacing:0) {
            Form {
                Section(T("Gebied")) {
                    TextField(T("Kaartnaam"),text:$model.name).onChange(of:model.name){model.persist()}
                    HStack {
                        Text(T(model.selection.isReady ? model.selection.areaKm2.formatted(.number.locale(L10n.locale).precision(.fractionLength(1)))+" km²" : "Nog geen gebied"))
                            .monospacedDigit().foregroundStyle(.secondary)
                        Spacer()
                        Button(T(model.drawing ? "Stop tekenen" : "Teken gebied")) { model.drawing.toggle() }
                    }
                    if model.selection.isReady {
                        Text(T("Sleep de randen of hoekpunten om het gebied aan te passen."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button(T("Coördinaten…")){showCoordinates=true}
                        .help(T("Voer het gebied in met het toetsenbord"))
                }
                Section(T("Kaartinhoud")) {
                    Picker(T("Detailniveau"),selection:$model.detail) {
                        Text(T("Compact")).tag("overview")
                        Text(T("Standaard")).tag("balanced")
                        Text(T("Fijn")).tag("full")
                    }.onChange(of:model.detail){model.persist()}
                    Text(T(detailHint)).font(.caption).foregroundStyle(.secondary)
                        .help(T("Alle niveaus kunnen straatnamen bevatten. Categorieën kies je hieronder apart. Gebouwen zijn alleen beschikbaar bij Fijn."))
                }
                Section(T("Land")) {
                    categoryToggles(InfoCategory.all.filter{!$0.water})
                }
                Section(T("Water")) {
                    categoryToggles(InfoCategory.all.filter(\.water))
                }
                Section(T("Kaartbron")) {
                    Toggle(T("Automatisch downloaden"),isOn:Binding(get:{model.sourceFile.isEmpty},set:{ value in
                        if value {model.sourceFile="";model.persist()} else {model.selectSource()}
                    }))
                    if model.sourceFile.isEmpty {
                        Picker(T("Bron"),selection:$model.sourceMode) {
                            Text(T("Lokaal regionaal extract")).tag("extract")
                            Text(T("Online per gebied")).tag("overpass")
                        }.onChange(of:model.sourceMode){model.persist()}
                        Text(T(model.sourceMode == "extract" ? "Eenmalig een passend regionaal bestand downloaden. Daarna lokaal hergebruiken voor andere gebieden en instellingen." : "Kaartdata per gebied ophalen via Overpass, met wachttijd bij drukte."))
                            .font(.caption).foregroundStyle(.secondary)
                        Toggle(T(model.sourceMode == "extract" ? "Extract bijwerken" : "Opnieuw downloaden"),isOn:$model.refresh).onChange(of:model.refresh){model.persist()}
                        Text(T("Uit: bewaarde brondata hergebruiken zonder nieuwe download.")).font(.caption).foregroundStyle(.secondary)
                    } else {
                        LabeledContent(T("Lokaal bestand"),value:URL(fileURLWithPath:model.sourceFile).lastPathComponent)
                        Button(T("Kies ander OSM-bestand…")){model.selectSource()}
                    }
                    Link(T("© OpenStreetMap contributors · ODbL"),destination:URL(string:"https://www.openstreetmap.org/copyright")!)
                        .font(.caption)
                }
            }.formStyle(.grouped).disabled(model.busy)
            Divider()
            VStack(alignment:.leading,spacing:Space.sm) {
                sizeSummary
                Divider()
                HStack {
                    Text(T("Vrij op GPS")).foregroundStyle(.secondary)
                    Spacer()
                    Text(model.deviceMaps.map{megabytes($0.free)} ?? T("—"))
                        .monospacedDigit()
                }.font(.caption)
                if model.pendingDeviceWrite != nil {
                    Text(T("Zet de GPS uit en weer aan voordat je de kaartgegevens ophaalt.")).font(.caption).foregroundStyle(.secondary)
                    Button(T("GPS is herstart: lees kaartgegevens"),systemImage:"arrow.clockwise"){model.readAfterDeviceRestart()}
                        .disabled(model.busy || model.port.isEmpty)
                }
                if let built=model.built {
                    Button(T("Voeg toe aan GPS…"),systemImage:"arrow.up.doc"){model.sendCandidate=built}
                        .frame(maxWidth:.infinity).disabled(model.busy)
                }
                Button {model.buildMap()} label: {
                    Label(T("Bouw kaart"),systemImage:"map.fill").fontWeight(.semibold).foregroundStyle(.primary)
                }
                    .buttonStyle(.bordered).frame(maxWidth:.infinity).disabled(!model.canBuild)
                    .keyboardShortcut("b",modifiers:[.command,.shift])
            }.padding(Space.lg)
        }
        .sheet(isPresented:$showCoordinates){CoordinateEditor(model:model)}
    }
    private func megabytes(_ bytes: Int) -> String {
        (Double(bytes)/1_000_000).formatted(.number.locale(L10n.locale).precision(.fractionLength(bytes<100_000 ? 3 : 2)))+" MB"
    }
    @ViewBuilder private var sizeSummary: some View {
        if let built=model.built {
            LabeledContent(T("Kaartgrootte")) {Text(T(megabytes(built.size))).fontWeight(.semibold).monospacedDigit()}
            ProgressView(value:min(Double(built.size),Double(model.cardCapacity)),total:Double(model.cardCapacity))
            Text(T("Exact gebouwd · \(megabytes(model.cardCapacity)) op de datakaart")).font(.caption).foregroundStyle(.secondary)
        } else if let estimate=model.sizeEstimate {
            LabeledContent(T("Geschatte grootte")) {Text(T("≈ "+megabytes(estimate.likely))).fontWeight(.semibold).monospacedDigit()}
            ProgressView(value:min(Double(estimate.likely),Double(model.cardCapacity)),total:Double(model.cardCapacity))
            Text(T("Indicatief: \(megabytes(estimate.lower))–\(megabytes(estimate.upper))"))
                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            Text(T(estimate.usesNearbyMap ? "Gebaseerd op een vergelijkbare kaart uit dit gebied." : "Op basis van oppervlak en kaartinhoud; datadichtheid kan sterk afwijken."))
                .font(.caption).foregroundStyle(.secondary)
            if estimate.upper>model.cardCapacity {
                Label(T("Kan groter worden dan de datakaart."),systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
            }
            Text(T("Datakaart: \(megabytes(model.cardCapacity)) · exact na bouwen")).font(.caption).foregroundStyle(.secondary)
        } else {
            LabeledContent(T("Geschatte grootte"),value:T("— MB"))
            Text(T("Selecteer een gebied en kaartinhoud voor een schatting.")).font(.caption).foregroundStyle(.secondary)
        }
    }
    private var detailHint: String {
        switch model.detail {
        case "overview": "Eenvoudige contouren, kleinste bestand."
        case "full": "Nauwkeurigste contouren, grootste bestand. Gebouwen optioneel."
        default: "Meer vormdetail, gemiddelde bestandsgrootte."
        }
    }
    private func categoryToggles(_ categories: [InfoCategory]) -> some View {
        ForEach(categories) { category in
            Toggle(isOn:Binding(get:{model.categories.contains(category.id)},set:{ value in
                if value {model.categories.insert(category.id)} else {model.categories.remove(category.id)}
                model.persist()
            })) {
                Label(T(category.title),systemImage:category.symbol)
            }.disabled(category.id == "buildings" && model.detail != "full")
        }
    }

}

struct OperationStatus: View {
    @Bindable var model: AppModel
    var body: some View {
        VStack(alignment:.leading,spacing:Space.sm) {
            if let error=model.error {
                HStack(alignment:.top,spacing:Space.sm) {
                    Image(systemName:"exclamationmark.triangle").foregroundStyle(.orange)
                    Text(T(error)).font(.callout).textSelection(.enabled).lineLimit(4)
                    Spacer(minLength:Space.sm)
                    Button(T("Sluiten"),systemImage:"xmark"){model.error=nil}.labelStyle(.iconOnly).buttonStyle(.plain).help(T("Sluit de foutmelding"))
                }
            }
            HStack(spacing:Space.md) {
                if model.busy || model.locations.isLocating { ProgressView().controlSize(.small) }
                VStack(alignment:.leading,spacing:2) {
                    if model.busy && model.action == "device-maps" {
                        Text(T("Kaartgegevens ophalen")).font(.caption.weight(.semibold))
                    }
                    Text(T(model.status)).lineLimit(2).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if model.busy && model.action == "build" {
                    Button(T("Stop")){model.process?.terminate()}.controlSize(.small)
                        .help(T("Stop de kaartbouw; bestaande kaartversies blijven bewaard"))
                }
                Button(T("Log…")){model.showingLog=true}.controlSize(.small).disabled(model.log.isEmpty)
            }
            if model.busy,let fraction=model.fraction { ProgressView(value:fraction) }
        }
        .padding(.horizontal,Space.lg).padding(.vertical,Space.sm)
        .background(.bar)
    }
}
