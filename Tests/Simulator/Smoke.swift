
// Injected into a temporary copy of App.swift only by Tests/Simulator/run.sh.
import PDFKit

@MainActor
private func simulatorSmoke(_ reader:Reader){
    let temp=FileManager.default.temporaryDirectory
    let result=temp.appendingPathComponent("nx-smoke.txt")
    func expect(_ ok:Bool,_ what:String)throws {
        if !ok {throw NSError(domain:"NX",code:1,userInfo:[NSLocalizedDescriptionKey:what])}
    }
    do {
        let csv=temp.appendingPathComponent("measurements.csv")
        let input=(1...17).map{String(format:"15.%03d",$0)}.joined(separator:" ")
        let record=SavedBatteryReading(id:UUID(),savedAt:Date(),note:"sample",input:input)
        try BatteryCSV(records:[record]).bytes.write(to:csv)
        let rows=try BatteryCSV.read(csv,existing:[])
        try expect(rows.count==1 && rows[0].snapshot.spread==16,"CSV round trip")
        let dup=try BatteryCSV.read(csv,existing:[rows[0].snapshot.millivolts])
        try expect(dup[0].duplicate,"CSV duplicate")
        let reversed=BatteryCSV.columns.reversed().joined(separator:";")+"\r\n"+input.split(separator:" ").reversed().joined(separator:";").replacingOccurrences(of:".",with:",")
        try Data(reversed.utf8).write(to:csv)
        let reordered=try BatteryCSV.read(csv,existing:[])
        try expect(reordered[0].snapshot.millivolts==rows[0].snapshot.millivolts,"CSV ordering")
        try Data("B1;B2\n1;2".utf8).write(to:csv)
        let invalid=try? BatteryCSV.read(csv,existing:[])
        try expect(invalid==nil,"CSV rejected headers")
        let lines=(1...120).map{"Строка \($0) · напряжение 15,0 В"}.joined(separator:"\n")
        let report=DiagnosticReport(date:Date(),model:"Lexus NX 300h",context:"Сеанс",items:[
            .init("ВВБ",.received,lines),.init("TPMS",.missing,"END-1234")])
        let pdf=PDFDocument(data:SessionPDF(report:report).data)
        try expect((pdf?.pageCount ?? 0)>1 && pdf?.string?.contains("END-1234")==true,"PDF pages and final item")
        try expect(!reader.active && reader.makeReport()==nil,"Idle reader")
        reader.simulate()
        try expect(reader.demo && reader.data[12] != nil && reader.makeReport()==nil && !reader.canStartCheck,"Demo isolation")
        reader.stop()
        try expect(!reader.active && !reader.canExport,"Stop demo")
        try "PASS: iPhone launch, demo isolation, CSV round trip, duplicates, ordering, rejection, multipage PDF".write(to:result,atomically:true,encoding:.utf8)
    } catch {
        try? ("FAIL: "+error.localizedDescription).write(to:result,atomically:true,encoding:.utf8)
    }
}
