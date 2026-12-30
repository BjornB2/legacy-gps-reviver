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
                                Button(T("Stuur naar GPS…")){model.sendCandidate=item}.disabled(!model.canTransfer || !item.complete)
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
                    Button(T("Stuur deze kaart naar GPS…"),systemImage:"arrow.up.doc"){model.sendCandidate=item}
                        .disabled(!model.canTransfer || !item.complete)
                    Button(T("GPS is herstart — controleer"),systemImage:"checkmark.shield"){model.verify(item)}
                        .disabled(!model.canTransfer || !item.complete)
                    if model.device == nil {
                        Button(T("Verbind een GPS")){model.page = .device}
                    }
                    Text(T("Verzenden vervangt de volledige aanvullende kaartset. Alleen een geslaagde terugleescontrole krijgt de status Geverifieerd."))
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
