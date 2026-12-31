// SPDX-License-Identifier: GPL-2.0-or-later
import SwiftUI
import LegacyGPSReviverKit

struct MapSetPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration:Configuration) -> some View {
        configuration.label
            .foregroundStyle(enabled ? Color.white : Color.secondary)
            .padding(.horizontal,12).padding(.vertical,7)
            .background(enabled ? Color(red:0.08,green:0.32,blue:0.70).opacity(configuration.isPressed ? 0.8 : 1) : Color.secondary.opacity(0.12),in:RoundedRectangle(cornerRadius:8))
    }
}

struct MapSetPanel: View {
    @Bindable var model:AppModel
    @ViewState<Bool> private var hasScrollableMaps=false
    var body: some View {
        VStack(alignment:.leading,spacing:Space.sm) {
            HStack {
                Text(T("Kaartset")).font(.headline)
                Spacer()
                Button {model.focusMapSet()} label:{Image(systemName:"arrow.up.left.and.arrow.down.right")}.help(T("Toon hele kaartset"))
                Button {model.undoMapSetEdit()} label:{Image(systemName:"arrow.uturn.backward")}.disabled(!model.mapSetUndoAvailable).help(T("Maak ongedaan"))
                Button {model.redoMapSetEdit()} label:{Image(systemName:"arrow.uturn.forward")}.disabled(!model.mapSetRedoAvailable).help(T("Doe opnieuw"))
            }
            HStack {
                Button(T("Nieuwe kaart"),systemImage:"plus"){model.addMapSetRectangle()}
                Spacer()
                Button(T("Lees GPS"),systemImage:"cable.connector"){model.loadDeviceMapSet()}
            }
            ScrollView {
                VStack(spacing:Space.xs) {
                    ForEach(model.mapSet.entries,id:\.id) {entry in
                        HStack {
                            Button {model.selectMapSetEntry(entry.id)} label:{
                                VStack(alignment:.leading,spacing:2) {
                                    Text(entry.name).lineLimit(1)
                                    Text(T(model.mapSetEntryStatus(entry))).font(.caption).foregroundStyle(.secondary)
                                    if let size=model.mapSetEntrySize(entry) {Text(Int64(size).formatted(.byteCount(style:.file).locale(L10n.locale))).font(.caption).monospacedDigit()}
                                }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
                                    .padding(Space.sm).contentShape(Rectangle())
                            }.buttonStyle(.plain).disabled(entry.removed)
                            if entry.removed {
                                Button {model.restoreMapSetEntry(entry.id)} label:{Image(systemName:"arrow.uturn.backward")}.help(T("Zet terug"))
                            } else {
                                Button {model.removeMapSetEntry(entry.id)} label:{Image(systemName:"trash")}.help(T("Verwijder uit kaartset"))
                            }
                        }.padding(.trailing,Space.sm)
                            .background(model.selectedMapSetEntryID==entry.id ? Color.accentColor.opacity(0.15) : Color.clear,in:RoundedRectangle(cornerRadius:6))
                            .opacity(entry.removed ? 0.6 : 1)
                            .contentShape(Rectangle())
                            .onTapGesture {if !entry.removed {model.selectMapSetEntry(entry.id)}}
                    }
                }
            }.onScrollGeometryChange(for:Bool.self) {geometry in
                geometry.contentSize.height>geometry.containerSize.height+1
            } action:{_,overflows in hasScrollableMaps=overflows}
                .scrollIndicators(.visible)
                .scrollIndicatorsFlash(onAppear:true)
                .frame(maxHeight:.infinity)
            if hasScrollableMaps {
                Label(T("Scroll voor meer kaarten"),systemImage:"arrow.up.arrow.down")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if model.mapSet.entries.isEmpty {Text(T("Voeg een rechthoek toe of lees de kaarten uit je GPS.")).font(.caption).foregroundStyle(.secondary)}
            if model.mapSetDirty {Text(T("Wijzigingen zijn lokaal")).font(.caption).foregroundStyle(.secondary)}
            Button(T("Bewaar kaartset"),systemImage:"square.and.arrow.down"){model.saveMapSetDraft()}
        }.padding(Space.md).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .disabled(model.busy || model.mapSetPipelineActive)
    }
}

struct MapSetWriteConfirmation: View {
    @Bindable var model:AppModel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment:.leading,spacing:Space.xl) {
            Label(T("Kaartset naar GPS schrijven"),systemImage:"arrow.up.doc").font(.title2)
            Text(T("Deze kaartset vervangt de aanvullende kaarten op de GPS. Je wijzigingen worden nu pas naar het apparaat geschreven."))
            ScrollView {
                VStack(alignment:.leading,spacing:Space.sm) {
                    ForEach(model.mapSet.activeEntries){entry in Text(entry.name)}
                }.frame(maxWidth:.infinity,alignment:.leading)
            }.frame(maxHeight:140)
            if model.mapSet.activeEntries.isEmpty {Text(T("De kaartset is leeg. Alle detailkaarten worden verwijderd."))}
            if let size=model.mapSetTotalSize {LabeledContent(T("Totale grootte"),value:Int64(size).formatted(.byteCount(style:.file).locale(L10n.locale)))}
            Text(T("Laat de GPS aangesloten en aan tijdens de overdracht. Herstart hem daarna en lees de kaartgegevens uit.")).font(.callout).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(T("Annuleer"),role:.cancel){dismiss()}
                Button(T("Schrijf kaartset")){dismiss();model.writeMapSet()}.buttonStyle(MapSetPrimaryButtonStyle()).disabled(!model.mapSetCanWrite)
            }
        }.padding(32).frame(width:520)
    }
}
