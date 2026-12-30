// SPDX-License-Identifier: GPL-2.0-or-later
import SwiftUI
import LegacyGPSReviverKit

struct DeviceView: View {
    @Bindable var model: AppModel
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:32) {
                Label(T("Verbind je GPS"),systemImage:"cable.connector").font(.title)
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
                            if device.capacity>0 { LabeledContent(T("Datakaart"),value:Int64(device.capacity).formatted(.byteCount(style:.memory).locale(L10n.locale))) }
                            Label(T(device.message),systemImage:device.supported ? "checkmark.circle" : "info.circle")
                            if device.supported {
                                Button(T("Maak kaartbackup"),systemImage:"externaldrive.badge.plus"){model.backup()}
                                Text(T("Leest de volledige gebruikte kaartset. Bewaart geen firmware, basiskaart, routes of toestelinstellingen."))
                                    .font(.caption).foregroundStyle(.secondary)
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
