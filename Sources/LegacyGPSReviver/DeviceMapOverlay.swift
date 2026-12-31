// SPDX-License-Identifier: GPL-2.0-or-later
import AppKit
import MapKit
import SwiftUI
import LegacyGPSReviverKit

/// Rectangular TRE extents read from the GPS. These are not the original
/// selection polygon and do not claim that every point inside contains data.
nonisolated final class DeviceMapAreaOverlay: NSObject, MKOverlay {
    let mapID: String
    let mapName: String
    let boundingMapRect: MKMapRect
    let coordinate: CLLocationCoordinate2D

    init(mapID:String,mapName:String,west:Double,south:Double,east:Double,north:Double) {
        self.mapID=mapID;self.mapName=mapName
        let a=MKMapPoint(CLLocationCoordinate2D(latitude:north,longitude:west))
        let b=MKMapPoint(CLLocationCoordinate2D(latitude:south,longitude:east))
        boundingMapRect=MKMapRect(x:min(a.x,b.x),y:min(a.y,b.y),width:abs(b.x-a.x),height:abs(b.y-a.y))
        coordinate=MKMapPoint(x:boundingMapRect.midX,y:boundingMapRect.midY).coordinate
    }

    static func make(for maps:[DeviceMapEntry])->[DeviceMapAreaOverlay] {
        maps.flatMap { map -> [DeviceMapAreaOverlay] in
            guard let bounds=map.bounds,
                  LocationValidation.isCoordinate(latitude:bounds.south,longitude:bounds.west),
                  LocationValidation.isCoordinate(latitude:bounds.north,longitude:bounds.east),
                  bounds.south<bounds.north,bounds.west != bounds.east else{return []}
            let spans=bounds.west<bounds.east ? [(bounds.west,bounds.east)] : [(bounds.west,180.0),(-180.0,bounds.east)]
            return spans.compactMap { west,east in
                guard west<east else{return nil}
                return DeviceMapAreaOverlay(mapID:map.id,mapName:map.name,west:west,south:bounds.south,east:east,north:bounds.north)
            }
        }
    }
}

nonisolated final class DeviceMapAreaRenderer: MKOverlayRenderer {
    let dark:Bool
    init(overlay:any MKOverlay,dark:Bool=false) {self.dark=dark;super.init(overlay:overlay)}
    override func draw(_ mapRect:MKMapRect,zoomScale:MKZoomScale,in context:CGContext) {
        guard zoomScale>0 else{return}
        let rectangle=rect(for:overlay.boundingMapRect)
        context.saveGState();defer{context.restoreGState()}
        let outline=dark ? NSColor(srgbRed:1,green:0.62,blue:0.18,alpha:1) : NSColor(srgbRed:0.58,green:0.22,blue:0.02,alpha:1)
        context.setFillColor(outline.withAlphaComponent(dark ? 0.06 : 0.08).cgColor)
        context.fill(rectangle)
        context.setLineWidth(5/zoomScale)
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.85).cgColor)
        context.stroke(rectangle)
        context.setLineWidth(2.5/zoomScale)
        context.setLineDash(phase:0,lengths:[6/zoomScale,4/zoomScale])
        context.setStrokeColor(outline.cgColor)
        context.stroke(rectangle)
    }
}

/// One native map badge per device map. Its anchor comes from the live TRE
/// extent; names and storage sizes come from the same device inventory.
final class DeviceMapAnnotation: NSObject, MKAnnotation {
    let entry: DeviceMapEntry
    let coordinate: CLLocationCoordinate2D
    var title: String? {entry.name}
    init?(_ entry:DeviceMapEntry) {
        guard let bounds=entry.bounds,
              LocationValidation.isCoordinate(latitude:bounds.north,longitude:bounds.west) else{return nil}
        self.entry=entry
        coordinate=CLLocationCoordinate2D(latitude:bounds.north,longitude:bounds.west)
    }
}

/// Shared row used both by individual badges and the native cluster list.
private struct DeviceMapCardRow: View {
    let map:DeviceMapEntry
    let disabled:Bool
    let onFocus:()->Void
    let onRemove:()->Void
    var body: some View {
        HStack(spacing:6) {
            Button(action:onFocus) {
                HStack(spacing:6) {
                    Text(map.name).font(.caption2.weight(.medium)).lineLimit(1)
                        .truncationMode(.middle).frame(maxWidth:130,alignment:.leading)
                    Text(map.allocatedSize>0 ? Int64(map.allocatedSize).formatted(.byteCount(style:.file).locale(L10n.locale)) : T("Nog te bouwen"))
                        .font(.caption2).foregroundStyle(.secondary).monospacedDigit().fixedSize()
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(map.name)
            Button(role:.destructive,action:onRemove) {
                Image(systemName:"trash").font(.system(size:10)).frame(width:16,height:18).contentShape(Rectangle())
            }.buttonStyle(.borderless).controlSize(.mini).disabled(disabled || !map.removable)
                .help(T("Verwijder deze kaart van de GPS"))
                .accessibilityLabel(T("Verwijder kaart ‘\(map.name)’"))
        }.frame(minHeight:18)
    }
}

struct DeviceMapCard: View {
    let map:DeviceMapEntry
    let disabled:Bool
    let onFocus:()->Void
    let onRemove:()->Void
    var body: some View {
        DeviceMapCardRow(map:map,disabled:disabled,onFocus:onFocus,onRemove:onRemove)
            .padding(.horizontal,6).padding(.vertical,1).fixedSize()
            .background(.regularMaterial,in:RoundedRectangle(cornerRadius:8))
            .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(.primary.opacity(0.15)))
            .shadow(color:.black.opacity(0.12),radius:3,x:0,y:1)
    }
}

/// Clustering retains a real control row for every overlapping map. A bounded
/// scroll view keeps the badge usable even when many maps share one extent.
struct DeviceMapGroupCard: View {
    let maps:[DeviceMapEntry]
    let disabled:Bool
    let onFocus:(DeviceMapEntry)->Void
    let onRemove:(DeviceMapEntry)->Void
    var body: some View {
        VStack(alignment:.leading,spacing:4) {
            HStack {
                Text(T("Kaarten op GPS")).font(.caption.weight(.semibold))
                Spacer()
                Text(maps.count.formatted(.number.locale(L10n.locale)))
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Divider()
            ScrollView(.vertical) {
                VStack(spacing:3) {
                    ForEach(maps) { map in
                        DeviceMapCardRow(map:map,disabled:disabled,
                            onFocus:{onFocus(map)},onRemove:{onRemove(map)})
                            .padding(.vertical,1)
                        if map.id != maps.last?.id {Divider()}
                    }
                }.padding(.trailing,3)
            }.frame(height:CGFloat(min(3,maps.count))*26)
        }.padding(6).frame(width:220)
            .background(.regularMaterial,in:RoundedRectangle(cornerRadius:8))
            .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(.primary.opacity(0.15)))
            .shadow(color:.black.opacity(0.12),radius:3,x:0,y:1)
            .accessibilityElement(children:.contain)
    }
}
