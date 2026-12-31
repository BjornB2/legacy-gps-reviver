// SPDX-License-Identifier: GPL-2.0-or-later
import SwiftUI
import LegacyGPSReviverKit

struct DeviceView: View {
    @Bindable var model: AppModel
    @ViewState private var selectedMaps:Set<String>=[]
    @ViewState private var confirmRemoval=false
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:32) {
                Label(T(model.device == nil ? "Verbind je GPS" : "GPS-apparaat"),systemImage:"cable.connector").font(.title)
                Text(T("Sluit de seriële kabel aan en zet de interface van de GPS op GARMIN."))
                    .foregroundStyle(.secondary)
                Form {
                    Section(T("Seriële verbinding")) {
                        Picker(T("Poort"),selection:$model.port) {
                            if model.ports.isEmpty { Text(T("Geen seriële poort gevonden")).tag("") }
                            ForEach(model.ports,id:\.self){Text(T($0)).tag($0)}
                        }
                        HStack {
                            Button(T("Zoek poorten"),systemImage:"arrow.clockwise"){Task{await model.run("ports")}}
                            Spacer()
                            Button {model.probe()} label: {
                                Label(T("Lees apparaatinfo"),systemImage:"cable.connector").fontWeight(.semibold).foregroundStyle(.primary)
                            }.buttonStyle(.bordered).disabled(model.port.isEmpty)
                        }
                    }
                    if let device=model.device {
                        Section(T("Herkend apparaat")) {
                            LabeledContent(T("Model"),value:T(device.name))
                            LabeledContent(T("Product-ID"),value:T("\(device.productID)"))
                            if device.capacity>0 { LabeledContent(T("Datakaart"),value:Int64(device.capacity).formatted(.byteCount(style:.file).locale(L10n.locale))) }
                            Label(T(device.message),systemImage:device.supported ? "checkmark.circle" : "info.circle")
                            if device.supported {
                                Button(T("Maak kaartbackup"),systemImage:"externaldrive.badge.plus"){model.backup()}
                                Text(T("Leest de volledige gebruikte kaartset. Bewaart geen firmware, basiskaart, routes of toestelinstellingen."))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if let pending=model.pendingDeviceWrite {
                        Section(T("Herstart en controleer")) {
                            Label(T("De aangepaste kaartset is geschreven. Zet de GPS uit en weer aan met de kabel aangesloten."),systemImage:"restart")
                            Button(T("GPS is herstart — controleer"),systemImage:"checkmark.shield"){model.verifyDeviceWrite()}
                                .disabled(model.port.isEmpty)
                            Text(pending.name).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if model.device?.supported == true {
                        Section(T("Kaarten op GPS")) {
                            HStack {
                                Text(T("Datakaart"))
                                Spacer()
                                Button(T("Ververs kaarten"),systemImage:"arrow.clockwise"){Task{await model.refreshDeviceMaps()}}
                            }
                            if let inventory=model.deviceMaps {
                                ProgressView(value:inventory.usedFraction)
                                    .accessibilityLabel(T("Gebruikte kaartruimte"))
                                LabeledContent(T("Gebruikt"),value:bytes(inventory.used))
                                LabeledContent(T("Vrij"),value:bytes(inventory.free))
                                LabeledContent(T("Capaciteit"),value:bytes(inventory.capacity))
                                if inventory.maps.isEmpty {
                                    Text(T("Geen detailkaarten op de datakaart.")).foregroundStyle(.secondary)
                                } else {
                                    HStack {
                                        Button(T("Selecteer alles")){selectedMaps=Set(inventory.maps.filter(\.removable).map(\.id))}
                                        Button(T("Deselecteer alles")){selectedMaps=[]}.disabled(selectedMaps.isEmpty)
                                        Spacer()
                                        Button(T("Verwijder selectie"),systemImage:"trash",role:.destructive){confirmRemoval=true}
                                            .disabled(selectedMaps.isEmpty)
                                    }
                                    ForEach(inventory.maps) { map in
                                        HStack(spacing:Space.md) {
                                            Toggle(isOn:Binding(get:{selectedMaps.contains(map.id)},set:{if $0 {selectedMaps.insert(map.id)} else {selectedMaps.remove(map.id)}})) {
                                                Text(map.name)
                                            }.toggleStyle(.checkbox).labelsHidden().disabled(!map.removable)
                                            Image(systemName:"map").foregroundStyle(.secondary)
                                            VStack(alignment:.leading,spacing:Space.xs) {
                                                Text(map.name).fontWeight(.medium).textSelection(.enabled)
                                                Text(T("\(bytes(map.allocatedSize)) op de datakaart")).font(.caption).foregroundStyle(.secondary)
                                            }
                                            Spacer(minLength:Space.sm)
                                            if map.bounds != nil {
                                                Button {model.showDeviceMap(map)} label:{Image(systemName:"map")}
                                                    .buttonStyle(.borderless).help(T("Toon op kaart"))
                                                    .accessibilityLabel(T("Toon kaart ‘\(map.name)’"))
                                            }
                                            Button(role:.destructive){model.removeCandidate=map} label:{Image(systemName:"trash")}
                                                .buttonStyle(.borderless)
                                                .help(T(map.removable ? "Verwijder deze kaart van de GPS" : "Deze kaart kan niet afzonderlijk worden verwijderd."))
                                                .accessibilityLabel(T("Verwijder kaart ‘\(map.name)’"))
                                                .disabled(!map.removable)
                                        }.padding(.vertical,Space.xs)
                                    }
                                }
                                if inventory.sharedBytes>0 {
                                    Text(T("\(bytes(inventory.sharedBytes)) voor kaartindex en gedeelde gegevens.")).font(.caption).foregroundStyle(.secondary)
                                }
                                if let readAt=model.deviceMapsReadAt {
                                    Text(T("Uit GPS gelezen om \(readAt.formatted(Date.FormatStyle(date:.omitted,time:.standard).locale(L10n.locale)))"))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            } else {
                                Text(T(model.action == "device-maps" ? "Kaartlijst ophalen…" : "Lees de kaarten uit de GPS om gebruikte en vrije ruimte te zien."))
                                    .font(.callout).foregroundStyle(.secondary)
                            }
                        }
                    }
                }.formStyle(.grouped).disabled(model.busy)
                VStack(alignment:.leading,spacing:Space.sm) {
                    Text(T("Geteste ondersteuning")).font(.headline)
                    Text(T("Garmin eMap · firmware 2.90 · seriële kaartoverdracht, backup en herstel"))
                    Text(T("Andere seriële modellen kunnen worden herkend. Kaartschrijven blijft geblokkeerd totdat er een getest apparaatprofiel is."))
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength:0)
            }.padding(32).frame(maxWidth:680,alignment:.leading).frame(maxWidth:.infinity)
        }
        .onChange(of:model.deviceMaps?.indexHash){selectedMaps=[]}
        .sheet(isPresented:$confirmRemoval) {
            DeviceMapRemovalConfirmation(model:model,maps:(model.deviceMaps?.maps ?? []).filter{selectedMaps.contains($0.id)})
        }
    }
    private func bytes(_ value:Int)->String {Int64(value).formatted(.byteCount(style:.file).locale(L10n.locale))}
}

struct DeviceMapRemovalConfirmation: View {
    @Bindable var model: AppModel
    let maps:[DeviceMapEntry]
    init(model:AppModel,map:DeviceMapEntry) {self.model=model;self.maps=[map]}
    init(model:AppModel,maps:[DeviceMapEntry]) {self.model=model;self.maps=maps}
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment:.leading,spacing:Space.xl) {
            Label(T(maps.count==1 ? "Kaart van GPS verwijderen" : "Kaarten van GPS verwijderen"),systemImage:"trash").font(.title2)
            ScrollView {
                VStack(alignment:.leading,spacing:Space.sm) {
                    ForEach(maps){map in Text(T("‘\(map.name)’ wordt van de GPS verwijderd."))}
                }.frame(maxWidth:.infinity,alignment:.leading)
            }.frame(maxHeight:140)

            Text(T("De huidige kaartset wordt eerst lokaal bewaard. Daarna schrijft de app de overgebleven kaarten opnieuw naar de GPS."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Text(T("Laat de GPS aangesloten en aan tijdens de overdracht. Herstart hem daarna en controleer de kaartset."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack {
                Spacer()
                Button(T("Annuleer"),role:.cancel){dismiss()}.keyboardShortcut(.cancelAction)
                Button(T(maps.count==1 ? "Verwijder kaart" : "Verwijder geselecteerde kaarten"),role:.destructive){dismiss();model.removeMaps(maps)}
                    .disabled(!model.canTransfer || maps.isEmpty || !maps.allSatisfy(\.removable))
            }
        }.padding(32).frame(width:520)
    }
}

struct DeviceHelp: View {
    var body: some View {
        Form {
            Section(T("Voor je begint")) {
                Label(T("GPS aan en op GARMIN-interface"),systemImage:"power")
                Label(T("USB-serieeladapter aangesloten"),systemImage:"cable.connector")
                Label(T("Geen andere app op dezelfde poort"),systemImage:"app.connected.to.app.below.fill")
            }
            Section(T("Na verzenden")) {
                Text(T("Herstart de GPS met de kabel aangesloten. Selecteer de kaart in de geschiedenis en kies ‘GPS is herstart — controleer’."))
            }
        }.formStyle(.grouped)
    }
}

struct LogView: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment:.leading,spacing:Space.lg) {
            Text(T("Bewerkingslog")).font(.title2)
            ScrollView { Text(model.log.map(T).joined(separator:"\n")).font(.system(.caption,design:.monospaced))
                .textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) }
            HStack { Spacer();Button(T("Sluit")){dismiss()}.keyboardShortcut(.cancelAction) }
        }.padding(Space.xxl).frame(width:720,height:460)
    }
}
