import Foundation
import Combine
import Network
import CoreBluetooth

final class Reader:NSObject,ObservableObject,CBCentralManagerDelegate,CBPeripheralDelegate {
    @Published var status="Нет подключения"
    @Published var active=false
    @Published var ready=false
    @Published var devices=[CBPeripheral]()
    @Published var data=[Int:Double]()
    @Published private(set) var lastReport:DiagnosticReport?
    private var engineCodeDate:Date?
    private var hybridCodeDate:Date?
    private var batteryRequested=false
    private var requestedGroups=Set<NXDriveGroup>()
    @Published var codes="Нет запроса"
    @Published var log=[String]()
    @Published var sensors=[Sensor]()
    @Published var history = Reader.loadHistory()
    private static func loadHistory()->[Trip] {
        guard let bytes=UserDefaults.standard.data(forKey:"trips03"),bytes.count<=262144,
              let trips=try? JSONDecoder().decode([Trip].self,from:bytes) else{return []}
        return Array(trips.prefix(30))
    }
    @Published var trip = Trip()
    @Published var traces = [Int:[Double]]()
    @Published var demo = false
    @Published var mode = 0
    @Published var frame = DriveDemo(0,mode:0)
    private var tick = 0.0
    private var sessionStarted = ProcessInfo.processInfo.systemUptime
    private var voltageChecked = -Double.infinity
    private var sampleTimes = [Int:TimeInterval]()
    private var watchdog: Timer?
    private var stability=StabilityEngine()
    private var blackBox=BlackBox()
    private var sentAt:TimeInterval=0
    @Published private(set) var diagnosticJournal=[String]()
    @Published private(set) var previousJournal=Reader.loadJournal()
    private static var journalURL:URL? {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first?.appendingPathComponent("NX-BlackBox.txt")
    }
    private static func loadJournal()->[String] {
        guard let url=journalURL,let size=(try? url.resourceValues(forKeys:[.fileSizeKey]))?.fileSize,size<=700000,
              let raw=try? String(contentsOf:url,encoding:.utf8) else{return []}
        return Array(raw.components(separatedBy:"\n").suffix(500))
    }
    private let journalQueue=DispatchQueue(label:"NX.BlackBox.disk",qos:.utility)
    private var lastJournalSave = -Double.infinity
    private func saveJournal(force:Bool=false){
        guard !lab else{return}
        let now=ProcessInfo.processInfo.systemUptime
        guard force || now-lastJournalSave>=5,let url=Self.journalURL else{return}
        lastJournalSave=now
        let snapshot=diagnosticJournal.joined(separator:"\n")
        journalQueue.async {
            do {
                try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
                try snapshot.write(to:url,atomically:true,encoding:.utf8)
            } catch { /* Logging must never interrupt diagnostics. */ }
        }
    }
    private func record(_ event:String){
        blackBox.record(event,uptime:ProcessInfo.processInfo.systemUptime)
        diagnosticJournal=blackBox.entries
        saveJournal()
    }

    func persist() {
        if let bytes = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(bytes,forKey:"trips03")
        }
    }
    func simulate() {
        guard !active else {return}
        demo=true; active=true; tick=0
        status="Демо · без подключения"
        sensors=Sensor.all.filter{$0.id != 8 && $0.id != 9}
        advance()
    }
    func advance() {
        guard demo else {return}
        tick += 1
        frame=DriveDemo(tick,mode:mode)
        data=frame.values
        for (id,v) in data {trace(id,v)}
    }
    func trace(_ id:Int,_ v:Double) {
        traces[id]=Array(((traces[id] ?? [])+[v]).suffix(60))
    }
    @Published private(set) var adapterVersion="—"
    @Published private(set) var adapterProtocol="—"
    @Published private(set) var adapterVoltage:Double?
    @Published var vehicleProfile=VehicleProfile.automatic
    private var sessionProfile=VehicleProfile.automatic
    @Published private(set) var lab=false
    static let labNames = [
        "Норма","Медленные ответы","Низкое напряжение","Зависание","Ошибка шины",
        "Разрыв связи","Неверный PID","Переполнение буфера","Двойной терминатор",
        "Фрагментированный ответ","Расширенный поиск датчиков","Повреждённая маска PID",
        "Два ЭБУ · разные обороты","Конфликт показаний одного ЭБУ",
        "Ответ неизвестного ЭБУ","Датчик только во втором диапазоне"
    ]
    @Published private(set) var labSources = [UInt32:Set<Int>]()
    @Published private(set) var labRPM = [UInt32:Double]()
    enum LabStop:Equatable {
        case voltage,timeout,adapter,disconnect,missing,overflow,terminator,mask,conflict,sources
    }
    struct LabResult {
        enum Outcome:String {
            case readings="Показания получены", protected="Защита сработала как ожидалось"
            case interrupted="Испытание прервано", unexpected="Неожиданный результат"
        }
        let scenario:Int
        let outcome:Outcome
        let reason:String
        let requests:Int
        let measurements:Int
        let seconds:Double
        let rpm:[UInt32:Double]
        var difference:Double? {
            guard let primary=rpm[0x7E8],let other=rpm[0x7E9] else{return nil}
            return abs(primary-other)
        }
        var summary:String {
            var lines=["NX Control · Test Lab · виртуальный адаптер",Reader.labNames[scenario],outcome.rawValue,reason,
                       String(format:"%.1f с · запросов %d · измерений %d",seconds,requests,measurements)]
            for source in rpm.keys.sorted() {
                if let value=rpm[source] {lines.append(String(format:"CAN %03X · %.0f об/мин",source,value))}
            }
            if let delta=difference {lines.append(String(format:"Разница %.0f об/мин",delta))}
            return lines.joined(separator:"\n")
        }
    }
    @Published private(set) var lastLab:LabResult?
    func clearLabReport(){lastLab=nil}
    private static let expectedStops:[Int:LabStop] = [
        2:.voltage,3:.timeout,4:.adapter,5:.disconnect,6:.missing,7:.overflow,
        8:.terminator,11:.mask,13:.conflict,14:.sources
    ]
    private var labMeasurements=0
    private func finishLab(_ message:String,_ cause:LabStop?) {
        let expected=Self.expectedStops[labScenario]
        let outcome:LabResult.Outcome
        if let cause=cause, cause==expected, labMeasurements==0 {
            outcome = .protected
        } else if message=="Отключено" && expected==nil && labMeasurements>0 {
            outcome = .readings
        } else if message=="Отключено" || message=="Отключено при сворачивании" {
            outcome = .interrupted
        } else {
            outcome = .unexpected
        }
        lastLab=LabResult(scenario:labScenario,outcome:outcome,reason:message,requests:labCount,
                          measurements:labMeasurements,seconds:ProcessInfo.processInfo.systemUptime-sessionStarted,rpm:labRPM)
    }
    private var labScenario=0
    private var labCount=0
    func startLab(_ scenario:Int){
        guard !active,Self.labNames.indices.contains(scenario) else{return}
        lastDirectEndpoint=nil;canRetryDirect=false
        begin(isLab:true);labScenario=scenario;labCount=0;labMeasurements=0;channel = .direct
        initialize()
    }
    private func labSend(_ q:String){
        labCount+=1
        let key=session
        var reply="OK"
        switch q {
        case "ATZ":reply="ELM327 v1.5"
        case "ATRV":reply=labScenario==2 ? "11.5V" : "13.8V"
        case "0100":reply=labScenario>=10 ? "41 00 18 18 00 01" : "41 00 18 18 00 00"
        case "0120":reply=labScenario==11 ? "41 20 80" : "41 20 80 00 00 01"
        case "0140":reply="41 40 80 00 00 00"
        case "ATDP":reply="AUTO, ISO 15765-4 (CAN 11/500)"
        case "ATDPN":reply="A6"
        case "03":reply="43 00"
        default:
            if q.hasPrefix("01") {
                if labScenario==3 {return}
                if labScenario==4 {reply="CAN ERROR"}
                else if labScenario==5 {stop("Test Lab: имитация разрыва",cause:.disconnect);return}
                else if labScenario==6 {reply="41 00 00 00 00 00"}
                else {reply="41 "+String(q.suffix(2))+(q=="010C" || q=="0110" ? " 1A F8" : " 50")}
            }
        }
        if (12...14).contains(labScenario) {
            if q=="0100" {reply="7E8 06 41 00 00 10 00 00\r7E9 06 41 00 00 18 00 00"}
            if q=="010C" {
                let other = labScenario==13 ? "7E8" : labScenario==14 ? "7EA" : "7E9"
                reply=other+" 04 41 0C 0C 80\r7E8 04 41 0C 1A F8"
            }
        }
        if labScenario==15 {
            if q=="0100" {reply="41 00 00 00 00 01"}
            if q=="0120" {reply="41 20 00 00 20 00"}
            if q=="0133" {reply="41 33 65"}
        }
        if labScenario==7 && q.hasPrefix("01") && q != "0100" {reply=String(repeating:"A",count:9000)}
        if labScenario==8 && q.hasPrefix("01") && q != "0100" {reply="41 0C 1A F8>"}
        let bytes=Data((reply+"\r>").utf8)
        DispatchQueue.main.asyncAfter(deadline:.now()+(labScenario==1 ? 1.2 : 0.05)){[weak self] in
            guard let self=self,self.lab,self.session==key else{return}
            if self.labScenario==9 && bytes.count>2 {
                let split=bytes.count/2
                self.accept(Data(bytes.prefix(split)))
                guard self.lab,self.session==key else{return}
                self.accept(Data(bytes.dropFirst(split)))
            } else {self.accept(bytes)}
        }
    }
    private var tcp:NWConnection?
    private var central:CBCentralManager?
    private var peripheral:CBPeripheral?
    private var tx:CBCharacteristic?
    private var rx:CBCharacteristic?
    private var timeout:DispatchWorkItem?
    private var timeoutToken=UUID()
    private var session=UUID()
    private var parser=Prompt()
    private var channel=ELMChannel.direct
    @Published var csvURL:URL?
    private var samples=[String]()
    private var pending="",setup=[String]()
    private var capabilities=Set<Int>()
    private var index=0,misses=0
    private var can=false,wantCodes=false
    private var bleServices=[CBService]()
    private var inspecting:CBService?
    private var bleNames=[UUID:String]()
    private var bleAuthorized=false
    private var bleStarted=false
    @Published private(set) var bleProfile:String?
    func bleTitle(_ device:CBPeripheral)->String {
        (bleNames[device.identifier] ?? "Без имени")+" · "+String(device.identifier.uuidString.suffix(4))
    }
    func stop(_ message:String="Отключено",cause:LabStop?=nil){
        if let finalReport=makeReport(ended:true){
            lastReport=finalReport
            if checking {checkReport=finalReport}
        }
        resetCheck()
        engineCodeDate=nil;hybridCodeDate=nil;batteryRequested=false;requestedGroups=[]
        if lab {finishLab(message,cause)}
        canRetryBLE=active && !lab && !demo && channel == .ble && lastBLEIdentifier != nil && (message=="BLE отключён" || cause == .timeout)
        retryBLETarget=nil
        canRetryDirect = active && !lab && !demo && channel == .direct && lastDirectEndpoint != nil && (message == "SafetyGuard: Wi-Fi недоступен" || message == "SafetyGuard: соединение прервано" || message == "SafetyGuard: соединение закрыто" || cause == .timeout)
        if !demo && !lab && active && trip.count > 0 {
            trip.codes=codes
            history=Array(([trip]+history).prefix(30))
            persist()
        }
        if active && !demo {record(lab ? "TEST LAB session stopped" : "Session stopped");saveJournal(force:true)}
        watchdog?.invalidate();watchdog=nil;sampleTimes=[:]
        decoding=false;adapterVoltage=nil
        if lab {samples=[];trip=Trip();csvURL=nil}
        lab=false;demo=false; traces=[:];labSources=[:];labRPM=[:]
        session=UUID();timeoutToken=UUID();timeout?.cancel();timeout=nil
        setup=[];can=false;capabilities=[]
        driveBuffer=nil;driveSamples=[:]
        moduleRequest=nil;moduleScan=nil;moduleReports=[:]
        identifiedModel=nil;ecuSources=[:];directCAN=false;initialMaskValid=false
        nxStep=nil;waitingForHybrid=false;hybridBusy=false;hybridSample=nil
        nxBuffer=NXBatteryScan();hybridStatus="";hybridCodes=""
        tcp?.cancel();tcp=nil
        if let c=central,c.state == .poweredOn {
            c.stopScan()
            if let p=peripheral {c.cancelPeripheralConnection(p)}
        }
        central?.delegate=nil;central=nil;peripheral?.delegate=nil;peripheral=nil
        bleServices=[];inspecting=nil;bleNames=[:];bleProfile=nil;bleAuthorized=false;bleStarted=false
        tx=nil;rx=nil;devices=[];data=[:];active=false;ready=false
        wantCodes=false;pending="";parser=Prompt();sensors=[];status=message
    }
    private var journalWasLab=false
    func begin(isLab:Bool=false){
        stop("Подключение…");trip=Trip();samples=[];csvURL=nil;active=true;log=[];codes="Нет запроса";index=0;misses=0
        if !journalWasLab && !diagnosticJournal.isEmpty {previousJournal=diagnosticJournal}
        lastLab=nil
        lab=isLab;journalWasLab=isLab
        adapterVersion="—";adapterProtocol="—";adapterVoltage=nil
        sessionProfile=vehicleProfile
        stability=StabilityEngine();blackBox=BlackBox();diagnosticJournal=[];lastJournalSave = -Double.infinity;record(isLab ? "TEST LAB session started" : "Session started")
        sessionStarted=ProcessInfo.processInfo.systemUptime;voltageChecked = -Double.infinity;sentAt=0
        watchdog=Timer.scheduledTimer(withTimeInterval:1,repeats:true){[weak self] _ in
            guard let self=self,self.active,!self.demo else{return}
            let now=ProcessInfo.processInfo.systemUptime
            if now-self.sessionStarted >= (self.firstConnectionOnly ? FirstConnectionGuard.sessionLimit : SafetyGuard.sessionLimit) {self.stop("SafetyGuard: лимит сессии");return}
            for id in Array(self.sampleTimes.keys) where now-(self.sampleTimes[id] ?? 0) >= SafetyGuard.sampleLifetime {
                self.data[id]=nil;self.traces[id]=nil;self.sampleTimes[id]=nil
            }
        }
        arm(40)
    }
    private func arm(_ seconds:Double){
        timeout?.cancel()
        let key=session
        timeoutToken=UUID();let token=timeoutToken
        let item=DispatchWorkItem{[weak self] in
            guard let self=self,self.session==key,self.timeoutToken==token else{return}
            self.stop("Время ожидания истекло. Проверь связь и зажигание.",cause:.timeout)
        }
        timeout=item;DispatchQueue.main.asyncAfter(deadline:.now()+seconds,execute:item)
    }
    private var lastBLEIdentifier:UUID?
    @Published private(set) var canRetryBLE=false
    private var retryBLETarget:UUID?
    func retryBLE(){
        guard !active,canRetryBLE,let id=lastBLEIdentifier else{return}
        scan(target:id)
    }
    private var lastDirectEndpoint:(String,String)?
    @Published private(set) var canRetryDirect=false
    func retryDirect(){
        guard !active,canRetryDirect,let endpoint=lastDirectEndpoint else{return}
        connect(host:endpoint.0,port:endpoint.1)
    }
    func connect(host:String,port:String,pin:String?=nil){
        guard !active else{return}
        guard pin == nil else {status="SAFE: Android-мост пока отключён";return}
        guard let (local,n)=ELMChannel.address(host,port),let ip=IPv4Address(local),
              let endpoint=NWEndpoint.Port(rawValue:n) else {status="Проверь локальный IPv4 и порт от 1 до 65535";return}
        if let pin=pin, pin.count != 8 || !pin.allSatisfy({$0.isNumber && $0.isASCII}) {
            status="Нужен код из 8 цифр с Android";return
        }
        begin()
        lastDirectEndpoint=pin==nil ? (local,String(n)) : nil
        canRetryDirect=false
        channel=pin==nil ? .direct : .relay
        status="Подключаюсь к "+local+" · "+String(n)
        let options=NWParameters.tcp
        options.requiredInterfaceType = .wifi
        let conn=NWConnection(host:.ipv4(ip),port:endpoint,using:options)
        tcp=conn
        conn.stateUpdateHandler={[weak self,weak conn] state in
            guard let self=self,let conn=conn,self.tcp===conn else{return}
            switch state {
            case .ready:
                self.listen(conn)
                if let pin=pin {self.send("NX1 "+pin)} else {self.initialize()}
            case .failed(let err):self.stop(err.localizedDescription)
            case .waiting: self.stop("SafetyGuard: Wi-Fi недоступен")
            case .cancelled: self.stop("SafetyGuard: соединение закрыто")
            default:break
            }
        }
        conn.start(queue:.main)
    }
    private func listen(_ conn:NWConnection){
        conn.receive(minimumIncompleteLength:1,maximumLength:4096){[weak self] bytes,_,done,error in
            guard let self=self,self.tcp===conn else{return}
            if done || error != nil {self.stop("SafetyGuard: соединение прервано");return}
            if let bytes=bytes{self.accept(bytes)}
            guard self.tcp===conn else{return}
            if done || error != nil {self.stop(self.channel == .relay ? "Проверь код моста и сеть" : "Связь прервана. Проверь питание ELM и Wi-Fi.");return}
            if self.tcp===conn {self.listen(conn)}
        }
    }
    func scan(target:UUID?=nil){
        guard !active else{return}
        lastDirectEndpoint=nil;canRetryDirect=false
        begin();retryBLETarget=target;lastBLEIdentifier=nil;canRetryBLE=false;channel = .ble;status="Поиск BLE · выбери только свой OBD"
        central=CBCentralManager(delegate:self,queue:.main)
    }
    func centralManagerDidUpdateState(_ c:CBCentralManager){
        guard c===central else{return}
        switch c.state {
        case .poweredOn:c.scanForPeripherals(withServices:nil)
        case .unknown: if peripheral != nil {stop("SafetyGuard: состояние BLE неизвестно")}
        case .resetting:stop("SafetyGuard: перезапуск Bluetooth")
        default:stop("Проверь Bluetooth и разрешения приложения")
        }
    }
    func centralManager(_ c:CBCentralManager,didDiscover p:CBPeripheral,advertisementData:[String:Any],rssi RSSI:NSNumber){
        guard c===central,peripheral==nil,devices.count<64,advertisementData[CBAdvertisementDataIsConnectable] as? Bool != false,!devices.contains(where:{$0.identifier==p.identifier}) else{return}
        if let target=retryBLETarget,target != p.identifier {return}
        let name=(advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? ""
        let advertised=(advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        let known=advertised.contains{BLEUART(rawValue:$0.uuidString) != nil}
        let signal=RSSI.intValue == 127 ? "" : " · "+RSSI.stringValue+" dBm"
        bleNames[p.identifier]=(name.isEmpty ? "Без имени" : String(name.prefix(40)))+signal
        if known {devices.insert(p,at:0)} else {devices.append(p)}
        if retryBLETarget==p.identifier {retryBLETarget=nil;pair(p)}
    }
    func pair(_ p:CBPeripheral){
        guard active,!demo,channel == .ble,peripheral == nil,central?.state == .poweredOn,devices.contains(where:{$0 === p}) else{return}
        lastBLEIdentifier=p.identifier
        central?.stopScan();peripheral=p;devices=[];status="Поиск сервиса ELM…";arm(20)
        p.delegate=self;central?.connect(p)
    }
    func centralManager(_ c:CBCentralManager,didConnect p:CBPeripheral){
        if c===central,p===peripheral{p.discoverServices(BLEUART.allCases.map{CBUUID(string:$0.rawValue)})}
    }
    func centralManager(_ c:CBCentralManager,didFailToConnect p:CBPeripheral,error:Error?){if c===central,p===peripheral{stop("Нет соединения BLE")}}
    func centralManager(_ c:CBCentralManager,didDisconnectPeripheral p:CBPeripheral,error:Error?){if c===central,p===peripheral{stop("BLE отключён")}}
    func peripheral(_ p:CBPeripheral,didDiscoverServices error:Error?){
        guard p===peripheral,inspecting==nil,tx==nil else{return}
        guard error==nil else{stop("Ошибка получения сервисов BLE");return}
        bleServices=(p.services ?? []).filter{BLEUART(rawValue:$0.uuid.uuidString) != nil}
        inspectNext(p)
    }
    private func inspectNext(_ p:CBPeripheral){
        guard !bleServices.isEmpty else{stop("Не найден канал FFE0, FFF0 или Nordic UART. Проверь тип адаптера.");return}
        let service=bleServices.removeFirst()
        inspecting=service
        p.discoverCharacteristics(nil,for:service)
    }
    func peripheral(_ p:CBPeripheral,didDiscoverCharacteristicsFor service:CBService,error:Error?){
        guard p===peripheral,service===inspecting else{return}
        inspecting=nil
        guard error==nil else{stop("Ошибка чтения характеристик BLE");return}
        let cs=service.characteristics ?? []
        let ports:[(String,Bool,Bool)]=cs.map{ ch in
            (ch.uuid.uuidString,ch.properties.contains(.write) || ch.properties.contains(.writeWithoutResponse),
             ch.properties.contains(.notify) || ch.properties.contains(.indicate))
        }
        guard let uart=BLEUART(rawValue:service.uuid.uuidString),let (w,r)=uart.match(ports)
        else{inspectNext(p);return}
        tx=cs[w];rx=cs[r];bleServices=[]
        bleProfile=bleTitle(p)+" · "+uart.title
        status="Канал BLE найден. Команды ещё не отправлены."
        record("BLE UART "+uart.title+" awaiting confirmation")
        arm(45)
    }
    func confirmBLE(){
        guard active,channel == .ble,!bleAuthorized,bleProfile != nil,
              let p=peripheral,p.state == .connected,let r=rx,tx != nil else{return}
        bleProfile=nil;bleAuthorized=true;status="Подписка на ответы BLE…";arm(8)
        p.setNotifyValue(true,for:r)
    }
    func peripheral(_ p:CBPeripheral,didUpdateNotificationStateFor ch:CBCharacteristic,error:Error?){
        guard p===peripheral,ch===rx else{return}
        guard bleAuthorized,error==nil,ch.isNotifying else{stop("Нет уведомлений BLE");return}
        guard !bleStarted else{return}
        bleStarted=true;initialize()
    }
    func peripheral(_ p:CBPeripheral,didModifyServices invalidatedServices:[CBService]){
        if p===peripheral {stop("Сервисы BLE изменились. Подключение закрыто.")}
    }
    func peripheral(_ p:CBPeripheral,didWriteValueFor ch:CBCharacteristic,error:Error?){
        if p===peripheral,error != nil{stop("Ошибка отправки BLE")}
    }
    func peripheral(_ p:CBPeripheral,didUpdateValueFor ch:CBCharacteristic,error:Error?){
        guard p===peripheral,ch===rx else{return}
        guard error==nil,let bytes=ch.value else {stop("SafetyGuard: ошибка BLE");return}
        accept(bytes)
    }
    @Published private(set) var identifiedModel:String?
    @Published private(set) var ecuSources=[UInt32:Set<Int>]()
    @Published private(set) var driveSamples=[NXDriveGroup:NXDriveSnapshot]()
    private var driveBuffer:NXDriveSnapshot?
    @Published private(set) var hybridSample:NXBatteryScan?
    @Published private(set) var hybridCodes=""
    @Published private(set) var hybridStatus=""
    @Published private(set) var hybridBusy=false
    private var waitingForHybrid=false
    private var nxStep:NXStep?
    private var nxBuffer=NXBatteryScan()
    private var replayExtended = false
    private var firstConnectionOnly:Bool { !lab && !replayExtended }
    private var directCAN=false
    private var initialMaskValid=false
    @Published private(set) var moduleReports=[NXModule:NXModuleScan]()
    @Published private(set) var moduleRequest:NXModule?
    private var moduleScan:NXModuleScan?
    private enum Check:Equatable {
        case codes,sensor(Int),battery,drive(NXDriveGroup),module(NXModule)
        var title:String {
            switch self {
            case .codes:return "Коды OBD-II"
            case .sensor(let id):return Sensor.all.first{$0.id==id}?.name ?? "Датчик OBD-II"
            case .battery:return "ВВБ и коды 7EA"
            case .drive(let group):return group.rawValue
            case .module(let target):return target.rawValue
            }
        }
    }
    private var plan=[Check]()
    private var currentCheck:Check?
    private var capturedSensors=[Int:String]()
    private var checkStart=Date()
    @Published private(set) var checking=false
    @Published private(set) var cancelling=false
    @Published private(set) var checkLabel=""
    @Published private(set) var completedChecks=0
    @Published private(set) var checkReport:DiagnosticReport?
    var checkCount:Int {plan.count}
    var canStartCheck:Bool {
        active && ready && !lab && !demo && !checking && !hybridBusy &&
        moduleRequest==nil && !wantCodes && pending != "03" && !sensors.isEmpty
    }
    var checkScope:String {
        if !canReadModule {return "Доступен только стандартный OBD-II. Для дополнительных ЭБУ нужен NX 300h, определённый по VIN при прямом подключении CAN 11/500."}
        if !canReadHybrid {return "OBD-II и дополнительные ЭБУ. Гибридный блок 7EA не обнаружен."}
        return "OBD-II, гибрид, ABS, SRS, кузов и TPMS. Дополнительные запросы экспериментальные."
    }
    func startCheck(){
        guard canStartCheck else{return}
        plan=[.codes]+sensors.map{Check.sensor($0.id)}
        if canReadHybrid {
            plan.append(.battery)
            plan+=NXDriveGroup.allCases.map{Check.drive($0)}
        }
        if canReadModule {plan+=NXModule.allCases.map{Check.module($0)}}
        capturedSensors=[:]
        completedChecks=0
        currentCheck=nil
        checkStart=Date()
        cancelling=false
        checkLabel="Подготовка"
        checking=true
        // The existing poll loop owns the transport, including any in-flight PID.
    }
    func cancelCheck(){
        guard checking else{return}
        cancelling=true
        checkLabel="Остановка после текущего этапа"
    }
    private func resetCheck(){
        checking=false
        cancelling=false
        currentCheck=nil
        plan=[]
        capturedSensors=[:]
        completedChecks=0
        checkLabel=""
    }
    private func finishCheck(){
        let result=makeReport(ended:cancelling)
        resetCheck()
        checkReport=result
    }
    // Called only at a normal poll boundary after restoring adapter addressing.
    private func advanceCheck(){
        if currentCheck != nil {
            completedChecks+=1
            currentCheck=nil
        }
        guard !cancelling,completedChecks<plan.count else {
            finishCheck()
            pollNext()
            return
        }
        let job=plan[completedChecks]
        currentCheck=job
        checkLabel=job.title
        switch job {
        case .codes:
            engineCodeDate=nil
            codes="Ожидание…"
            send("03")
        case .sensor(let id):
            guard let sensor=sensors.first(where:{$0.id==id}) else {
                stop("Изменился список датчиков");return
            }
            send(sensor.request)
        case .battery,.drive:
            guard canReadHybrid else {stop("Профиль гибрида недоступен");return}
            if case let .drive(group)=job {prepareDrive(group)} else {prepareBattery()}
            waitingForHybrid=false
            queueNX(.voltage)
        case .module(let target):
            guard canReadModule else {stop("Профиль ЭБУ недоступен");return}
            moduleReports[target]=nil
            moduleRequest=target
            moduleScan=NXModuleScan(target)
            send("ATRV")
        }
    }

    var canReadModule:Bool {
        active && ready && directCAN && !lab && !demo && channel != .relay &&
        identifiedModel != nil && !hybridBusy && moduleRequest==nil
    }
    func readModule(_ target:NXModule){
        guard !checking,canReadModule else{return}
        moduleReports[target]=nil
        moduleRequest=target
    }
    private func advanceModule(_ q:String,raw:String){
        guard var scan=moduleScan,scan.accept(q,raw:raw) else {
            stop("Нарушена последовательность опроса ЭБУ");return
        }
        if q=="ATRV" {
            guard SafetyGuard.safeVoltage(raw) else {stop("SafetyGuard: напряжение вне допустимого диапазона");return}
            adapterVoltage=SafetyGuard.voltage(raw)
            voltageChecked=ProcessInfo.processInfo.systemUptime
        }
        guard let next=scan.next else {
            moduleReports[scan.module]=scan
            moduleScan=nil
            moduleRequest=nil
            pollNext()
            return
        }
        moduleScan=scan
        let key=session
        DispatchQueue.main.asyncAfter(deadline:.now()+max(0.5,stability.delay(can:true))){[weak self] in
            guard let self=self,self.session==key,self.active,self.moduleScan?.next==next else{return}
            if !next.hasPrefix("AT") && ProcessInfo.processInfo.systemUptime-self.voltageChecked>=SafetyGuard.voltageInterval {
                self.stop("SafetyGuard: истёк срок проверки напряжения")
                return
            }
            self.send(next)
        }
    }

    var canReadHybrid:Bool {
        active && ready && directCAN && !lab && !demo && channel != .relay &&
        identifiedModel != nil && ecuSources[0x7EA] != nil && !hybridBusy && moduleRequest==nil
    }
    func readDrive(_ group:NXDriveGroup){
        guard !checking,canReadHybrid else{return}
        prepareDrive(group)
    }
    private func prepareDrive(_ group:NXDriveGroup){
        requestedGroups.insert(group)
        driveSamples[group]=nil
        driveBuffer=NXDriveSnapshot(group)
        hybridBusy=true
        waitingForHybrid=true
        hybridStatus="Ожидание · "+group.rawValue
    }
    func readHybrid(){
        guard !checking,canReadHybrid else{return}
        prepareBattery()
    }
    private func prepareBattery(){
        batteryRequested=true;hybridCodeDate=nil
        hybridSample=nil;hybridCodes=""
        nxBuffer=NXBatteryScan()
        hybridBusy=true
        waitingForHybrid=true
        hybridStatus="Ожидание опроса ВВБ…"
    }
    private func queueNX(_ step:NXStep){
        nxStep=step
        let key=session
        DispatchQueue.main.asyncAfter(deadline:.now()+max(0.5,stability.delay(can:true))){[weak self] in
            guard let self=self,self.session==key,self.active,self.nxStep==step else{return}
            let age=ProcessInfo.processInfo.systemUptime-self.voltageChecked
            if age>=SafetyGuard.voltageInterval && step != .voltage && step != .broadcast && step != .finish {
                self.stop("SafetyGuard: истёк срок проверки напряжения")
                return
            }
            self.send(step.rawValue)
        }
    }

    private func handleDrive(_ step:NXStep,raw:String){
        guard var scan=driveBuffer,let frames=ECUIdentity.transcript(raw,protocolNumber:6),
              scan.receive(step,frames:frames) else {
            hybridStatus="Нет подтверждённого ответа 7EA на "+step.rawValue+". Снимок отклонён."
            queueNX(.broadcast)
            return
        }
        driveBuffer=scan
        queueNX(scan.next ?? .broadcast)
    }

    private func handleNX(_ step:NXStep,raw:String){
        nxStep=nil
        switch step {
        case .voltage:
            guard SafetyGuard.safeVoltage(raw) else {stop("SafetyGuard: напряжение вне допустимого диапазона");return}
            adapterVoltage=SafetyGuard.voltage(raw)
            voltageChecked=ProcessInfo.processInfo.systemUptime
            queueNX(.headers)
        case .headers:queueNX(hybridBusy ? .target : .sources)
        case .sources:
            if let frames=ECUIdentity.transcript(raw,protocolNumber:6),
               frames.allSatisfy({(0x7E8...0x7EF).contains($0.source)}),
               let map=ECUIdentity.capabilityMap(frames,base:0) {
                ecuSources=map
                if let engine=map[0x7E8] {
                    initialMaskValid=true
                    capabilities=engine
                    sensors=Sensor.all.filter{engine.contains($0.id)}
                }
            }
            if ecuSources[0x7E8]?.contains(32)==true {queueNX(.second)}
            else {queueNX(.vin)}
        case .second,.third:
            let base=step == .second ? 32 : 64
            guard let frames=ECUIdentity.transcript(raw,protocolNumber:6),
                  let map=ECUIdentity.capabilityMap(frames,base:base),
                  let engine=map[0x7E8] else {stop("SafetyGuard: неверная маска PID");return}
            for (source,ids) in map where ecuSources[source]?.contains(base)==true {
                ecuSources[source]?.formUnion(ids)
            }
            capabilities.formUnion(engine)
            sensors=Sensor.all.filter{capabilities.contains($0.id)}
            if step == .second && engine.contains(64) {queueNX(.third)}
            else {queueNX(.vin)}
        case .vin:
            if let frames=ECUIdentity.transcript(raw,protocolNumber:6) {
                identifiedModel=NXIdentification.profile(frames)
            }
            queueNX(.finish)
        case .target:
            if let scan=driveBuffer,let first=scan.next {
                hybridStatus="Чтение · "+scan.group.rawValue
                queueNX(first)
                return
            }
            hybridStatus="Читаю сохранённые коды 7EA…"
            queueNX(.codes)
        case .codes:
            hybridCodeDate=Date()
            hybridCodes="Нет подтверждённого ответа"
            if let frames=ECUIdentity.transcript(raw,protocolNumber:6),frames.count==1,
               let frame=frames.first,frame.source==0x7EA,frame.payload.count>=2,
               frame.payload[0]==0x43,frame.payload.count==2+2*Int(frame.payload[1]) {
                let hex=frame.payload.map{String(format:"%02X",Int($0))}.joined(separator:" ")
                hybridCodes=OBD.faults(hex,can:true)
            }
            hybridStatus="Проверяю число блоков ВВБ…"
            queueNX(.layout)
        case .mg1,.mg2,.torque1,.torque2,.inv1,.inv2,.pump,.fan:
            handleDrive(step,raw:raw)
        case .layout,.blocks,.temperatures,.current,.charge:
            if driveBuffer != nil {
                handleDrive(step,raw:raw)
                return
            }
            guard let frames=ECUIdentity.transcript(raw,protocolNumber:6),
                  nxBuffer.receive(step,frames:frames) else {
                hybridStatus="Не подтверждён ответ 7EA на "+step.rawValue+". Замер отклонён."
                nxBuffer=NXBatteryScan()
                queueNX(.broadcast)
                return
            }
            hybridStatus="Получаю параметры ВВБ…"
            switch step {
            case .layout:queueNX(.blocks)
            case .blocks:queueNX(.temperatures)
            case .temperatures:queueNX(.current)
            case .current:queueNX(.charge)
            default:queueNX(.broadcast)
            }
        case .broadcast:queueNX(.finish)
        case .finish:
            if hybridBusy {
                if let scan=driveBuffer {
                    if scan.captured != nil && scan.next==nil {
                        driveSamples[scan.group]=scan
                        hybridStatus="Получен снимок · "+scan.group.rawValue
                    }
                    driveBuffer=nil
                } else if nxBuffer.complete {
                    hybridSample=nxBuffer
                    hybridStatus="Разовый замер · ЭБУ 7EA"
                }
                hybridBusy=false
                nxBuffer=NXBatteryScan()
                pollNext()
            } else {
                guard initialMaskValid else {stop("Не удалось определить датчики двигателя");return}
                if ecuSources[0x7E8]==nil && capabilities.contains(32){scheduleCapability("0120");return}
                startPolling()
            }
        }
    }

    private func initialize(){
        setup=Array(ELMChannel.start.dropFirst()) + ["ATDPN"]
        if firstConnectionOnly {
            setup=["ATE0","ATL0","ATH0","ATS1","ATRV","ATTP6","0100","ATDP","ATDPN"]
        } else { setup.insert("ATRV",at:setup.firstIndex(of:"0100") ?? 0) }
        status="Проверяю ELM327…";send(ELMChannel.start[0])
    }
    private func send(_ q:String){
        let allowed:Bool
        if let scan=moduleScan {
            allowed=directCAN && ready && !lab && channel != .relay && identifiedModel != nil &&
                !hybridBusy && nxStep==nil && moduleRequest==scan.module && scan.next==q
        } else if let step=nxStep {
            let authorized=hybridBusy && identifiedModel != nil && ecuSources[0x7EA] != nil
            allowed=directCAN && !lab && channel != .relay &&
                SafetyGuard.permitsNX(q,expected:step,hybrid:authorized)
        } else {
            allowed=SafetyGuard.permits(q,relay:channel == .relay) || (firstConnectionOnly && q=="ATTP6")
        }
        if firstConnectionOnly {
            let now=ProcessInfo.processInfo.systemUptime
            guard FirstConnectionGuard.permits(q), channel != .relay,
                  now-sessionStarted < FirstConnectionGuard.sessionLimit,
                  sentAt == 0 || now-sentAt >= FirstConnectionGuard.minimumInterval-0.01 else {
                stop("SAFE: команда или интервал заблокированы");return
            }
            if q.hasPrefix("0") {
                guard now-voltageChecked < SafetyGuard.voltageInterval else {stop("SAFE: требуется проверка напряжения");return}
            }
        }
        guard active, !demo, pending.isEmpty, allowed else {stop("SafetyGuard: запрос заблокирован");return}
        guard lab || tcp != nil || (peripheral?.state == .connected && tx != nil) else {stop("SafetyGuard: нет транспорта");return}
        if tcp == nil, let p=peripheral, let w=tx, !w.properties.contains(.write), !p.canSendWriteWithoutResponse {stop("SafetyGuard: BLE занят");return}
        pending=q.hasPrefix("NX1 ") ? "AUTH" : q
        sentAt=ProcessInfo.processInfo.systemUptime
        record("TX "+pending)
        arm(stability.timeout(command:pending,can:can))
        if lab {labSend(q);return}
        if let tcp=tcp{
            let key=session
            tcp.send(content:channel.encode(q),completion:.contentProcessed{[weak self] err in
                if let err=err,self?.session==key{self?.stop(err.localizedDescription)}
            })
        }else if let tx=tx {
            guard bleAuthorized,bleStarted,let p=peripheral,p.state == .connected,rx?.isNotifying==true else{stop("Канал BLE не подтверждён");return}
            let mode:CBCharacteristicWriteType=tx.properties.contains(.write) ? .withResponse : .withoutResponse
            let bytes=channel.encode(q)
            guard bytes.count<=p.maximumWriteValueLength(for:mode),mode == .withResponse || p.canSendWriteWithoutResponse else{stop("Канал BLE занят или пакет слишком длинный");return}
            p.writeValue(bytes,for:tx,type:mode)
        }
    }
    private let diagnosticQueue=DispatchQueue(label:"NX.DiagnosticDecode",qos:.userInitiated)
    private var decoding=false
    private func accept(_ bytes:Data){
        guard !pending.isEmpty,!decoding else {stop("SafetyGuard: неожиданный ответ");return}
        let raw:String
        do {
            guard let reply=try parser.feed(bytes) else{return}
            raw=reply
        } catch {stop("Ошибка формата ответа ELM. Переподключись.",cause:(error as? Prompt.Fault) == .oversized ? .overflow : .terminator);return}
        let q=pending
        guard !q.isEmpty else{return}
        decoding=true
        let key=session, elapsed=ProcessInfo.processInfo.systemUptime-sentAt
        let sensor=sensors.first(where:{$0.request==q}), isCAN=can
        let addressedLab = lab && (12...14).contains(labScenario) && q.hasPrefix("01")
        diagnosticQueue.async {[weak self] in
            let valid=q=="AUTH" ? raw=="OK" : SafetyGuard.validReply(q,raw)
            // Only these virtual fixtures include 11-bit CAN headers.
            let frames = addressedLab && valid ? ECUIdentity.transcript(raw,protocolNumber:6) : nil
            let sources = q=="0100" ? frames.flatMap{ECUIdentity.capabilityMap($0,base:0)} : nil
            let rpm = frames.flatMap{ packets in sensor.flatMap{ECUIdentity.measurements(packets,sensor:$0)} }
            let value = addressedLab ? rpm?[0x7E8] : (valid ? sensor?.decode(raw) : nil)
            let base=["0100":0,"0120":32,"0140":64][q]
            let mask = addressedLab ? sources?[0x7E8] : (valid ? base.flatMap{OBD.pids(raw,base:$0)} : nil)
            let faults=valid && q=="03" ? OBD.faults(raw,can:isCAN) : nil
            DispatchQueue.main.async {[weak self] in
                guard let self=self,self.session==key,self.pending==q,self.decoding else{return}
                self.decoding=false
                if addressedLab && valid {
                    if q=="0100" {
                        guard let sources=sources,mask != nil else {self.stop("Test Lab: нет маски 7E8");return}
                        self.labSources=sources
                    } else {
                        guard let rpm=rpm, value != nil else {self.stop("Test Lab: конфликт или ошибка данных ЭБУ",cause:.conflict);return}
                        let expected=Set(self.labSources.filter{$0.value.contains(12)}.keys)
                        guard Set(rpm.keys)==expected else {self.stop("Test Lab: изменился состав ЭБУ",cause:.sources);return}
                        self.labRPM=rpm
                    }
                }
                self.finishReply(q,raw:raw,elapsed:elapsed,valid:valid,value:value,mask:mask,faults:faults)
            }
        }
    }
    private func finishReply(_ q:String,raw:String,elapsed:Double,valid:Bool,value:Double?,mask:Set<Int>?,faults:String?){
        timeoutToken=UUID();timeout?.cancel();pending=""
        if q=="AUTH" {if raw=="OK"{initialize()}else{stop("Код не принят")};return}
        record("RX "+q+" "+String(format:"%.3fs",elapsed)+" valid="+String(valid))
        stability.observe(seconds:elapsed,valid:valid)
        guard valid else {stop("SafetyGuard: ошибка ответа адаптера",cause:.adapter);return}
        if moduleScan != nil {advanceModule(q,raw:raw);return}
        if let step=nxStep {
            guard step.rawValue==q else {stop("Несогласованный ответ ЭБУ");return}
            handleNX(step,raw:raw)
            return
        }
        log=Array((log+[q+" → "+String(raw.prefix(240))]).suffix(60))
        if q=="ATZ" {adapterVersion=String(raw.prefix(80))}
        if q=="ATDP" {adapterProtocol=String(raw.prefix(100))}
        if q=="ATRV" {
            adapterVoltage=SafetyGuard.voltage(raw)
            guard SafetyGuard.safeVoltage(raw) else {stop("SafetyGuard: напряжение вне допустимого диапазона",cause:.voltage);return}
            voltageChecked=ProcessInfo.processInfo.systemUptime
        }
        if q=="ATTP0" || q=="ATTP6" {status="Ищу ЭБУ двигателя…"}
        if q=="0100" {
            if let mask=mask {
                initialMaskValid=true
                capabilities=mask
                sensors=Sensor.all.filter{mask.contains($0.id)}
            } else if lab || channel == .relay || OBD.frames(raw).count<2 {
                stop("ЭБУ не ответил на 0100");return
            }
        }
        if !setup.isEmpty {
            let next=setup.removeFirst(), key=session
            DispatchQueue.main.asyncAfter(deadline:.now()+(firstConnectionOnly ? 1.0 : 0.5)){[weak self] in
                guard let self=self,self.session==key else{return}
                self.send(next)
            }
            return
        }
        if q=="ATDPN" {
            guard let n=SafetyGuard.protocolNumber(raw) else {stop("SafetyGuard: неизвестный протокол");return}
            guard SafetyGuard.protocolMatches(adapterProtocol,number:n) else {stop("SafetyGuard: противоречивый протокол адаптера");return};guard lab || sessionProfile.accepts(protocolNumber:n) else {stop("Протокол не соответствует профилю автомобиля");return}
            record("Protocol "+String(n))
            can=n>=6
            if firstConnectionOnly && n != 6 {stop("SAFE: требуется CAN 11/500");return}
            directCAN=n==6 && !lab && !firstConnectionOnly && channel != .relay
            if directCAN {
                status="Определяю автомобиль и ЭБУ…"
                queueNX(.voltage)
                return
            }
            guard initialMaskValid else {stop("Неоднозначный ответ на 0100");return}
            if capabilities.contains(32){scheduleCapability("0120");return}
        }
        else if q=="0120" || q=="0140" {
            guard let mask=mask else {stop("SafetyGuard: неверная маска PID",cause:.mask);return}
            capabilities.formUnion(mask)
            sensors=Sensor.all.filter{capabilities.contains($0.id)}
            if q=="0120" && mask.contains(64){scheduleCapability("0140");return}
        }
        else if q=="03" {engineCodeDate=Date();codes=faults ?? "Нет корректного ответа 03"}
        else if let s=sensors.first(where:{$0.request==q}){
            let v=value
            if let v=v {
                if checking,currentCheck == .sensor(s.id) {
                    let stamp=Date().formatted(date:.omitted,time:.standard)
                    capturedSensors[s.id]=stamp+" · "+s.name+" · "+String(format:"%.2f",v)+" "+s.unit
                }
                if lab {labMeasurements+=1}
                sampleTimes[s.id]=ProcessInfo.processInfo.systemUptime
                trip.add(s.id,v,at:Date());trace(s.id,v)
                let ts=Int(Date().timeIntervalSince1970*1000)
                let line=Sensor.all.map{$0.id==s.id ? String(v) : ""}.joined(separator:";")
                samples.append(String(ts)+";"+line)
                if samples.count>10000 {samples.removeFirst(500)}
            }
            if v==nil {stability.observe(seconds:elapsed,valid:false);sampleTimes[s.id]=nil;traces[s.id]=nil}
            data[s.id]=v;misses=v==nil ? misses+1 : 0
            if misses>=3{stop("Нет данных от ЭБУ",cause:.missing);return}
        }
        startPolling()
    }
    private func startPolling(){
        if !ready {
            guard !sensors.isEmpty else {stop("Не найдены поддерживаемые датчики");return}
            status=(lab ? "TEST LAB · " : firstConnectionOnly ? "SAFE · Только чтение · " : "На связи · ")+(can ? "CAN" : "K-Line")
            ready=true
        }
        pollNext()
    }
    private func pollNext(){
        let key=session
        DispatchQueue.main.asyncAfter(deadline:.now()+max(firstConnectionOnly ? 1.0 : 0.0,stability.delay(can:can))){[weak self] in
            guard let self=self,self.session==key,self.ready else{return}
            let now=ProcessInfo.processInfo.systemUptime
            if now-self.sessionStarted >= SafetyGuard.sessionLimit {self.stop("SafetyGuard: лимит сессии");return}
            if self.checking && self.cancelling {self.advanceCheck();return}
            if now-self.voltageChecked >= SafetyGuard.voltageInterval {self.send("ATRV");return}
            if self.checking {self.advanceCheck();return}
            if let target=self.moduleRequest {
                self.moduleScan=NXModuleScan(target)
                self.send("ATRV")
                return
            }
            if self.waitingForHybrid {
                self.waitingForHybrid=false
                self.queueNX(.voltage)
                return
            }
            if self.wantCodes {self.wantCodes=false;self.send("03");return}
            self.send(self.sensors[self.index % self.sensors.count].request);self.index+=1
        }
    }
    private func scheduleCapability(_ q:String){
        status="Ищу датчики · "+q
        let key=session
        DispatchQueue.main.asyncAfter(deadline:.now()+(firstConnectionOnly ? 1.0 : 0.5)){[weak self] in
            guard let self=self,self.session==key,self.active else{return}
            self.send(q)
        }
    }
    var canExport:Bool { !samples.isEmpty && !demo && !lab }
    func export(){
        guard canExport else {status="Нет реальных измерений для экспорта";return}
        let header="Time_ms;"+Sensor.all.map{$0.name+" ("+$0.unit+")"}.joined(separator:";")
        let csv="\u{FEFF}"+header+"\n"+samples.joined(separator:"\n")+"\n"
        guard csv.utf8.count<=4194304 else {status="Превышен размер экспорта";return}
        let url=FileManager.default.temporaryDirectory.appendingPathComponent("NX-"+String(Int(Date().timeIntervalSince1970))+".csv")
        do {try csv.write(to:url,atomically:true,encoding:.utf8);csvURL=url}
        catch {status="Не удалось создать CSV"}
    }
    func faults(){guard ready,!checking else{return};engineCodeDate=nil;codes="Ожидание…";wantCodes=true}
}

struct DiagnosticReport:Identifiable {
    enum State:String {
        case received="Получено",partial="Частично",missing="Нет подтверждения"
        case skipped="Не запрашивалось",waiting="В процессе",interrupted="Прервано"
    }
    struct Item:Identifiable {
        let title:String
        let state:State
        let body:String
        var id:String {title}
        init(_ title:String,_ state:State,_ body:String=""){
            self.title=title;self.state=state;self.body=body
        }
    }
    let id=UUID()
    let date:Date
    let model:String
    let context:String
    let items:[Item]
    var coverage:String {
        "Полные ответы · \(items.filter{$0.state == .received}.count) из \(items.count)"
    }
    static let disclaimer="Снимок сеанса. Показания получены в разное время. Расшифровки дополнительных ЭБУ экспериментальные. Отсутствие кодов не подтверждает исправность автомобиля."
    var text:String {
        var lines=["NX CONTROL · "+model,date.formatted(date:.abbreviated,time:.standard),coverage,context]
        for item in items {
            lines.append("\n"+item.title+" · "+item.state.rawValue)
            if !item.body.isEmpty {lines.append(item.body)}
        }
        lines.append("\n"+Self.disclaimer)
        return lines.joined(separator:"\n")
    }
}

extension Reader {
    func makeReport(ended:Bool=false)->DiagnosticReport? {
        guard active,ready,!demo,!lab else{return nil}
        let now=Date()
        let pendingState:DiagnosticReport.State=ended ? .interrupted : .waiting
        let addresses=ecuSources.keys.sorted().map{String(format:"%03X",$0)}.joined(separator:", ")
        var context=["Начало · "+trip.start.formatted(date:.abbreviated,time:.standard),
                     "Протокол · "+adapterProtocol,"Измерений за сеанс · "+String(trip.count)]
        if !addresses.isEmpty {context.append("Ответили на 0100 · "+addresses)}
        if let voltage=adapterVoltage {context.append(String(format:"Питание адаптера · %.2f В",voltage))}
        let started=plan.prefix(completedChecks+(currentCheck == nil ? 0 : 1))
        func included(_ job:Check)->Bool {!checking || started.contains(job)}
        if checking {
            context=["Протокол · "+adapterProtocol]
            if !addresses.isEmpty {context.append("При подключении ответили на 0100 · "+addresses)}
            if let voltage=adapterVoltage {context.append(String(format:"Питание адаптера · %.2f В",voltage))}
            let name=ended ? "Комплексная проверка прервана" : "Комплексная проверка завершена"
            context.insert(name+" · старт "+checkStart.formatted(date:.omitted,time:.standard),at:0)
            if !plan.contains(.battery) {context.append("Опрос гибрида недоступен для этого подключения.")}
            if !plan.contains(.module(.abs)) {context.append("Дополнительные ЭБУ недоступны для этого подключения.")}
        }
        var items=[DiagnosticReport.Item]()
        let uptime=ProcessInfo.processInfo.systemUptime
        let values=sensors.compactMap{sensor -> String? in
            if checking {return capturedSensors[sensor.id]}
            guard let v=data[sensor.id],let t=sampleTimes[sensor.id],uptime-t<SafetyGuard.sampleLifetime else{return nil}
            return sensor.name+" · "+String(format:"%.2f",v)+" "+sensor.unit
        }
        var sensorState:DiagnosticReport.State=values.isEmpty ? .missing : (values.count==sensors.count ? .received : .partial)
        if checking && values.isEmpty {
            if !sensors.contains(where:{included(.sensor($0.id))}) {sensorState = .skipped}
            else if ended && completedChecks<sensors.count+1 {sensorState = .interrupted}
        }
        items.append(.init("Датчики OBD-II",sensorState,values.joined(separator:"\n")))
        func addCodes(_ title:String,_ value:String,_ date:Date?,_ pending:Bool){
            guard let stamp=date else {
                items.append(.init(title,pending ? pendingState : .skipped))
                return
            }
            let valid=value=="Сохранённых кодов нет" || value.range(of:"^[PCBU][0-3][0-9A-F]{3}(, [PCBU][0-3][0-9A-F]{3})*$",options:.regularExpression) != nil
            let lines=value.components(separatedBy:", ").map{code in
                Glossary.entries[code].map{code+" · "+$0} ?? code
            }
            items.append(.init(title,valid ? .received : .missing,stamp.formatted(date:.omitted,time:.standard)+"\n"+lines.joined(separator:"\n")))
        }
        addCodes("Коды OBD-II · 03",codes,included(.codes) ? engineCodeDate : nil,wantCodes || pending=="03")
        addCodes("Коды гибрида · 7EA",hybridCodes,included(.battery) ? hybridCodeDate : nil,included(.battery) && batteryRequested && hybridBusy && driveBuffer==nil)
        if !included(.battery) {items.append(.init("Тяговая батарея",.skipped))}
        else if let sample=hybridSample {
            items.append(.init("Тяговая батарея",.received,sample.summary))
        } else {
            let state:DiagnosticReport.State=batteryRequested ? (hybridBusy && driveBuffer==nil ? pendingState : .missing) : .skipped
            items.append(.init("Тяговая батарея",state))
        }
        for group in NXDriveGroup.allCases {
            if !included(.drive(group)) {items.append(.init(group.rawValue,.skipped));continue}
            if let scan=driveSamples[group],let time=scan.captured {
                var rows=scan.fields.map{$0.name+" · "+$0.value}
                rows.append("Экспериментальная расшифровка; требуется сверка с Techstream.")
                if group == .motors {rows.append("Момент MG1/MG2: формула не подтверждена; не использовать для оценки исправности.")}
                if group == .cooling {rows.append("Температурные каналы не подтверждены; ступень вентилятора не является измерением оборотов.")}
                items.append(.init(group.rawValue,.received,([time.formatted(date:.omitted,time:.standard)]+rows).joined(separator:"\n")))
            } else {
                let state:DiagnosticReport.State=driveBuffer?.group==group ? pendingState : (requestedGroups.contains(group) ? .missing : .skipped)
                items.append(.init(group.rawValue,state))
            }
        }
        for target in NXModule.allCases {
            if !included(.module(target)) {items.append(.init(target.rawValue,.skipped));continue}
            if let scan=moduleReports[target],let time=scan.captured {
                let state:DiagnosticReport.State=scan.decodedCount==0 ? .missing : (scan.decodedCount==scan.requestCount ? .received : .partial)
                var lines=[time.formatted(date:.omitted,time:.standard)]+scan.details
                if target == .tpms {lines.append("Положение датчиков неизвестно. Проверь давление манометром.")}
                items.append(.init(target.rawValue,state,lines.joined(separator:"\n")))
            } else {items.append(.init(target.rawValue,moduleRequest==target ? pendingState : .skipped))}
        }
        return DiagnosticReport(date:now,model:identifiedModel ?? "Модель не определена",context:context.joined(separator:"\n"),items:items)
    }
}
