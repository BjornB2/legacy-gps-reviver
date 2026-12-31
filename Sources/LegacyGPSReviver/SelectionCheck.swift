// SPDX-License-Identifier: GPL-2.0-or-later
import AppKit
import MapKit
import LegacyGPSReviverKit

/// Exercises AppKit hit testing/event handlers in an unordered, invisible window.
/// Never activates the app, moves the mouse or sends desktop input.
enum SelectionCheck {
    static func run() throws {
        let window=NSWindow(contentRect:NSRect(x:-10000,y:-10000,width:900,height:700),styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        let map=DrawingMapView(frame:NSRect(x:0,y:0,width:900,height:700))
        window.contentView=map;map.addSubview(map.areaOverlay)
        map.setRegion(.init(center:.init(latitude:52.35,longitude:13.42),latitudinalMeters:7000,longitudinalMeters:9000),animated:false)
        map.layoutSubtreeIfNeeded()
        guard !window.isVisible else {throw AppFailure.message("Headless check unexpectedly visible")}
        var original=AreaSelection()
        original.draw(from:GeoPoint(13.40,52.33),to:GeoPoint(13.44,52.37))
        var count=0
        func point(_ geo: GeoPoint) -> NSPoint {map.convert(geo.coordinate,toPointTo:map)}
        func drag(_ selection: AreaSelection,handle: SelectionHandle,at start: NSPoint,to end: NSPoint) throws {
            map.value=selection;map.isDrawing=false
            guard map.editHandle(at:start)==handle else {throw AppFailure.message("Handle hit failed: \(handle)")}
            guard let target=map.hitTest(map.convert(start,to:map.superview)),target===map.areaOverlay else {throw AppFailure.message("Selection drag was routed to map navigation")}
            let before=GeoPoint(map.centerCoordinate)
            for (index,pair) in [(NSEvent.EventType.leftMouseDown,start),(.leftMouseDragged,end),(.leftMouseUp,end)].enumerated() {
                guard let event=NSEvent.mouseEvent(with:pair.0,location:map.convert(pair.1,to:nil),modifierFlags:[],
                    timestamp:ProcessInfo.processInfo.systemUptime+Double(index)*0.02,windowNumber:window.windowNumber,
                    context:nil,eventNumber:index,clickCount:1,pressure:1) else {throw AppFailure.message("No synthetic event")}
                switch pair.0 {
                case .leftMouseDown:target.mouseDown(with:event)
                case .leftMouseDragged:target.mouseDragged(with:event)
                default:target.mouseUp(with:event)
                }
                if index<2 && map.isScrollEnabled {throw AppFailure.message("Map navigation stayed enabled during selection drag")}
            }
            guard map.value != selection,map.value.isReady,map.isScrollEnabled,
                  before.distance(to:GeoPoint(map.centerCoordinate))<0.5,!window.isVisible else {throw AppFailure.message("Selection did not resize correctly or map moved")}
            count+=1
        }
        for index in 0..<4 {
            let a=point(original.vertices[index]),b=point(original.vertices[(index+1)%4])
            let middle=NSPoint(x:(a.x+b.x)/2,y:(a.y+b.y)/2)
            let end=NSPoint(x:middle.x+(index%2==1 ? 24 : 0),y:middle.y+(index%2==0 ? 24 : 0))
            try drag(original,handle:.edge(index),at:middle,to:end)
            try drag(original,handle:.vertex(index),at:a,to:NSPoint(x:a.x+18,y:a.y+18))
        }
        // Interior left-drag moves the whole rectangle rather than the map.
        let rectangleCenter=point(GeoPoint(13.42,52.35))
        try drag(original,handle:.body,at:rectangleCenter,to:NSPoint(x:rectangleCenter.x+35,y:rectangleCenter.y+20))
        let shifted=map.value
        let oldWidth=original.vertices[1].longitude-original.vertices[0].longitude
        let oldHeight=original.vertices[2].latitude-original.vertices[1].latitude
        guard abs((shifted.vertices[1].longitude-shifted.vertices[0].longitude)-oldWidth)<1e-9,
              abs((shifted.vertices[2].latitude-shifted.vertices[1].latitude)-oldHeight)<1e-9 else {throw AppFailure.message("Body drag resized the rectangle")}

        // The transparent selection interior must not steal controls from a
        // GPS-card annotation occupying the same screen location.
        map.value=original
        let entry=DeviceMapEntry(id:"selection-check",name:"Fixture",size:1,allocatedSize:512,removable:true,
            bounds:.init(west:13.41,south:52.34,east:13.43,north:52.36))
        let badge=MKAnnotationView(annotation:DeviceMapAnnotation(entry),reuseIdentifier:nil)
        badge.frame=NSRect(x:rectangleCenter.x-35,y:rectangleCenter.y-15,width:70,height:30)
        let button=NSButton(title:"Fixture",target:nil,action:nil);button.frame=badge.bounds
        badge.addSubview(button);map.addSubview(badge)
        let controlHit=map.hitTest(map.convert(rectangleCenter,to:map.superview))
        guard let controlHit,controlHit===button || controlHit.isDescendant(of:button) else {throw AppFailure.message("Selection interior stole the GPS-map button")}
        badge.removeFromSuperview()

        var circle=AreaSelection();circle.shape = .circle
        circle.draw(from:GeoPoint(13.42,52.35),to:GeoPoint(13.44,52.35))
        let center=point(circle.center!),edge=point(circle.ring[24])
        try drag(circle,handle:.center,at:center,to:NSPoint(x:center.x+25,y:center.y+25))
        try drag(circle,handle:.radius,at:edge,to:NSPoint(x:edge.x+30,y:edge.y))
        var polygon=original;polygon.shape = .polygon
        let corner=point(polygon.vertices[0]),next=point(polygon.vertices[1])
        try drag(polygon,handle:.vertex(0),at:corner,to:NSPoint(x:corner.x+20,y:corner.y+20))
        let middle=NSPoint(x:(corner.x+next.x)/2,y:(corner.y+next.y)/2)
        try drag(polygon,handle:.edge(0),at:middle,to:NSPoint(x:middle.x,y:middle.y+25))
        map.value=original
        let outside=NSPoint(x:20,y:20)
        guard map.editHandle(at:outside)==nil,map.hitTest(map.convert(outside,to:map.superview)) !== map.areaOverlay else {throw AppFailure.message("Selection captured ordinary map navigation")}
        // A background operation disabling edits during an existing body drag
        // must not allow the remaining mouse events to change the selection.
        guard let down=NSEvent.mouseEvent(with:.leftMouseDown,location:map.convert(rectangleCenter,to:nil),modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1),
              let up=NSEvent.mouseEvent(with:.leftMouseUp,location:map.convert(NSPoint(x:rectangleCenter.x+40,y:rectangleCenter.y+30),to:nil),modifierFlags:[],timestamp:0.1,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1) else {throw AppFailure.message("No busy-drag events")}
        map.areaOverlay.mouseDown(with:down)
        guard map.isEditing else {throw AppFailure.message("Body drag did not start")}
        map.editingEnabled=false
        map.areaOverlay.mouseUp(with:up)
        guard map.value==original,!map.isEditing,map.isScrollEnabled else {throw AppFailure.message("Busy transition still changed selection")}
        guard map.editHandle(at:point(original.vertices[0]))==nil,
              map.editHandle(at:rectangleCenter)==nil,
              map.hitTest(map.convert(rectangleCenter,to:map.superview)) !== map.areaOverlay else {throw AppFailure.message("Busy map still editable")}
        map.editingEnabled=true;map.isDrawing=true
        guard map.editHandle(at:rectangleCenter)==nil else {throw AppFailure.message("Drawing mode exposed a move handle")}
        map.isDrawing=false
        map.value=AreaSelection()
        let selectable=DeviceMapEntry(id:"click-test",name:"Click test",size:1024,allocatedSize:1024,removable:true,
            bounds:.init(west:-180,south:-85,east:180,north:85))
        map.selectableMaps=[selectable]
        var clicked:String?
        map.onSelectMap={clicked=$0}
        map.areaOverlay.mouseDown(with:down)
        guard clicked=="click-test" else {throw AppFailure.message("Interior click did not select map")}
        NSCursor.resizeUpDown.set();map.areaOverlay.mouseMoved(with:up)
        guard NSCursor.current==NSCursor.arrow else {throw AppFailure.message("Resize cursor stuck outside selection")}
        window.close()
        print("HEADLESS SELECTION PASS: \(count) edge/corner/body/center/radius drags; GPS-map controls clickable; map center stable; window never shown")
    }
}
