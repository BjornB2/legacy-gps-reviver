// SPDX-License-Identifier: GPL-2.0-or-later
import AppKit
import SwiftUI
import LegacyGPSReviverKit

struct HistoryView: View {
    @Bindable var model: AppModel
    var body: some View {
        Group {
            if model.history.isEmpty {
                ContentUnavailableView {
                    Label(T("Je kaarten blijven bewaard"),systemImage:"clock.arrow.circlepath")
                } description: {
                    Text(T("Elke gebouwde kaart en GPS-backup krijgt een eigen versie. Bewaar een kaart om later dezelfde inhoud terug te zetten."))
                } actions: {
                    Button(T("Maak een kaart")){model.page = .compose}
                    Button(T("Importeer IMG…")){model.importImage()}
                }
            } else {
                List(selection:$model.selectedID) {
                    ForEach(model.history) { item in
                        HStack(spacing:Space.md) {
                            Image(systemName:item.config?.profile == "water" ? "water.waves" : item.origin == "device_backup" ? "externaldrive" : "map")
                                .font(.title2).foregroundStyle(.secondary).frame(width:32)
                            VStack(alignment:.leading,spacing:Space.xs) {
                                Text(item.name).font(.headline).lineLimit(1).help(item.name)
                                Text(T(item.stateTitle)).font(.caption).foregroundStyle(.secondary)
                                Text(T(formattedDate(item.created))).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(Int64(item.size).formatted(.byteCount(style:.file).locale(L10n.locale)))
                                .monospacedDigit().foregroundStyle(.secondary)
                        }.padding(.vertical,Space.sm).tag(item.id)
                            .contextMenu {
                                Button(T(item.origin == "device_backup" ? "Zet backup terug…" : "Voeg toe aan GPS…")){model.sendCandidate=item}.disabled(model.busy || !item.complete || (item.origin == "device_backup" && !model.canTransfer))
                                if item.config != nil { Button(T("Gebruik instellingen")){model.use(item)} }
                                Button(T("Toon in Finder")){NSWorkspace.shared.selectFile(nil,inFileViewerRootedAtPath:item.path)}
                            }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItemGroup {
                Menu {
                    Button(T("Importeer IMG-bestand…")){model.importImage()}
                    Button(T("Importeer backupmap…")){model.importBackup()}
                } label: {Label(T("Importeer kaart"),systemImage:"square.and.arrow.down")}
                    .disabled(model.busy).help(T("Bewaar een bestaand kaartbestand of volledige backup"))
                Button(T("Ververs geschiedenis"),systemImage:"arrow.clockwise"){Task{await model.run("list")}}
                    .disabled(model.busy).help(T("Lees de lokaal bewaarde kaartversies opnieuw"))
            }
        }
    }
}

struct HistoryInspector: View {
    @Bindable var model: AppModel
    var body: some View {
        if let item=model.current {
            Form {
                Section(T("Kaartversie")) {
                    Text(item.name).font(.headline).textSelection(.enabled)
                    LabeledContent(T("Status"),value:T(item.stateTitle))
                    LabeledContent(T("Grootte"),value:Int64(item.size).formatted(.byteCount(style:.file).locale(L10n.locale)))
                    LabeledContent(T("Bewaard"),value:T(formattedDate(item.created)))
                    LabeledContent(T("Herkomst"),value:T(item.origin == "device_backup" ? "Uit GPS gelezen" : "Lokaal kaartbestand"))
                    if let area=item.areaKm2 { LabeledContent(T("Gebied"),value:T(area.formatted(.number.locale(L10n.locale).precision(.fractionLength(1)))+" km²")) }
                }
                if let config=item.config {
                    Section(T("Bouwinstellingen")) {
                        LabeledContent(T("Vorm"),value:T(SelectionShape(rawValue:config.shape)?.title ?? config.shape))
                        LabeledContent(T("Categorieën"),value:T("\(config.categories.count)"))
                        Button(T("Gebruik deze instellingen")){model.use(item)}
                    }
                }
                Section(T("Overdracht")) {
                    if item.state == "written_restart_required" || item.state == "finish_unconfirmed" || item.state == "writing" {
                        Label(T("Zet de GPS uit en weer aan voordat je controleert."),systemImage:"restart")
                            .font(.callout)
                    }
                    Button(T(item.origin == "device_backup" ? "Zet backup terug…" : "Voeg toe aan GPS…"),systemImage:"arrow.up.doc"){model.sendCandidate=item}
                        .disabled(model.busy || !item.complete || (item.origin == "device_backup" && !model.canTransfer))
                    Button(T("GPS is herstart — controleer"),systemImage:"checkmark.shield"){model.verify(item)}
                        .disabled(!model.canTransfer || !item.complete)
                    if model.device == nil {
                        Button(T("Verbind een GPS")){model.page = .device}
                    }
                    Text(T(item.origin == "device_backup" ? "Verzenden vervangt de volledige aanvullende kaartset. Alleen een geslaagde terugleescontrole krijgt de status Geverifieerd." : "Toevoegen bewaart de bestaande kaarten op de GPS. Alleen een geslaagde terugleescontrole krijgt de status Geverifieerd."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    Button(T("Toon bestanden in Finder"),systemImage:"folder"){NSWorkspace.shared.selectFile(nil,inFileViewerRootedAtPath:item.path)}
                }
            }.formStyle(.grouped)
        } else {
            ContentUnavailableView(T("Selecteer een kaart"),systemImage:"map",description:Text(T("Bekijk de instellingen en zet een eerdere versie terug.")))
        }
    }
}

struct TransferConfirmation: View {
    @Bindable var model:AppModel
    let item:HistoryItem
    var body: some View {
        if item.origin == "device_backup" {RestoreConfirmation(model:model,item:item)}
        else {AddMapConfirmation(model:model,item:item)}
    }
}

struct AddMapConfirmation: View {
    @Bindable var model:AppModel
    let item:HistoryItem
    @Environment(\.dismiss) private var dismiss
    @ViewState private var mapName:String
    @ViewState private var active=true
    init(model:AppModel,item:HistoryItem) {
        self.model=model;self.item=item;_mapName=ViewState(initialValue:item.name)
    }
    private var validName:Bool {DeviceMapName.isValid(mapName)}
    private var prepared:MapAdditionPreview? {
        guard let value=model.preparedMapAddition,value.incomingID==item.id,
              value.name==DeviceMapName.normalized(mapName) else{return nil}
        return value
    }
    var body: some View {
        VStack(alignment:.leading,spacing:Space.xl) {
            Label(T("Kaart toevoegen aan GPS"),systemImage:"plus.rectangle.on.rectangle").font(.title2)
            TextField(T("Kaartnaam op GPS"),text:$mapName).textFieldStyle(.roundedBorder)
                .onChange(of:mapName){model.preparedMapAddition=nil;model.error=nil}
            if !mapName.isEmpty && !validName {
                Text(T("Kies een naam van maximaal 50 tekens die de GPS kan weergeven."))
                    .font(.caption).foregroundStyle(.orange)
            }
            Text(T("De kaarten die al op de GPS staan blijven behouden. De huidige kaartset wordt eerst lokaal bewaard."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Grid(alignment:.leading,horizontalSpacing:Space.xl,verticalSpacing:Space.sm) {
                GridRow {Text(T("Nieuwe kaart")).foregroundStyle(.secondary);Text(bytes(item.size)).monospacedDigit()}
                GridRow {Text(T("Nu vrij op GPS")).foregroundStyle(.secondary);Text(model.deviceMaps.map{bytes($0.free)} ?? "—").monospacedDigit()}
                GridRow {Text(T("Kaartset na toevoegen")).foregroundStyle(.secondary);Text(prepared.map{bytes($0.totalSize)} ?? "—").monospacedDigit()}
                GridRow {Text(T("Vrij na toevoegen")).foregroundStyle(.secondary);Text(prepared.map{bytes($0.free)} ?? "—").monospacedDigit()}
            }
            VStack(alignment:.leading,spacing:Space.sm) {
            if model.busy {
                HStack(spacing:Space.sm) {
                    ProgressView().controlSize(.small)
                    Text(T(model.status)).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                }
            }
            if let error=model.error {
                Label(T(error),systemImage:"exclamationmark.triangle").font(.callout).foregroundStyle(.orange).lineLimit(4)
            } else if let prepared,!prepared.fits {
                Label(T("De kaartset past niet op de datakaart."),systemImage:"exclamationmark.triangle").foregroundStyle(.orange)
            }
            }.frame(height:72,alignment:.topLeading)
            Spacer(minLength:0)
            Text(T("Na toevoegen herstart je de GPS en controleer je de kaartset."))
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                if model.error != nil {
                    Button(T("Controleer kaartset")){Task{await model.prepareMapAddition(item,name:mapName)}}
                        .disabled(model.busy || !validName)
                }
                Spacer()
                Button(T("Annuleer"),role:.cancel){dismiss()}.keyboardShortcut(.cancelAction)
                Button(T("Voeg kaart toe")) {model.addMap(item,name:mapName);dismiss()}
                    .buttonStyle(.borderedProminent)
                    .disabled(model.busy || !validName || prepared?.fits != true || !model.canTransfer)
            }
        }.padding(32).frame(width:580,height:460,alignment:.topLeading)
        .task(id:mapName) {
            guard validName else{return}
            try? await Task.sleep(for:.milliseconds(700))
            guard !Task.isCancelled else{return}
            while model.busy {
                try? await Task.sleep(for:.milliseconds(150))
                guard !Task.isCancelled else{return}
            }
            guard active,!Task.isCancelled else{return}
            let requestedName=mapName
            // Keep an active serial read independent of the debounce task.
            // A newer name waits for this read, then prepares the latest name.
            Task {if active {await model.prepareMapAddition(item,name:requestedName)}}
        }
        .onDisappear {
            active=false
            if ["probe","device-maps","prepare-add-map"].contains(model.action) {model.process?.terminate()}
            model.preparedMapAddition=nil
        }
    }
    private func bytes(_ value:Int)->String {Int64(value).formatted(.byteCount(style:.file).locale(L10n.locale))}
}

struct RestoreConfirmation: View {
    @Bindable var model: AppModel
    let item: HistoryItem
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment:.leading,spacing:Space.xxl) {
            Label(T("Kaart naar GPS sturen"),systemImage:"arrow.up.doc").font(.title2)
            Text(T("‘\(item.name)’ vervangt de huidige aanvullende kaartset op \(model.device?.name ?? "de GPS")."))
                .fixedSize(horizontal:false,vertical:true)
            Grid(alignment:.leading,horizontalSpacing:Space.xl,verticalSpacing:Space.sm) {
                GridRow{Text(T("Kaartbestand")).foregroundStyle(.secondary);Text(Int64(item.size).formatted(.byteCount(style:.file).locale(L10n.locale)))}
                GridRow{Text(T("Verbinding")).foregroundStyle(.secondary);Text(T("\(model.baud) baud"))}
            }
            Text(T("Bewaar de huidige kaart eerst via ‘Maak kaartbackup’ als je daarvan nog geen lokale versie hebt. Na verzenden herstart je de GPS en controleer je de kaart."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack {
                Button(T("Maak eerst backup")){dismiss();model.backup()}.disabled(!model.canTransfer)
                Spacer()
                Button(T("Annuleer"),role:.cancel){dismiss()}.keyboardShortcut(.cancelAction)
                Button {dismiss();model.restore(item)} label: {
                    Text(T("Vervang kaartset")).fontWeight(.semibold).foregroundStyle(.primary)
                }.buttonStyle(.bordered).disabled(!model.canTransfer || !item.complete)
            }
        }.padding(32).frame(width:560)
    }
}

func formattedDate(_ text: String) -> String {
    let formatter=ISO8601DateFormatter();formatter.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
    let date=formatter.date(from:text) ?? ISO8601DateFormatter().date(from:text)
    return date?.formatted(Date.FormatStyle(date:.abbreviated,time:.shortened).locale(L10n.locale)) ?? text
}
