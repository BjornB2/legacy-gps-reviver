// SPDX-License-Identifier: GPL-2.0-or-later
import AppKit
import MapKit
import SwiftUI
import LegacyGPSReviverKit

extension GeoPoint {
    var coordinate: CLLocationCoordinate2D { .init(latitude:latitude,longitude:longitude) }
    init(_ coordinate: CLLocationCoordinate2D) { self.init(coordinate.longitude,coordinate.latitude) }
}

struct SelectionMap: NSViewRepresentable {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> DrawingMapView {
        let map=DrawingMapView()
        map.delegate=context.coordinator
        map.addSubview(map.areaOverlay)
        map.showsCompass=true;map.showsScale=true;map.showsZoomControls=true
        map.pointOfInterestFilter = .excludingAll
        map.mapType = .standard
        // A manual pin is used after a click; automatic user tracking could
        // otherwise start location services before the person requests it.
        map.showsUserLocation=false
        map.setRegion(MKCoordinateRegion(center:.init(latitude:30,longitude:0),
                                        latitudinalMeters:12_000_000,longitudinalMeters:16_000_000),animated:false)
        map.setAccessibilityLabel(T("Wereldkaart met selectiegereedschap"))
        map.setAccessibilityHelp(T("Gebruik de coördinateneditor in de inspector om een gebied met het toetsenbord in te voeren."))
        return map
    }
    func updateNSView(_ map: DrawingMapView, context: Context) {
        map.editingEnabled = !model.busy
        map.isDrawing=model.drawing && !model.busy
        map.value=model.selection
        map.onSelection={ model.updateSelection($0) }
        map.onFinish={ model.drawing=false }
        if context.coordinator.location != model.ownLocation || context.coordinator.locationTitle != model.ownLocationTitle {
            if let previous=context.coordinator.locationAnnotation {map.removeAnnotation(previous)}
            context.coordinator.location=model.ownLocation
            context.coordinator.locationTitle=model.ownLocationTitle
            if let point=model.ownLocation {
                let pin=MKPointAnnotation();pin.coordinate=point.coordinate;pin.title=T(model.ownLocationTitle)
                context.coordinator.locationAnnotation=pin;map.addAnnotation(pin)
            } else {context.coordinator.locationAnnotation=nil}
        }
        let visiblePreviewID=model.visiblePreview == nil ? nil : model.previewID
        let previewChanged=context.coordinator.previewID != visiblePreviewID
        if previewChanged {
            if let previous=context.coordinator.previewOverlay {map.removeOverlay(previous)}
            context.coordinator.previewID=visiblePreviewID
            context.coordinator.previewOverlay=nil
            if let preview=model.visiblePreview {
                let overlay=MapPreviewOverlay(preview)
                context.coordinator.previewOverlay=overlay;map.addOverlay(overlay,level:.aboveLabels)
            }
        }
        context.coordinator.onRemoveDeviceMap={map in model.removeCandidate=map}
        context.coordinator.onFocusDeviceMap={map in model.showDeviceMap(map)}
        let loadedMaps=model.showDeviceMaps ? (model.deviceMaps?.maps ?? []) : []
        let appearanceChanged=context.coordinator.deviceDark != (colorScheme == .dark)
        context.coordinator.deviceDark=colorScheme == .dark
        let deviceStateChanged=context.coordinator.deviceMaps != loadedMaps || context.coordinator.deviceBusy != model.busy
        context.coordinator.deviceBusy=model.busy
        if deviceStateChanged || previewChanged || appearanceChanged {
            map.removeOverlays(context.coordinator.deviceOverlays)
            context.coordinator.deviceMaps=loadedMaps
            context.coordinator.deviceOverlays=DeviceMapAreaOverlay.make(for:loadedMaps)
            map.addOverlays(context.coordinator.deviceOverlays,level:.aboveLabels)
        }
        if deviceStateChanged {
            map.removeAnnotations(context.coordinator.deviceAnnotations)
            context.coordinator.deviceAnnotations=loadedMaps.compactMap(DeviceMapAnnotation.init)
            map.addAnnotations(context.coordinator.deviceAnnotations)
        }
        if context.coordinator.selection != model.selection {
            context.coordinator.selection=model.selection
            map.areaOverlay.needsDisplay=true
        }
        if context.coordinator.targetID != model.mapTargetID {
            context.coordinator.targetID=model.mapTargetID
            if let region=model.mapTarget { map.setRegion(region,animated:!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) }
        }
    }
    final class Coordinator: NSObject, MKMapViewDelegate {
        var deviceMaps: [DeviceMapEntry] = []
        var deviceAnnotations: [DeviceMapAnnotation] = []
        var deviceBusy=false
        var deviceDark=false
        var onRemoveDeviceMap: ((DeviceMapEntry)->Void)?
        var onFocusDeviceMap: ((DeviceMapEntry)->Void)?
        var deviceOverlays: [DeviceMapAreaOverlay] = []
        var previewID: String? = nil
        var previewOverlay: MapPreviewOverlay? = nil
        func mapView(_ mapView: MKMapView,rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
            if overlay is DeviceMapAreaOverlay {return DeviceMapAreaRenderer(overlay:overlay,dark:deviceDark)}
            return MapPreviewRenderer(overlay:overlay)
        }
        var selection: AreaSelection? = nil
        var targetID: UUID? = nil
        var location: GeoPoint? = nil
        var locationTitle=""
        var locationAnnotation: MKPointAnnotation? = nil
        func mapView(_ mapView: MKMapView,viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
            if let cluster=annotation as? MKClusterAnnotation {
                let entries:[DeviceMapEntry]=cluster.memberAnnotations.compactMap {($0 as? DeviceMapAnnotation)?.entry}
                guard !entries.isEmpty else{return nil}
                var unique:[String:DeviceMapEntry]=[:]
                for entry in entries {unique[entry.id]=entry}
                let maps:[DeviceMapEntry]=unique.values.sorted { left,right in
                    if left.name==right.name {return left.id<right.id}
                    return left.name.localizedStandardCompare(right.name) == .orderedAscending
                }
                let card=DeviceMapGroupCard(maps:maps,disabled:deviceBusy,
                    onFocus:{[weak self] in self?.onFocusDeviceMap?($0)},
                    onRemove:{[weak self] in self?.onRemoveDeviceMap?($0)})
                let host=NSHostingView(rootView:card)
                let size=host.fittingSize
                host.frame=NSRect(origin:.zero,size:size)
                let view=MKAnnotationView(annotation:annotation,reuseIdentifier:nil)
                view.frame=NSRect(origin:.zero,size:size);view.addSubview(host)
                view.centerOffset=NSPoint(x:size.width/2+4,y:size.height/2+4)
                view.canShowCallout=false;view.displayPriority = .required
                view.collisionMode = .rectangle
                view.setAccessibilityLabel(T("Kaarten op GPS"))
                return view
            }
            if let device=annotation as? DeviceMapAnnotation {
                let card=DeviceMapCard(map:device.entry,disabled:deviceBusy,
                    onFocus:{[weak self] in self?.onFocusDeviceMap?(device.entry)},
                    onRemove:{[weak self] in self?.onRemoveDeviceMap?(device.entry)})
                let host=NSHostingView(rootView:card)
                let size=host.fittingSize
                host.frame=NSRect(origin:.zero,size:size)
                let view=MKAnnotationView(annotation:annotation,reuseIdentifier:nil)
                view.frame=NSRect(origin:.zero,size:size);view.addSubview(host)
                view.centerOffset=NSPoint(x:size.width/2+4,y:size.height/2+4)
                view.canShowCallout=false;view.displayPriority = .defaultHigh
                view.clusteringIdentifier="device-maps"
                view.collisionMode = .rectangle
                view.setAccessibilityLabel(device.entry.name)
                return view
            }
            let pin=MKMarkerAnnotationView(annotation:annotation,reuseIdentifier:nil)
            pin.markerTintColor = .systemBlue;pin.glyphImage=NSImage(systemSymbolName:"location.fill",accessibilityDescription:T("Locatie"))
            pin.canShowCallout=true;return pin
        }
        func mapView(_ mapView: MKMapView,didSelect view: MKAnnotationView) {
            guard let annotation=view.annotation,!(annotation is DeviceMapAnnotation),!(annotation is MKClusterAnnotation) else{return}
            mapView.setCenter(annotation.coordinate,animated:!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        }
        func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
            if let map=mapView as? DrawingMapView {
                map.areaOverlay.needsDisplay=true
                map.window?.invalidateCursorRects(for:map.areaOverlay)
            }
        }
    }
}

final class DrawingMapView: MKMapView {
    var isDrawing=false {
        didSet {
            areaOverlay.needsDisplay=true
            updateNavigation()
        }
    }
    var editingEnabled=true {didSet {areaOverlay.needsDisplay=true;areaOverlay.window?.invalidateCursorRects(for:areaOverlay)}}
    private var dragHandle: SelectionHandle?
    private var dragOriginal: AreaSelection?
    private var dragOrigin: GeoPoint?
    fileprivate var resolvingNativeHitTest=false
    var isEditing: Bool {dragHandle != nil}
    private func updateNavigation() {
        let active=isDrawing || isEditing
        isScrollEnabled = !active;isRotateEnabled = !active;isPitchEnabled = !active
    }
    var value=AreaSelection() {didSet {areaOverlay.needsDisplay=true;areaOverlay.window?.invalidateCursorRects(for:areaOverlay)}}
    lazy var areaOverlay=AreaOverlay(map:self)
    var onSelection: ((AreaSelection)->Void)?
    var onFinish: (()->Void)?
    private var start: GeoPoint?
    private var movingVertex: Int?
    override func layout() {
        super.layout();areaOverlay.frame=bounds;areaOverlay.needsDisplay=true
    }
    func editHandle(at point: NSPoint) -> SelectionHandle? {
        guard editingEnabled,!isDrawing,value.isReady else{return nil}
        let points=value.ring.map{convert($0.coordinate,toPointTo:self)}
        if value.shape == .circle,let center=value.center {
            let p=convert(center.coordinate,toPointTo:self)
            if hypot(point.x-p.x,point.y-p.y)<=10 {return .center}
        } else {
            for (index,p) in points.enumerated() {
                if hypot(point.x-p.x,point.y-p.y)<=10 {return .vertex(index)}
            }
        }
        func distance(_ p: NSPoint,_ a: NSPoint,_ b: NSPoint) -> CGFloat {
            let x=b.x-a.x,y=b.y-a.y,length=x*x+y*y
            guard length>0 else{return hypot(p.x-a.x,p.y-a.y)}
            let t=max(0,min(1,((p.x-a.x)*x+(p.y-a.y)*y)/length))
            return hypot(p.x-a.x-t*x,p.y-a.y-t*y)
        }
        for index in points.indices {
            if distance(point,points[index],points[(index+1)%points.count])<=7 {
                return value.shape == .circle ? .radius : .edge(index)
            }
        }
        if value.shape == .rectangle,value.containsInterior(GeoPoint(convert(point,toCoordinateFrom:self))) {return .body}
        return nil
    }
    private func nativeHit(at point:NSPoint)->NSView? {
        resolvingNativeHitTest=true;defer{resolvingNativeHitTest=false}
        return super.hitTest(point)
    }
    private func isInteractiveMapView(_ target:NSView?)->Bool {
        var ancestor=target
        while let view=ancestor,view !== self {
            if view is MKAnnotationView || view is NSControl {return true}
            ancestor=view.superview
        }
        return false
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local=convert(point,from:superview)
        let native=nativeHit(at:point)
        // Badges, their hosted buttons and native map controls retain clicks
        // even when a selection's transparent interior covers the same area.
        if isInteractiveMapView(native) {return native}
        if bounds.contains(local),(isDrawing || editHandle(at:local) != nil) {return areaOverlay}
        return native
    }
    override func mouseDown(with event: NSEvent) {
        let point=convert(event.locationInWindow,from:nil)
        let coordinate=GeoPoint(convert(point,toCoordinateFrom:self))
        if !isDrawing {
            guard let handle=editHandle(at:point) else {super.mouseDown(with:event);return}
            dragHandle=handle;dragOriginal=value;dragOrigin=coordinate;updateNavigation();return
        }
        if value.shape == .polygon {
            if event.clickCount == 2 && value.vertices.count>=3 {
                value.closed=true;onSelection?(value);onFinish?();return
            }
            if let index=value.vertices.indices.first(where:{ i in
                let p=convert(value.vertices[i].coordinate,toPointTo:self)
                return hypot(p.x-point.x,p.y-point.y)<14
            }) { movingVertex=index;return }
            if value.closed { value.vertices=[];value.closed=false }
            value.vertices.append(coordinate);onSelection?(value)
        } else { start=coordinate }
    }
    override func mouseDragged(with event: NSEvent) {
        guard !isEditing || editingEnabled else{return}
        let coordinate=GeoPoint(convert(convert(event.locationInWindow,from:nil),toCoordinateFrom:self))
        if let dragHandle,let dragOriginal {
            value=dragOriginal.moving(dragHandle,to:coordinate,from:dragOrigin)
            onSelection?(value);return
        }
        guard isDrawing else {super.mouseDragged(with:event);return}
        if let movingVertex,value.vertices.indices.contains(movingVertex) {
            value.vertices[movingVertex]=coordinate;onSelection?(value)
        } else if let start { value.draw(from:start,to:coordinate);onSelection?(value) }
    }
    override func mouseUp(with event: NSEvent) {
        if isEditing {
            mouseDragged(with:event)
            dragHandle=nil;dragOriginal=nil;dragOrigin=nil;updateNavigation();return
        }
        guard isDrawing else { super.mouseUp(with:event);return }
        if start != nil { mouseDragged(with:event);onFinish?() }
        start=nil;movingVertex=nil
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            if let dragOriginal {value=dragOriginal;onSelection?(value)}
            dragHandle=nil;dragOriginal=nil;dragOrigin=nil;updateNavigation();onFinish?()
        } else { super.keyDown(with:event) }
    }
}

/// Selection geometry is immediate vector UI, not cached map-tile content.
/// MapKit's raster overlay cache can retain an old footprint after replacement.
/// This layer intercepts drawing and selection handles; other map gestures pass through.
final class AreaOverlay: NSView {
    weak var map: DrawingMapView?
    init(map: DrawingMapView) {
        self.map=map;super.init(frame:map.bounds)
        autoresizingMask=[.width,.height];wantsLayer=true;layer?.zPosition=1000
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) {fatalError("init(coder:) has not been implemented")}
    override var isOpaque: Bool {false}
    override var isFlipped: Bool {map?.isFlipped ?? false}
    override var acceptsFirstResponder: Bool {true}
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {true}
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let map,!map.resolvingNativeHitTest else{return nil}
        let local=convert(point,from:superview)
        return bounds.contains(local) && (map.isDrawing || map.editHandle(at:map.convert(local,from:self)) != nil) ? self : nil
    }
    override func resetCursorRects() {
        guard let map,map.editingEnabled,map.value.isReady,!map.isDrawing else{return}
        let points=map.value.ring.map{map.convert($0.coordinate,toPointTo:self)}
        if map.value.shape == .rectangle,points.count==4 {
            let path=NSBezierPath();path.move(to:points[0]);points.dropFirst().forEach{path.line(to:$0)};path.close()
            let interior=path.bounds.insetBy(dx:12,dy:12).intersection(bounds)
            let corners=[NSPoint(x:interior.minX,y:interior.minY),NSPoint(x:interior.maxX,y:interior.minY),NSPoint(x:interior.maxX,y:interior.maxY),NSPoint(x:interior.minX,y:interior.maxY)]
            if !interior.isEmpty,corners.allSatisfy({path.contains($0)}) {addCursorRect(interior,cursor:.openHand)}
        }
        for index in points.indices {
            let a=points[index],b=points[(index+1)%points.count]
            let count=min(1000,max(1,Int(hypot(b.x-a.x,b.y-a.y)/8)))
            let cursor: NSCursor = map.value.shape == .rectangle
                ? (index%2==0 ? .resizeUpDown : .resizeLeftRight) : .crosshair
            for step in 0...count {
                let t=CGFloat(step)/CGFloat(count)
                let area=NSRect(x:a.x+(b.x-a.x)*t-7,y:a.y+(b.y-a.y)*t-7,width:14,height:14).intersection(bounds)
                if !area.isEmpty {addCursorRect(area,cursor:cursor)}
            }
        }
        if map.value.shape == .circle,let center=map.value.center {
            let p=map.convert(center.coordinate,toPointTo:self)
            addCursorRect(NSRect(x:p.x-10,y:p.y-10,width:20,height:20).intersection(bounds),cursor:.openHand)
        }
    }
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self);map?.mouseDown(with:event)
    }
    override func mouseDragged(with event: NSEvent) {map?.mouseDragged(with:event)}
    override func mouseUp(with event: NSEvent) {map?.mouseUp(with:event)}
    override func keyDown(with event: NSEvent) {map?.keyDown(with:event)}
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.cgContext.clear(bounds)
        guard let map else {return}
        let value=map.value
        guard value.isReady || map.isDrawing else {return}
        let points=value.ring.map{map.convert($0.coordinate,toPointTo:self)}
        guard let first=points.first else {return}
        let path=NSBezierPath();path.move(to:first)
        for point in points.dropFirst(){path.line(to:point)}
        if value.closed && points.count>=3 {
            path.close();NSColor.controlAccentColor.withAlphaComponent(0.14).setFill();path.fill()
        }
        path.lineWidth=2;path.lineJoinStyle = .round
        NSColor.controlAccentColor.setStroke();path.stroke()
        if map.editingEnabled {
            var handles=value.shape == .circle ? [] : points
            if value.shape == .rectangle {
                handles += points.indices.map {i in
                    let next=points[(i+1)%points.count]
                    return NSPoint(x:(points[i].x+next.x)/2,y:(points[i].y+next.y)/2)
                }
            } else if value.shape == .circle {
                handles=points.enumerated().filter{$0.offset%24==0}.map(\.element)
                if let center=value.center {handles.append(map.convert(center.coordinate,toPointTo:self))}
            }
            for point in handles {
                let handle=NSBezierPath(ovalIn:NSRect(x:point.x-6,y:point.y-6,width:12,height:12))
                NSColor.controlAccentColor.setFill();handle.fill()
                NSColor.windowBackgroundColor.setStroke();handle.lineWidth=2;handle.stroke()
            }
        }
    }
}
