// SPDX-License-Identifier: GPL-2.0-or-later
import AppKit
import Combine
import Foundation
import MapKit
import Observation
import LegacyGPSReviverKit

@MainActor final class MenuState: ObservableObject {
    static let shared=MenuState()
    @Published var canBuild=false
    @Published var busy=false
    @Published var operation=""
    func sync(_ model: AppModel) {canBuild=model.canBuild;busy=model.busy;operation=model.action}
}

enum WorkspacePage: String, CaseIterable, Identifiable {
    case compose, history, device
    var id: String { rawValue }
    var title: String {
        switch self { case .compose: "Kaart maken"; case .history: "Kaartgeschiedenis"; case .device: "GPS-apparaat" }
    }
    var symbol: String {
        switch self { case .compose: "map"; case .history: "clock.arrow.circlepath"; case .device: "cable.connector" }
    }
}

struct FoundDevice {
    var name: String
    var productID: Int
    var supported: Bool
    var capacity: Int
    var message: String
}

@Observable final class AppModel {
    var page: WorkspacePage = .compose
    var selection=AreaSelection()
    var name=T("Nieuwe kaart")
    var profile="land" // Legacy serialization only; selected categories determine content.
    var detail="balanced"
    var categories=InfoCategory.defaultSelection
    var sourceMode="extract"
    var sourceFile=""
    var refresh=false
    var drawing=false
    var searchText=""
    var searchBusy=false
    let locations=LocationService()
    var ownLocation: GeoPoint? = nil
    var ownLocationTitle="Mijn locatie"
    var mapTarget: MKCoordinateRegion? = nil
    var mapTargetID=UUID()
    var history: [HistoryItem]=[]
    var selectedID: String? = nil
    var builtID: String? = nil
    var mapPreview: MapPreview? = nil
    var previewID: String? = nil
    var showPreview=true
    var visiblePreview: MapPreview? {
        guard showPreview,!drawing,let built,built.id==previewID else{return nil}
        return mapPreview
    }
    @ObservationIgnored private var previewTask: Task<Void,Never>?
    func loadPreview(for item: HistoryItem) {
        guard item.id != previewID else{return}
        previewTask?.cancel();mapPreview=nil;previewID=item.id;showPreview=true
        let url=URL(fileURLWithPath:item.path).appendingPathComponent("preview.json")
        previewTask=Task { [weak self] in
            let value=await Task.detached(priority:.userInitiated) { () -> MapPreview? in
                guard let data=try? Data(contentsOf:url),
                      let preview=try? JSONDecoder().decode(MapPreview.self,from:data),preview.version==1 else{return nil}
                return preview
            }.value
            guard !Task.isCancelled,self?.previewID==item.id else{return}
            self?.mapPreview=value
        }
    }

    var ports: [String]=[]
    var port="" { didSet { if port != oldValue { device=nil;deviceMaps=nil;deviceMapsReadAt=nil;pendingDeviceWrite=nil;preparedMapAddition=nil }; UserDefaults.standard.set(port,forKey:"serialPort") } }
    var device: FoundDevice? = nil
    var deviceMaps: DeviceMapInventory? = nil
    var showDeviceMaps=false
    var deviceMapsReadAt: Date? = nil
    var removeCandidate: DeviceMapEntry? = nil
    var pendingDeviceWrite: HistoryItem? = nil
    var pendingWritePage:WorkspacePage = .device
    var preparedMapAddition:MapAdditionPreview? = nil
    var busy=false {didSet {MenuState.shared.sync(self)}}
    var action="" {didSet {MenuState.shared.sync(self)}}
    var status="Selecteer een gebied op de kaart."
    var fraction: Double? = nil
    var error: String? = nil
    var log: [String]=[]
    var showingLog=false
    var showInspector=true
    var settingsTab="general"
    var sendCandidate: HistoryItem? = nil
    var endpoint: String {
        get { UserDefaults.standard.string(forKey:"overpassEndpoint") ?? "https://overpass-api.de/api/interpreter" }
        set { UserDefaults.standard.set(newValue,forKey:"overpassEndpoint") }
    }
    @ObservationIgnored var process: Process?
    @ObservationIgnored var loaded=false
    let root: URL

    init() {
        if let custom=ProcessInfo.processInfo.environment["REVIVER_STORE"] {
            root=URL(fileURLWithPath:custom,isDirectory:true)
        } else {
            root=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
                .appendingPathComponent("LegacyGPSReviver",isDirectory:true)
        }
        port=UserDefaults.standard.string(forKey:"serialPort") ?? ""
        do {
            try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
            if let data=try? Data(contentsOf:root.appendingPathComponent("draft.json")),
               let recipe=try? JSONDecoder().decode(MapRecipe.self,from:data) {
                apply(recipe)
                let saved=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any]
                if sourceFile.isEmpty && saved?["sourceMode"] == nil {sourceMode="extract"}
            }
        } catch { self.error="De lokale opslag kon niet worden geopend: \(error.localizedDescription)" }
    }

    var current: HistoryItem? { history.first { $0.id == selectedID } }
    var built: HistoryItem? {
        let currentRecipe=recipe
        return history.first{$0.complete && $0.config?.hasSameContents(as:currentRecipe) == true}
    }
    var sizeEstimate: MapSizeEstimate? {
        guard selection.isReady else{return nil}
        return MapSizer.estimate(recipe,areaKm2:selection.areaKm2,history:history)
    }
    var cardCapacity: Int {
        if let capacity=device?.capacity,capacity>0{return capacity}
        return 8_388_608
    }
    var canBuild: Bool { selection.isReady && !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && !categories.isEmpty && !busy }
    var canTransfer: Bool { !busy && device?.supported == true && !port.isEmpty }
    var recipe: MapRecipe {
        MapRecipe(name:name,selection:selection,profile:profile,detail:detail,categories:categories,
                  sourceFile:sourceFile,endpoint:endpoint,refresh:refresh,sourceMode:sourceMode)
    }
    func persist() {
        MenuState.shared.sync(self)
        do { try JSONEncoder().encode(recipe).write(to:root.appendingPathComponent("draft.json"),options:.atomic) }
        catch { self.error="Gebied opslaan mislukt: \(error.localizedDescription)" }
    }
    func apply(_ recipe: MapRecipe) {
        name=recipe.name;profile=recipe.profile;detail=recipe.detail
        categories=Set(recipe.categories);sourceMode=recipe.sourceMode;sourceFile=recipe.sourceFile;refresh=recipe.refresh
        if let saved=recipe.selection { selection=saved }
        else {
            selection=AreaSelection();selection.shape = .polygon
            selection.vertices=recipe.geometry.filter{$0.count==2}.map{GeoPoint($0[0],$0[1])};selection.closed=true
        }
        if selection.shape != .rectangle {selection=selection.enclosingRectangle()}
    }
    func use(_ item: HistoryItem) {
        guard let config=item.config else { return }
        apply(config);loadPreview(for:item);drawing=false;page = .compose;focusSelection();persist()
    }
    func newMap() {
        guard !busy else { return }
        selection=AreaSelection();name=T("Nieuwe kaart");builtID=nil;drawing=false;page = .compose
        sourceFile="";refresh=false;sourceMode="extract"
        profile="land";categories=InfoCategory.defaultSelection
        persist()
    }
    func changeShape(_ shape: SelectionShape) {
        selection=AreaSelection();selection.shape=shape;drawing=true;persist()
    }
    func updateSelection(_ value: AreaSelection) { selection=value;persist() }
    func finishPolygon() { selection.closed=true;drawing=false;persist() }
    func undoPoint() { if !selection.vertices.isEmpty { selection.vertices.removeLast();selection.closed=false;persist() } }
    func focusSelection() {
        let points=selection.ring.isEmpty
            ? history.first(where:{$0.config != nil})?.config?.geometry.filter{$0.count==2}.map{GeoPoint($0[0],$0[1])} ?? []
            : selection.ring
        guard let first=points.first else { return }
        var rect=MKMapRect.null
        for point in points {
            var lon=point.longitude
            while lon-first.longitude>180 { lon -= 360 };while lon-first.longitude < -180 { lon += 360 }
            let p=MKMapPoint(CLLocationCoordinate2D(latitude:point.latitude,longitude:lon))
            rect=rect.union(MKMapRect(x:p.x,y:p.y,width:1,height:1))
        }
        mapTarget=MKCoordinateRegion(rect.insetBy(dx:-rect.width*0.25,dy:-rect.height*0.25));mapTargetID=UUID()
    }
    func search() {
        guard !searchText.trimmingCharacters(in:.whitespaces).isEmpty else { return }
        searchBusy=true
        Task {
            defer { searchBusy=false }
            let request=MKLocalSearch.Request();request.naturalLanguageQuery=searchText
            do {
                let result=try await MKLocalSearch(request:request).start()
                guard !result.mapItems.isEmpty else { error="Geen plaats gevonden. Probeer een plaatsnaam en land.";return }
                let center=result.mapItems[0].location.coordinate
                mapTarget=MKCoordinateRegion(center:center,latitudinalMeters:7000,longitudinalMeters:9000)
                mapTargetID=UUID()
            } catch { self.error="Zoeken mislukt: \(error.localizedDescription)" }
        }
    }
    func goToMyLocation() {
        guard !busy,!locations.isLocating else{return}
        status="Je locatie ophalen…";error=nil;drawing=false;page = .compose
        locations.request { [weak self] result in
            guard let self else{return}
            switch result {
            case .success(let location):
                self.centerOnLocation(GeoPoint(location.coordinate),title:"Mijn locatie",
                                      span:max(4000,min(100_000,location.horizontalAccuracy*6)))
                self.status="Kaart gecentreerd op je locatie (circa ±\(Int(location.horizontalAccuracy)) m)."
            case .failure(let failure):self.error=failure.localizedDescription;self.status="Locatie niet beschikbaar."
            }
        }
    }
    func centerOnLocation(_ point: GeoPoint,title: String,span: Double=6000) {
        guard LocationValidation.isCoordinate(latitude:point.latitude,longitude:point.longitude) else{return}
        ownLocation=point;ownLocationTitle=title;page = .compose;drawing=false
        mapTarget=MKCoordinateRegion(center:point.coordinate,latitudinalMeters:span,longitudinalMeters:span)
        mapTargetID=UUID()
    }
    func goToGPSLocation() {
        guard canTransfer else{return}
        Task {await run("location",config:["port":port])}
    }
    func selectSource() {
        let panel=NSOpenPanel();panel.allowedContentTypes=[];panel.allowsMultipleSelection=false
        panel.message=T("Kies een OpenStreetMap-extract (.osm.pbf, .osm of .xml).")
        guard panel.runModal() == .OK, let url=panel.url else { return }
        sourceFile=url.path;persist()
    }
    func importImage() {
        guard !busy else { return }
        let panel=NSOpenPanel();panel.message=T("Importeer een Garmin gmapsupp.img in de kaartgeschiedenis.")
        guard panel.runModal() == .OK, let url=panel.url else { return }
        Task { await run("import",config:["image":url.path,"name":url.deletingPathExtension().lastPathComponent]) }
    }
    func importBackup() {
        guard !busy else {return}
        let panel=NSOpenPanel();panel.canChooseDirectories=true;panel.canChooseFiles=false
        panel.message=T("Kies een backupmap met manifest.json en restore.img. De inhoud wordt gecontroleerd en gekopieerd.")
        guard panel.runModal() == .OK,let url=panel.url else {return}
        Task {await run("import-backup",config:["directory":url.path])}
    }
    func buildMap() {
        guard canBuild else { return };persist()
        do {
            let data=try JSONEncoder().encode(recipe)
            let config=try JSONSerialization.jsonObject(with:data) as? [String:Any] ?? [:]
            Task { await run("build",config:config) }
        } catch { self.error=error.localizedDescription }
    }
    func probe() {
        guard !busy,!port.isEmpty else{return}
        device=nil;deviceMaps=nil;deviceMapsReadAt=nil
        Task {await readDeviceAndMaps()}
    }
    func setDeviceMapsVisible(_ visible:Bool) {
        showDeviceMaps=visible
        guard visible,!busy,deviceMaps==nil else{return}
        Task {
            if port.isEmpty {await run("ports")}
            guard !port.isEmpty else {error="Geen seriële poort gevonden";return}
            await readDeviceAndMaps()
        }
    }
    func manageMaps() {
        guard !busy else{return}
        page = .device
        device=nil;deviceMaps=nil;deviceMapsReadAt=nil
        Task {
            if port.isEmpty {await run("ports")}
            guard !port.isEmpty else{return}
            await readDeviceAndMaps()
        }
    }
    private func readDeviceAndMaps() async {
        await run("probe",config:["port":port])
        if error == nil,device?.supported == true {await refreshDeviceMaps()}
    }
    func refreshDeviceMaps() async {
        guard canTransfer else{return}
        deviceMaps=nil;deviceMapsReadAt=nil
        await run("device-maps",config:["port":port,"baud":baud])
    }
    func showDeviceMap(_ map:DeviceMapEntry) {
        guard let bounds=map.bounds else{return}
        var east=bounds.east
        if east<bounds.west {east+=360}
        let latitude=(bounds.north+bounds.south)/2
        let longitude=(bounds.west+east)/2
        let normalized=(longitude+540).truncatingRemainder(dividingBy:360)-180
        let span=MKCoordinateSpan(latitudeDelta:max(0.002,(bounds.north-bounds.south)*1.25),longitudeDelta:max(0.002,(east-bounds.west)*1.25))
        mapTarget=MKCoordinateRegion(center:.init(latitude:latitude,longitude:normalized),span:span)
        mapTargetID=UUID();showDeviceMaps=true;drawing=false;page = .compose
    }
    func prepareMapAddition(_ item:HistoryItem,name:String) async {
        guard !busy,item.complete,DeviceMapName.isValid(name) else{return}
        preparedMapAddition=nil
        if port.isEmpty {await run("ports")}
        guard !Task.isCancelled else{return}
        guard !port.isEmpty else {error="Geen seriële poort gevonden";return}
        await readDeviceAndMaps()
        guard !Task.isCancelled,error==nil,device?.supported==true,let inventory=deviceMaps else{return}
        await run("prepare-add-map",config:["port":port,"baud":baud,"id":item.id,"newName":DeviceMapName.normalized(name),"indexHash":inventory.indexHash])
    }
    func addMap(_ item:HistoryItem,name:String) {
        guard canTransfer,item.complete,DeviceMapName.isValid(name),let prepared=preparedMapAddition,
              prepared.incomingID==item.id,prepared.name==DeviceMapName.normalized(name),prepared.fits else{return}
        pendingWritePage = .compose
        Task {
            await run("add-map",config:["port":port,"baud":baud,"preparedID":prepared.preparedID,"indexHash":prepared.indexHash])
            await run("list")
        }
    }
    func removeMap(_ map:DeviceMapEntry) {removeMaps([map])}
    func removeMaps(_ maps:[DeviceMapEntry]) {
        guard canTransfer,!maps.isEmpty,let inventory=deviceMaps,
              maps.allSatisfy({ candidate in candidate.removable && inventory.maps.contains(where:{$0.id==candidate.id && $0.removable}) }) else{return}
        pendingWritePage=page
        Task {
            await run("remove-map",config:["port":port,"baud":baud,"mapIDs":maps.map(\.id),"indexHash":inventory.indexHash])
            await run("list")
        }
    }
    func verifyDeviceWrite() {
        guard !busy,!port.isEmpty,let item=pendingDeviceWrite else{return}
        Task {
            await run("probe",config:["port":port])
            guard error == nil,device?.supported == true else{return}
            await run("verify",config:["port":port,"id":item.id,"baud":baud])
            if error == nil {
                await refreshDeviceMaps()
                showDeviceMaps=true;page=pendingWritePage
            }
        }
    }
    func backup() { Task { await run("backup",config:["port":port,"name":"Backup van \(device?.name ?? "GPS")"]) } }
    func restore(_ item: HistoryItem) {
        guard canTransfer && item.complete else { return }
        Task { await run("restore",config:["port":port,"id":item.id,"baud":baud]) }
    }
    func verify(_ item: HistoryItem) {
        guard canTransfer && item.complete else { return }
        Task { await run("verify",config:["port":port,"id":item.id,"baud":baud]) }
    }
    var baud: Int { UserDefaults.standard.integer(forKey:"baud") == 57600 ? 57600 : 115200 }

    func start() async {
        guard !loaded else { return };loaded=true
        await run("list");if let built {loadPreview(for:built)};focusSelection();await run("ports")
    }

    func pythonPath() -> String {
        if let custom=ProcessInfo.processInfo.environment["REVIVER_PYTHON"],!custom.isEmpty { return custom }
        if let bundled=BundledRuntime.python(in:Bundle.main.resourceURL) { return bundled.path }
        if let custom=UserDefaults.standard.string(forKey:"pythonPath"),!custom.isEmpty { return custom }
        if let url=Bundle.main.url(forResource:"Runtime",withExtension:"json"),
           let data=try? Data(contentsOf:url), let obj=try? JSONSerialization.jsonObject(with:data) as? [String:String],
           let path=obj["python"] { return path }
        return ""
    }
    func run(_ action: String, config: [String:Any]=[:]) async {
        guard !busy else { return }
        let quiet=["list","ports"].contains(action)
        busy=true;self.action=action;fraction=nil
        if ["restore","remove-map","add-map"].contains(action) {deviceMaps=nil;deviceMapsReadAt=nil;pendingDeviceWrite=nil}
        if !quiet { error=nil;log=[];status=action == "build" ? "Kaart voorbereiden…" : "Verbinding maken…" }
        defer {
            if ["restore","remove-map","add-map"].contains(action) {device=nil;deviceMaps=nil;deviceMapsReadAt=nil}
            busy=false;self.action="";process=nil
        }
        let file=root.appendingPathComponent("request-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at:file) }
        do {
            let python=pythonPath()
            guard FileManager.default.isExecutableFile(atPath:python) else {
                throw AppFailure.message("Python-omgeving ontbreekt. Voer scripts/setup.sh en scripts/build.sh uit, of kies de Python-omgeving in Instellingen.")
            }
            guard let resources=Bundle.main.resourceURL else { throw AppFailure.message("App-resources ontbreken.") }
            let worker=resources.appendingPathComponent("backend/worker.py")
            guard FileManager.default.fileExists(atPath:worker.path) else { throw AppFailure.message("Worker ontbreekt in de app-bundel. Bouw de app opnieuw.") }
            try JSONSerialization.data(withJSONObject:config).write(to:file,options:.atomic)
            let task=Process();let output=Pipe()
            task.executableURL=URL(fileURLWithPath:python)
            task.arguments=["-B","-u",worker.path,action,"--root",root.path,"--config",file.path]
            task.standardOutput=output;task.standardError=output
            var environment=ProcessInfo.processInfo.environment
            environment["PYTHONUNBUFFERED"]="1";environment["PYTHONDONTWRITEBYTECODE"]="1"
            task.environment=environment;process=task
            try task.run()
            for try await line in output.fileHandleForReading.bytes.lines {
                if let data=line.data(using:.utf8), let obj=try? JSONSerialization.jsonObject(with:data) as? [String:Any] {
                    consume(obj)
                } else if !line.isEmpty { log.append(line) }
            }
            task.waitUntilExit()
            if task.terminationStatus != 0 && error == nil { error="De bewerking is gestopt. Bekijk het log en probeer opnieuw." }
            if !quiet && error == nil {
                switch action {
                case "restore": status="Kaart geschreven. Herstart de GPS, lees de apparaatinfo opnieuw en controleer de overdracht."
                case "remove-map", "add-map": status="Aangepaste kaartset geschreven. Herstart de GPS en controleer de overdracht."
                case "prepare-add-map": status="De kaartset is gecontroleerd en klaar om toe te voegen."
                case "device-maps": status="Kaarten en vrije ruimte uit de GPS gelezen."
                case "verify": status="Alle kaartbestanden zijn identiek teruggelezen."
                case "backup": status="Volledige kaartbackup bewaard."
                case "build": status="Kaart gebouwd en bewaard in de geschiedenis."
                case "import": status="Kaart geïmporteerd in de geschiedenis."
                case "location": status="Kaart gecentreerd op de laatst gemelde GPS-positie. Dit kan een oudere positie zijn."
                default: status="Apparaatinformatie opgehaald."
                }
            }
        } catch { self.error=error.localizedDescription }
    }
    private func consume(_ obj: [String:Any]) {
        switch obj["event"] as? String {
        case "progress":
            if let value=obj["fraction"] as? Double { fraction=value }
            if let text=obj["message"] as? String { status=text;log.append(text) }
        case "error":
            error=obj["message"] as? String
            status="Bewerking mislukt.";fraction=nil
            if let detail=obj["detail"] as? String {log.append(detail)}
        case "history":
            if let values=obj["items"],let data=try? JSONSerialization.data(withJSONObject:values) {
                do { history=try JSONDecoder().decode([HistoryItem].self,from:data) }
                catch { self.error="Kaartgeschiedenis lezen mislukt: \(error.localizedDescription)" }
            }
        case "ports":
            ports=obj["ports"] as? [String] ?? []
            if port.isEmpty || !ports.contains(port) { port=ports.first(where:{$0.contains("usbserial")}) ?? ports.first ?? "" }
        case "device":
            device=FoundDevice(name:obj["name"] as? String ?? "GPS",productID:obj["productID"] as? Int ?? 0,
                               supported:obj["supported"] as? Bool ?? false,capacity:obj["capacity"] as? Int ?? 0,
                               message:obj["message"] as? String ?? "")
        case "deviceMaps":
            if let data=try? JSONSerialization.data(withJSONObject:obj) {
                do {deviceMaps=try JSONDecoder().decode(DeviceMapInventory.self,from:data);deviceMapsReadAt=Date()}
                catch {self.error="Kaartlijst lezen mislukt: \(error.localizedDescription)"}
            }
        case "additionPreview":
            if let data=try? JSONSerialization.data(withJSONObject:obj) {
                do {preparedMapAddition=try JSONDecoder().decode(MapAdditionPreview.self,from:data)}
                catch {self.error="Kaartset controleren mislukt: \(error.localizedDescription)"}
            }
        case "position":
            if let latitude=obj["latitude"] as? Double,let longitude=obj["longitude"] as? Double {
                centerOnLocation(GeoPoint(longitude,latitude),title:"GPS-positie (laatst gemeld)")
            }
        case "result":
            if let value=obj["item"],let data=try? JSONSerialization.data(withJSONObject:value),
               let item=try? JSONDecoder().decode(HistoryItem.self,from:data) {
                history.removeAll{$0.id==item.id};history.insert(item,at:0);selectedID=item.id
                if action == "build" { builtID=item.id;loadPreview(for:item) }
                else if ["remove-map","add-map"].contains(action) {
                    pendingDeviceWrite=item;page=pendingWritePage
                    if action == "add-map",item.state == "written_restart_required" {
                        selection=AreaSelection();drawing=false;builtID=nil
                        previewTask?.cancel();mapPreview=nil;previewID=nil
                    }
                }
                else if action == "verify",pendingDeviceWrite?.id==item.id {
                    if item.state == "verified" {pendingDeviceWrite=nil}
                    page = pendingWritePage
                }
                else { page = .history }
            }
        default: break
        }
        if log.count > 500 { log.removeFirst(log.count-500) }
    }
}

enum AppFailure: LocalizedError {
    case message(String)
    var errorDescription: String? { if case let .message(text)=self { text } else { nil } }
}
