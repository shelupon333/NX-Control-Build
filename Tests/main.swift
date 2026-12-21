import Foundation
func read(_ pid:Int,_ s:String)->Double?{Sensor.all.first{$0.id==pid}!.decode(s)}
precondition(read(12,"010C\r41 0C 1A F8\r>")==1726)
precondition(read(13,"410D4C")==76)
precondition(read(5,"41 05 7B")==83)
precondition(read(4,"4104FF")==100)
precondition(read(7,"41 07 70") == -12.5)
precondition(read(16,"41100190")==4)
precondition(read(12,"410C01")==nil)
precondition(read(5,"NO DATA")==nil)
precondition(OBD.pids("SEARCHING...\r41 00 00 18 00 01") == [12,13,32])
precondition(OBD.pids("NO DATA")==nil)
precondition(OBD.faults("43 01 71 03 00 00 00",can:false)=="P0171, P0300")
precondition(OBD.faults("00A\r0: 43 04 01 71 03 00\r1: C2 30 04 20",can:true)=="Нет корректного ответа 03")
precondition(OBD.faults("4300",can:true)=="Сохранённых кодов нет")
precondition(OBD.faults("NO DATA",can:true)=="Нет корректного ответа 03")
print("14 checks passed")
precondition(ELMChannel.address("192.168.0.10","35000")?.1 == 35000)
precondition(ELMChannel.address("192.168.0.10","0")==nil)
precondition(ELMChannel.address("192.168.0.10","65536")==nil)
precondition(ELMChannel.address("8.8.8.8","35000")==nil)
precondition(ELMChannel.address("10.0.0.256","35000")==nil)
precondition(ELMChannel.relay.encode("ATZ")==Data("ATZ\n".utf8))
precondition(ELMChannel.direct.encode("ATZ")==Data("ATZ\r".utf8))
precondition(ELMChannel.ble.encode("010C")==Data("010C\r".utf8))
var prompt=Prompt()
let part=try prompt.feed(Data("41 0C 1".utf8))
precondition(part==nil)
let end=try prompt.feed(Data("A F8\r>\r".utf8))
precondition(end=="41 0C 1A F8")
do { _=try prompt.feed(Data(repeating:1,count:8192)); fatalError() } catch Prompt.Fault.oversized {}
print("11 additional checks passed")

var drive = Trip()
drive.add(13,36,at:drive.start)
drive.add(13,36,at:drive.start.addingTimeInterval(2))
drive.add(13,90,at:drive.start.addingTimeInterval(25))
precondition(abs(drive.distance - 0.02)<0.0001 && drive.maxSpeed == 90)
let saved = try JSONEncoder().encode(drive)
let decoded = try JSONDecoder().decode(Trip.self,from:saved)
precondition(decoded.count == 3)
for mode in 0...2 {
    let demo = DriveDemo(5,mode:mode)
    precondition(demo.blocks.count == 17 && demo.values[13]! > 0)
    precondition((demo.values[12]! > 0) == (mode == 1))
}
print("NX 0.3 trip and demo checks passed")


// Safety regression: exact allowlist, no command injection or writes.
for q in ELMChannel.start + Sensor.all.map({ $0.request }) + ["03"] {
    precondition(SafetyGuard.permits(q))
}
for q in ["", "04", "08", "2E123400", "310100", "1003", "2701", "ATSH7E0", "ATMA", "010C\r04", "010C\n04", "010C ", "010c", "NX1 12345678"] {
    precondition(!SafetyGuard.permits(q))
}
precondition(SafetyGuard.permits("NX1 12345678", relay: true))
precondition(!SafetyGuard.permits("NX1 1234567\r", relay: true))
precondition(SafetyGuard.validReply("ATE0", "ATE0\rOK"))
precondition(!SafetyGuard.validReply("ATE0", "NO DATA"))
precondition(!SafetyGuard.validReply("010C", "CAN ERROR\r41 0C 00 00"))
precondition(!SafetyGuard.validReply("ATDP", "AUTO, Unknown"))
precondition(SafetyGuard.validReply("ATDP", "AUTO, ISO 9141-2"))
print("SafetyGuard regression OK")

precondition(read(12,"410C1AF8\r410C0000")==nil)
precondition(read(12,"410C1AF8\rCAN ERROR")==nil)
precondition(OBD.frames("0: 4301\r2: 0171").isEmpty)
precondition(OBD.frames("0: 4301\r0: 0171").isEmpty)
precondition(OBD.pids("410000180001\r410000000000")==nil)

precondition(SafetyGuard.permits("ATRV"))
precondition(SafetyGuard.voltage("ATRV\r12.6V")==12.6)
precondition(SafetyGuard.safeVoltage("14.2V"))
precondition(!SafetyGuard.safeVoltage("11.9V"))
precondition(!SafetyGuard.safeVoltage("15.6V"))
precondition(!SafetyGuard.safeVoltage("NaNV"))
precondition(!SafetyGuard.safeVoltage("12.6V\r13.0V"))
precondition(!SafetyGuard.validReply("ATRV","BUS ERROR\r12.6V"))
precondition(!SafetyGuard.permits("ATRV\r04"))
print("Voltage safety checks passed")

for n in 3...9 { precondition(SafetyGuard.protocolNumber("A"+String(n)) == n) }
for raw in ["0","A0","1","2","AA","AB","AC","A6\rA3","UNKNOWN"] { precondition(SafetyGuard.protocolNumber(raw)==nil) }
precondition(SafetyGuard.permits("ATDPN"))
precondition(!SafetyGuard.permits("ATDPN\r04"))


// Deterministic fuzzing, independent expected command policy.
var seed: UInt64 = 0x4C45585553
func randomByte() -> UInt8 {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return UInt8(truncatingIfNeeded: seed >> 32)
}
let allowed = Set(["ATZ","ATE0","ATL0","ATH0","ATS1","ATTP0","ATDP","ATDPN","ATRV","0100","010C","010D","0105","0104","010F","0110","0111","0106","0107","0108","0109","010A","010B","010E","011F","0120","0140","0133","0142","0143","0149","015C","015E","03"])
for i in 0..<100000 {
    let q = i % 2 == 0 ? String(decoding:(0..<Int(randomByte()%32)).map{_ in randomByte()},as:UTF8.self) : "010C" + String(UnicodeScalar(randomByte())) + "04"
    precondition(SafetyGuard.permits(q) == allowed.contains(q))
}
for _ in 0..<100000 {
    let raw = String(decoding:(0..<Int(randomByte()%96)).map{_ in randomByte()},as:UTF8.self)
    _ = OBD.frames(raw)
    _ = OBD.pids(raw)
    _ = OBD.faults(raw,can:true)
    _ = SafetyGuard.voltage(raw)
    precondition(!SafetyGuard.validReply("010C","BUS ERROR\r"+raw))
}
for _ in 0..<1000 {
    var p = Prompt()
    let partial = try p.feed(Data("41 0C".utf8))
    precondition(partial == nil)
    // New transport session must discard partial old response.
    p = Prompt()
    let fresh = try p.feed(Data("41 05 7B\r>".utf8))
    precondition(fresh == "41 05 7B")
}
print("Safety fuzz: 100000 commands, 100000 responses, 1000 parser resets")


var stability = StabilityEngine()
precondition(stability.delay(can:true)==0.25)
precondition(stability.delay(can:false)==0.5)
for _ in 0..<1000 {
    stability.observe(seconds:2,valid:false)
    precondition((0.5...5).contains(stability.delay(can:false)))
    precondition((5...10).contains(stability.timeout(command:"010C",can:false)))
}
precondition(stability.penalty==2)
for _ in 0..<1000 { stability.observe(seconds:0.01,valid:true) }
precondition(stability.delay(can:true)==0.25)
precondition(stability.timeout(command:"0100",can:true)==30)
stability.observe(seconds:Double.nan,valid:false)
precondition(stability.delay(can:true).isFinite)
var journal=BlackBox()
for i in 0..<10000 {journal.record("event "+String(i),uptime:Double(i))}
precondition(journal.entries.count==500)
journal.record("NX1 12345678",uptime:10001)
precondition(!journal.entries.last!.contains("12345678"))
print("Stability and bounded journal tests passed")

precondition(read(12,"410C1AF800")==nil)
precondition(read(5,"41057B00")==nil)
precondition(read(12,"410C1AF8\r41057B")==nil)
precondition(read(12,"410C1AF8\r410C1AF8")==1726)
precondition(OBD.pids("410000180001\r41057B")==nil)
for raw in [">","OK>>","OK>41 05 7B>","OK>\u{0000}"] {
    var p=Prompt()
    do { _=try p.feed(Data(raw.utf8)); fatalError("Ambiguous prompt accepted") }
    catch Prompt.Fault.unexpected {}
}
print("Strict response validation tests passed")

let engineFrame=ECUIdentity.canSingle("7E8 04 41 0C 1A F8 00 00 00",extended:false)!
let otherFrame=ECUIdentity.canSingle("7E9 04 41 0C 1A F8",extended:false)!
precondition(engineFrame.source==0x7E8 && engineFrame.payload==[0x41,0x0C,0x1A,0xF8])
precondition(ECUIdentity.unique([engineFrame,otherFrame],pid:12)==nil)
precondition(ECUIdentity.unique([engineFrame,otherFrame],pid:12,source:0x7E8)==engineFrame)
precondition(ECUIdentity.unique([engineFrame],pid:5)==nil)
precondition(ECUIdentity.canSingle("18DAF110 03 41 05 7B",extended:true)?.source==0x18DAF110)
for raw in ["800 03 41 05 7B","7E8 04 41 05 7B","7E8 10 08 43 03","7E8 21 00 00","7E8 00 41","7E8 03 41 05 ZZ"] {
    precondition(ECUIdentity.canSingle(raw,extended:false)==nil)
}
precondition(ECUIdentity.iso9141("48 6B 10 41 05 7B 84")?.source==0x10)
precondition(ECUIdentity.iso9141("48 6B 10 41 05 7B 85")==nil)
print("Offline ECU identity tests passed")

let multiLines=["7E8 10 09 43 03 01 71 03 00","7E8 21 04 20 00 00 00 00 00"]
precondition(ECUIdentity.canMulti(multiLines,extended:false)?.payload == [0x43,3,1,0x71,3,0,4,0x20,0])
precondition(ECUIdentity.canMulti([multiLines[0],"7E9 21 04 20 00"],extended:false)==nil)
precondition(ECUIdentity.canMulti([multiLines[0],"7E8 22 04 20 00"],extended:false)==nil)
precondition(ECUIdentity.canMulti([multiLines[0],"7E8 21 04"],extended:false)==nil)
precondition(ECUIdentity.canMulti(multiLines+[multiLines[1]],extended:false)==nil)
precondition(VehicleProfile.nx300h.accepts(protocolNumber:6))
precondition(!VehicleProfile.nx300h.accepts(protocolNumber:3))
precondition(VehicleProfile.rx300.accepts(protocolNumber:3))
precondition(!VehicleProfile.rx300.accepts(protocolNumber:6))
print("ISO-TP and vehicle profile tests passed")

precondition(read(10,"41 0A 64")==300)
precondition(read(11,"41 0B 64")==100)
precondition(read(14,"41 0E 90")==8)
precondition(read(31,"41 1F 01 2C")==300)
precondition(read(31,"41 1F 01")==nil)
for command in ["010A","010B","010E","011F"] {precondition(SafetyGuard.permits(command))}

for (n,rate) in [(6,"11/500"),(7,"29/500"),(8,"11/250"),(9,"29/250")] {
    for candidate in 3...9 {precondition(SafetyGuard.protocolMatches("AUTO, ISO 15765-4 (CAN "+rate+")",number:candidate)==(n==candidate))}
}
precondition(SafetyGuard.protocolMatches("ISO 9141-2",number:3))
precondition(!SafetyGuard.protocolMatches("ISO 9141-2",number:6))
precondition(SafetyGuard.protocolMatches("ISO 14230-4 (KWP FAST)",number:5))

precondition(OBD.pids("41 20 80 00 00 01",base:32)==Set([33,64]))
precondition(OBD.pids("41 40 80 00 00 01",base:64)==Set([65,96]))
precondition(OBD.pids("41 00 80 00 00 01",base:32)==nil)
precondition(OBD.pids("41 20 80 00 00",base:32)==nil)
precondition(OBD.pids("41 20 80 00 00 01\r41 20 00 00 00 01",base:32)==nil)
precondition(OBD.pids("41 60 80 00 00 01",base:96)==nil)
precondition(SafetyGuard.permits("0120") && SafetyGuard.permits("0140"))

for (pid,raw,expected) in [(51,"41 33 65",101.0),(66,"41 42 36 B0",14.0),(67,"41 43 01 FE",200.0),(73,"41 49 FF",100.0),(92,"41 5C 82",90.0),(94,"41 5E 00 C8",10.0)] {
    let sensor=Sensor.all.first{$0.id==pid}!
    precondition(sensor.decode(raw)==expected)
    precondition(sensor.decode(raw+" 00")==nil)
    precondition(SafetyGuard.permits(sensor.request))
}

let identityRPM=Sensor.all.first{$0.id==12}!
let identityA=ECUFrame(source:0x7E8,payload:[0x41,0x0C,0x1A,0xF8])
let identityB=ECUFrame(source:0x7E9,payload:[0x41,0x0C,0,0])
precondition(ECUIdentity.measurements([identityA,identityB],sensor:identityRPM)==[0x7E8:1726,0x7E9:0])
precondition(ECUIdentity.measurements([identityA,identityA],sensor:identityRPM)==[0x7E8:1726])
precondition(ECUIdentity.measurements([identityA,ECUFrame(source:0x7E8,payload:identityB.payload)],sensor:identityRPM)==nil)
precondition(ECUIdentity.measurements([identityA,ECUFrame(source:0x7E9,payload:[0x41,0x0C])],sensor:identityRPM)==nil)
let identityMaskA=ECUFrame(source:0x7E8,payload:[0x41,0x20,0,0,0x20,1])
let identityMaskB=ECUFrame(source:0x7E9,payload:[0x41,0x20,0x80,0,0,0])
precondition(ECUIdentity.capabilityMap([identityMaskA,identityMaskB],base:32)==[0x7E8:Set([51,64]),0x7E9:Set([33])])
precondition(ECUIdentity.capabilityMap([identityMaskA],base:64)==nil)
precondition(ECUIdentity.capabilityMap([identityMaskA,ECUFrame(source:0x7E8,payload:identityMaskB.payload)],base:32)==nil)

let transcriptCAN="7E8 04 41 0C 1A F8\r7E9 04 41 0C 00 00"
precondition(ECUIdentity.transcript(transcriptCAN,protocolNumber:6)==[identityA,identityB])
precondition(ECUIdentity.transcript(transcriptCAN,protocolNumber:7)==nil)
precondition(ECUIdentity.transcript(transcriptCAN+"\rCAN ERROR",protocolNumber:6)==nil)
precondition(ECUIdentity.transcript(transcriptCAN+"\r7E8 04 41",protocolNumber:6)==nil)
precondition(ECUIdentity.transcript(transcriptCAN,protocolNumber:4)==nil)
precondition(ECUIdentity.transcript("",protocolNumber:6)==nil)
precondition(ECUIdentity.transcript(String(repeating:"A",count:8193),protocolNumber:6)==nil)
precondition(ECUIdentity.transcript("18DAF110 04 41 0C 1A F8",protocolNumber:7)?.first?.source==0x18DAF110)

let interleavedA="7E8 10 09 43 03 01 02 03 04"
let interleavedB="7E9 10 09 43 03 05 06 07 08"
let interleavedEndA="7E8 21 05 06 07"
let interleavedEndB="7E9 21 09 0A 0B"
let interleaved=[interleavedA,interleavedB,interleavedEndA,interleavedEndB].joined(separator:"\r")
precondition(ECUIdentity.transcript(interleaved,protocolNumber:6)==[ECUFrame(source:0x7E8,payload:[0x43,3,1,2,3,4,5,6,7]),ECUFrame(source:0x7E9,payload:[0x43,3,5,6,7,8,9,10,11])])
precondition(ECUIdentity.transcript([interleavedA,interleavedB,interleavedEndA].joined(separator:"\r"),protocolNumber:6)==nil)
precondition(ECUIdentity.transcript([interleavedA,interleavedEndB].joined(separator:"\r"),protocolNumber:6)==nil)
precondition(ECUIdentity.transcript([interleavedA,interleavedA,interleavedEndA].joined(separator:"\r"),protocolNumber:6)==nil)
precondition(ECUIdentity.transcript([interleavedA,interleavedEndA.replacingOccurrences(of:"21",with:"22")].joined(separator:"\r"),protocolNumber:6)==nil)

func kwpFixture(_ bytes:[UInt8])->String {
    (bytes+[bytes.reduce(UInt8(0),{$0 &+ $1})]).map{String(format:"%02X",Int($0))}.joined(separator:" ")
}
let kwpShort=kwpFixture([0x84,0xF1,0x10,0x41,0x0C,0x1A,0xF8])
let kwpLong=kwpFixture([0x80,0xF1,0x10,4,0x41,0x0C,0x1A,0xF8])
let kwpExpected=ECUFrame(source:0x10,payload:[0x41,0x0C,0x1A,0xF8])
precondition(ECUIdentity.kwpPhysical(kwpShort)==kwpExpected)
precondition(ECUIdentity.kwpPhysical(kwpLong)==kwpExpected)
precondition(ECUIdentity.transcript(kwpShort,protocolNumber:4)==[kwpExpected])
precondition(ECUIdentity.transcript(kwpLong,protocolNumber:5)==[kwpExpected])
precondition(ECUIdentity.kwpPhysical(kwpFixture([0x85,0xF1,0x10,0x41,0x0C,0x1A,0xF8]))==nil)
precondition(ECUIdentity.kwpPhysical(kwpFixture([0x84,0xF2,0x10,0x41,0x0C,0x1A,0xF8]))==nil)
precondition(ECUIdentity.kwpPhysical(kwpShort+" 00")==nil)
precondition(ECUIdentity.kwpPhysical(kwpShort.replacingOccurrences(of:"F8",with:"F9"))==nil)

// End-to-end offline identity pipeline: transcript -> source -> measurement.
for (raw,proto,expected) in [(transcriptCAN,6,[UInt32(0x7E8):1726.0,UInt32(0x7E9):0.0]),("18DAF110 04 41 0C 1A F8",7,[UInt32(0x18DAF110):1726.0]),(kwpShort,4,[UInt32(0x10):1726.0]),(kwpLong,5,[UInt32(0x10):1726.0]),(kwpFixture([0x48,0x6B,0x10,0x41,0x0C,0x1A,0xF8]),3,[UInt32(0x10):1726.0])] {
    precondition(ECUIdentity.transcript(raw,protocolNumber:proto).flatMap{ECUIdentity.measurements($0,sensor:identityRPM)}==expected)
}
let pipelineConflict=transcriptCAN+"\r7E8 04 41 0C 00 00"
precondition(ECUIdentity.transcript(pipelineConflict,protocolNumber:6).flatMap{ECUIdentity.measurements($0,sensor:identityRPM)}==nil)
let pipelineMasks="7E8 06 41 20 00 00 20 01\r7E9 06 41 20 80 00 00 00"
precondition(ECUIdentity.transcript(pipelineMasks,protocolNumber:6).flatMap{ECUIdentity.capabilityMap($0,base:32)}==[0x7E8:Set([51,64]),0x7E9:Set([33])])
print("Offline ECU identity pipeline passed")

// NX read-only workflows: known and malformed synthetic responses.
do {
    let v=ECUFrame(source:0x7E8,payload:[0x49,2,1]+Array("JTJBJRBZ700000001".utf8))
    precondition(NXIdentification.profile([v])=="Lexus NX 300h")
    precondition(NXIdentification.profile([v,ECUFrame(source:0x7EA,payload:[0x49,2,1]+Array("JTJBJRBZ700000002".utf8))])==nil)
    precondition(NXIdentification.profile([ECUFrame(source:1,payload:v.payload)])==nil)
    precondition(!SafetyGuard.permitsNX("2181",expected:.blocks,hybrid:false))
    precondition(!SafetyGuard.permitsNX("2181\r04",expected:.blocks,hybrid:true))
    let reading=try! BatterySnapshot(Array(repeating:"15,123",count:17).joined(separator:";"))
    precondition(reading.low==15123 && reading.spread==0)
    precondition((try? BatterySnapshot("15.1 15.2"))==nil)
    func hv(_ pid:UInt8,_ data:[UInt8])->[ECUFrame] {
        [ECUFrame(source:0x7EA,payload:[0x61,pid]+data)]
    }
    var battery=NXBatteryScan()
    let blocks=hv(0x81,Array(repeating:[UInt8(0x30),0],count:17).flatMap{$0})
    precondition(!battery.receive(.blocks,frames:blocks))
    precondition(!battery.receive(.layout,frames:hv(0x92,[48,0,0,48,0,0,14])))
    precondition(battery.receive(.layout,frames:hv(0x92,[48,0,0,48,0,0,17])))
    precondition(!battery.receive(.current,frames:hv(0x8A,[128,0])))
    precondition(battery.receive(.blocks,frames:blocks))
    precondition(!battery.receive(.blocks,frames:blocks))
    precondition(battery.receive(.temperatures,frames:hv(0x87,[80,0,80,0,80,0,80,0])))
    precondition(battery.receive(.current,frames:hv(0x8A,[128,0])))
    precondition(!battery.complete && battery.amps==0)
    precondition(battery.receive(.charge,frames:[ECUFrame(source:0x7EA,payload:[0x41,0x5B,153])]))
    precondition(battery.complete && battery.volts.count==17 && battery.soc==60)
    precondition(!battery.receive(.charge,frames:[ECUFrame(source:0x7EA,payload:[0x41,0x5B,200])]))
    precondition(battery.soc==60 && battery.complete)
    precondition(battery.rawResponses.count==5)
    precondition(battery.responseProgress == "5 / 5")
    precondition(battery.temperatureCoverage.contains("3 из 6"))
    precondition(battery.acquisitionDuration != nil && battery.acquisitionDuration! >= 0)
    precondition(battery.reportedLow == battery.reportedHigh)
    precondition(battery.summary.contains("Экстремумы ЭБУ"))
    precondition(battery.summary.contains("номер TB не подтверждён"))
    precondition(battery.summary.contains("015B → 7EA 41 5B 99"))
    // A separate extrema response need not exactly match the subsequent block list.
    var asynchronous=NXBatteryScan()
    precondition(asynchronous.receive(.layout,frames:hv(0x92,[48,0,0,48,128,1,17])))
    precondition(asynchronous.receive(.blocks,frames:blocks))
    precondition(asynchronous.reportedHigh! > asynchronous.volts.max()!)
    precondition(asynchronous.rawResponses.count==2)
    precondition(!asynchronous.complete && asynchronous.summary.isEmpty)
    precondition(!asynchronous.receive(.temperatures,frames:hv(0x87,[80,0])))
    precondition(asynchronous.rawResponses.count==2 && asynchronous.temperatures.isEmpty)
    for invalid in [[UInt8(80),0,0,0,80,0,80,0],[80,0,255,255,80,0,80,0]] {
        precondition(!asynchronous.receive(.temperatures,frames:hv(0x87,invalid)))
        precondition(asynchronous.rawResponses.count==2 && asynchronous.temperatures.isEmpty)
    }
    precondition(asynchronous.receive(.temperatures,frames:hv(0x87,[80,0,80,0,80,0,80,0])))
    precondition(asynchronous.rawResponses.count==3)
    precondition(asynchronous.responseProgress == "3 / 5")
    precondition(!asynchronous.complete)


    var cooling=NXDriveSnapshot(.cooling)
    for invalid in [[UInt8(80),0,255,255,80,0,80,0],[80,0,0,0,80,0,80,0]] {
        precondition(!cooling.receive(.temperatures,frames:hv(0x87,invalid)))
        precondition(cooling.fields.isEmpty && cooling.responses.isEmpty && cooling.captured == nil)
    }
    precondition(cooling.receive(.temperatures,frames:hv(0x87,[80,0,80,0,80,0,80,0])))
    precondition(cooling.fields.count==4 && cooling.responses.count==1)
    for group in NXDriveGroup.allCases {
        var scan=NXDriveSnapshot(group)
        for step in group.steps {
            let pid=UInt8(step.rawValue.suffix(2),radix:16)!
            let bytes:[UInt8]=[80,2,80,128,1,1,80,1]
            precondition(!scan.receive(step,frames:hv(pid,[])))
            precondition(scan.receive(step,frames:hv(pid,bytes)))
        }
        precondition(scan.captured != nil && !scan.report.isEmpty)
    }
    var body=NXModuleScan(.body)
    precondition(!body.accept("1902FF",raw:"OK"))
    for q in NXModule.body.sequence {
        let reply="758 40 10 07 59 02 FF C2 30\r758 40 21 00 08"
        precondition(body.accept(q,raw:q=="1902FF" ? reply : "OK"))
    }
    precondition(body.report.contains("U0230") && body.decodedCount==1)
    var tires=NXModuleScan(.tpms)
    for q in NXModule.tpms.sequence {
        let reply="758 2A 10 07 61 30 A6 A8 A9\r758 2A 21 A8 00"
        precondition(tires.accept(q,raw:q=="2130" ? reply : "NO DATA"))
    }
    precondition(tires.requestCount==3 && tires.decodedCount==1)
    precondition(Glossary.matches("C2121/21",group:.tires)==["C2121"])
    precondition(Glossary.matches("U0230",group:.tires).isEmpty)
    print("NX VIN, battery, drive, extended modules, glossary passed")
}


do {
    var g=SafetyGuard.WriteGuard()
    precondition(!g.consume())
    precondition(!g.prepare(parameter:"window",original:"off",target:"invalid",allowed:["off","on"]))
    precondition(g.prepare(parameter:"window",original:"off",target:"on",allowed:["off","on"]))
    precondition(!g.authorize(confirmed:false))
    precondition(g.authorize(confirmed:true))
    precondition(g.consume())
    precondition(!g.consume())
    g.interrupted()
    precondition(g.phase == .uncertain)
    precondition(!g.authorize(confirmed:true))
    g.verify("on",acknowledged:false)
    precondition(g.phase == .verified)
    precondition(g.original == "off")
    for command in ["2E123401","3B0101","3101","04","0100",""] {
        precondition(!SafetyGuard.WriteGuard.permitsPhysicalWrite(command))
    }
    for acknowledged in [true,false] {
        var other=SafetyGuard.WriteGuard()
        precondition(other.prepare(parameter:"window",original:"off",target:"on",allowed:["off","on"]))
        precondition(other.authorize(confirmed:true))
        precondition(other.consume())
        other.verify("off",acknowledged:acknowledged)
        precondition(other.phase == (acknowledged ? .mismatch : .rejected))
    }
}

do {
    var g=SafetyGuard.WriteGuard()
    precondition(g.prepare(parameter:"virtual.window",original:"Выключено",target:"Включено",allowed:["Выключено","Включено"]))
    precondition(g.authorize(confirmed:true))
    precondition(g.consume())
    let data=g.virtualSnapshot(current:"Включено")!
    var (restored,current)=SafetyGuard.WriteGuard.recoverVirtual(data)!
    precondition(restored.phase == .uncertain && current == "Включено")
    precondition(!restored.consume() && !restored.authorize(confirmed:true))
    restored.verify(current,acknowledged:false)
    precondition(restored.phase == .verified)
    precondition(SafetyGuard.WriteGuard.recoverVirtual(Data(repeating:0,count:4097)) == nil)
    precondition(SafetyGuard.WriteGuard.recoverVirtual(Data("invalid".utf8)) == nil)
    precondition(g.virtualSnapshot(current:"invalid") == nil)
}

do {
    typealias Conditions=SafetyGuard.WriteGuard.Conditions
    precondition(Conditions(voltage:13.8,speed:0,park:true,parkingBrake:true,age:0).satisfied)
    for v in [nil,11.9,15.6,Double.nan,Double.infinity] as [Double?] {
        precondition(!Conditions(voltage:v,speed:0,park:true,parkingBrake:true,age:0).satisfied)
    }
    for speed in [nil,-1,0.1,Double.nan] as [Double?] {
        precondition(!Conditions(voltage:13.8,speed:speed,park:true,parkingBrake:true,age:0).satisfied)
    }
    for age in [-1,2.01,Double.nan,Double.infinity] {
        precondition(!Conditions(voltage:13.8,speed:0,park:true,parkingBrake:true,age:age).satisfied)
    }
    for flag in [nil,false] as [Bool?] {
        precondition(!Conditions(voltage:13.8,speed:0,park:flag,parkingBrake:true,age:0).satisfied)
        precondition(!Conditions(voltage:13.8,speed:0,park:true,parkingBrake:flag,age:0).satisfied)
    }
}

do {
    typealias Identity=SafetyGuard.WriteGuard.BackupIdentity
    let a=Identity(vin:"JTJBJRBZ700000001",ecu:"BODY",calibration:"TEST-1")
    precondition(a.valid && a.matches(a))
    precondition(!a.matches(Identity(vin:"JTJBJRBZ700000002",ecu:"BODY",calibration:"TEST-1")))
    precondition(!a.matches(Identity(vin:a.vin,ecu:"GATE",calibration:a.calibration)))
    precondition(!a.matches(Identity(vin:a.vin,ecu:a.ecu,calibration:"TEST-2")))
    precondition(!Identity(vin:"JTJBJRBZ70000000I",ecu:"BODY",calibration:"TEST-1").valid)
    precondition(!Identity(vin:a.vin,ecu:"",calibration:"TEST-1").valid)
    precondition(!Identity(vin:a.vin,ecu:"BODY",calibration:"TEST\n1").valid)
}

do {
    typealias W=SafetyGuard.WriteGuard
    let id=W.BackupIdentity(vin:"JTJBJRBZ700000001",ecu:"BODY",calibration:"TEST-1")
    let backup=W.BoundBackup(version:1,identity:id,parameter:"window.remote",original:"off")
    precondition(backup.canRestore(to:id,parameter:"window.remote",allowed:["off","on"]))
    precondition(!backup.canRestore(to:id,parameter:"roof.remote",allowed:["off","on"]))
    precondition(!backup.canRestore(to:id,parameter:"window.remote",allowed:["on"]))
    precondition(!backup.canRestore(to:.init(vin:id.vin,ecu:id.ecu,calibration:"TEST-2"),parameter:"window.remote",allowed:["off","on"]))
    let unknown=W.BoundBackup(version:2,identity:id,parameter:"window.remote",original:"off")
    precondition(!unknown.canRestore(to:id,parameter:"window.remote",allowed:["off","on"]))
    let decoded=try! JSONDecoder().decode(W.BoundBackup.self,from:JSONEncoder().encode(backup))
    precondition(decoded.canRestore(to:id,parameter:"window.remote",allowed:["off","on"]))
}

do {
    let expected=Set(Sensor.all.filter{$0.id != 8 && $0.id != 9}.map{$0.id})
    for mode in 0...2 {
        for t in 0..<120 {
            let frame=DriveDemo(Double(t),mode:mode)
            precondition(Set(frame.values.keys)==expected)
            precondition(frame.values.values.allSatisfy{$0.isFinite})
        }
    }
    precondition(Sensor.all.allSatisfy{!$0.explanation.isEmpty && $0.explanation != "Описание недоступно."})
}


// Recovery must never recreate an authorization, even from a completed snapshot.
do {
    typealias W=SafetyGuard.WriteGuard
    for current in ["Включено","Выключено"] {
        let valid=W.VirtualSnapshot(version:1,original:"Выключено",target:"Включено",current:current)
        let data=try! JSONEncoder().encode(valid)
        guard let (recovered,value)=W.recoverVirtual(data) else {fatalError("Valid virtual snapshot rejected")}
        var restored=recovered
        precondition(value==current && restored.phase == .uncertain)
        precondition(!restored.authorize(confirmed:true))
        precondition(!restored.consume())
        restored.verify(value,acknowledged:false)
        precondition(restored.phase == (current=="Включено" ? .verified : .rejected))
        precondition(!restored.consume())
    }
    let invalid:[W.VirtualSnapshot]=[
        .init(version:2,original:"Выключено",target:"Включено",current:"Выключено"),
        .init(version:1,original:"Выключено",target:"Выключено",current:"Выключено"),
        .init(version:1,original:"invalid",target:"Включено",current:"Выключено"),
        .init(version:1,original:"Выключено",target:"invalid",current:"Выключено"),
        .init(version:1,original:"Выключено",target:"Включено",current:"invalid")
    ]
    for item in invalid {
        precondition(W.recoverVirtual(try! JSONEncoder().encode(item)) == nil)
    }
    for voltage in [12.0,15.5] {
        precondition(W.Conditions(voltage:voltage,speed:0,park:true,parkingBrake:true,age:2).satisfied)
    }
}

// Independent production transport allowlist: exact tokens only.
do {
    precondition(Sensor.all.allSatisfy { FirstConnectionGuard.permits($0.request) })
    for q in ["04","08","0902","1003","1101","2701","2E123400","3101","3400","3600","3700","3E00","ATSH7E0","ATTP0","ATH1","2181","1902FF","NX1 12345678","010C\r04","010C\n"," 010C","010c",""] {
        precondition(!FirstConnectionGuard.permits(q), "Unsafe command accepted: "+q)
    }
    precondition(FirstConnectionGuard.permits("ATTP6"))
    precondition(FirstConnectionGuard.permits("03"))
    precondition(FirstConnectionGuard.sessionLimit==120 && FirstConnectionGuard.minimumInterval==1)
    print("First connection exact allowlist passed")
}

do {
    precondition(BLEUART.ffe.match([("FFE1",true,true)]) != nil)
    precondition(BLEUART.ffe.match([("FFE1",true,false)]) == nil)
    precondition(BLEUART.ffe.match([("FFE1",true,true),("FFE1",true,true)]) == nil)
    precondition(BLEUART.fff.match([("FFF1",false,true),("FFF2",true,false)])?.0 == 1)
    precondition(BLEUART.fff.match([("FFF2",false,true),("FFF1",true,false)]) == nil)
    let pair=BLEUART.nordic.ports
    precondition(BLEUART.nordic.match([(pair.0,true,false),(pair.1,false,true)]) != nil)
    precondition(BLEUART(rawValue:"1234") == nil)
    print("BLE profile checks passed")
}
