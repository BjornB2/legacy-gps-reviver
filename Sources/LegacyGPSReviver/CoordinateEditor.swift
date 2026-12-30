// SPDX-License-Identifier: GPL-2.0-or-later
import SwiftUI
import LegacyGPSReviverKit

struct CoordinateEditor: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ViewState<String> private var text=""
    @ViewState<String?> private var message = nil
    @ViewState<Double> private var radius=1000.0
    var body: some View {
        VStack(alignment:.leading,spacing:Space.lg) {
            Text(T("Gebied met coördinaten")).font(.title2)
            Text(T(instructions)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            TextEditor(text:$text).font(.system(.body,design:.monospaced))
                .frame(height:180).border(.separator).accessibilityLabel(T("Coördinaten, breedtegraad komma lengtegraad"))
            if model.selection.shape == .circle {
                TextField(T("Straal in meters"),value:$radius,format:.number)
            }
            if let message { Label(T(message),systemImage:"exclamationmark.triangle").foregroundStyle(.orange) }
            HStack {
                Spacer();Button(T("Annuleer"),role:.cancel){dismiss()}.keyboardShortcut(.cancelAction)
                Button {apply()} label: {Text(T("Gebruik gebied")).fontWeight(.semibold).foregroundStyle(.primary)}
                    .buttonStyle(.bordered)
            }
        }.padding(Space.xxl).frame(width:520)
        .onAppear {
            let points=model.selection.shape == .circle ? model.selection.center.map{[$0]} ?? [] : model.selection.vertices
            text=points.map{String(format:"%.6f, %.6f",$0.latitude,$0.longitude)}.joined(separator:"\n")
            radius=model.selection.radius>0 ? model.selection.radius : 1000
        }
    }
    private var instructions: String {
        let prefix="Eén punt per regel: breedtegraad, lengtegraad. Gebruik punten als decimaalteken. "
        switch model.selection.shape {
        case .rectangle: return prefix+"Voer twee tegenoverliggende hoeken in."
        case .circle: return prefix+"Voer één middelpunt in en kies de straal."
        case .polygon: return prefix+"Voer minimaal drie hoekpunten in. De sluitlijn wordt automatisch toegevoegd."
        }
    }
    private func apply() {
        var points: [GeoPoint]=[]
        for line in text.split(separator:"\n") {
            let fields=line.split(separator:",").map{String($0).trimmingCharacters(in:.whitespaces)}
            guard fields.count==2,let lat=Double(fields[0]),let lon=Double(fields[1]),
                  lat.isFinite,lon.isFinite,abs(lat)<89,abs(lon)<=180 else {
                message="Controleer de coördinaten. Voorbeeld: 52.350000, 13.420000";return
            }
            points.append(GeoPoint(lon,lat))
        }
        var selection=AreaSelection();selection.shape=model.selection.shape
        switch selection.shape {
        case .rectangle:
            guard points.count==2 || points.count==4 else {message="Voer twee tegenoverliggende hoeken in.";return}
            selection.draw(from:points[0],to:points[points.count==4 ? 2 : 1])
        case .circle:
            guard points.count==1,radius.isFinite,radius>0,radius<1_000_000 else {message="Voer één middelpunt en een geldige straal in.";return}
            selection.center=points[0];selection.radius=radius;selection.closed=true
        case .polygon:
            guard points.count>=3 else {message="Voer minimaal drie hoekpunten in.";return}
            selection.vertices=points;selection.closed=true
        }
        guard selection.isReady else {message="Dit gebied heeft geen oppervlakte.";return}
        model.updateSelection(selection);model.drawing=false;model.focusSelection();dismiss()
    }
}
