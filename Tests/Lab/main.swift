import Foundation

func wait(_ seconds:Double,_ condition:()->Bool)->Bool {
    let end=ProcessInfo.processInfo.systemUptime+seconds
    while ProcessInfo.processInfo.systemUptime<end {
        if condition(){return true}
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.02))
    }
    return condition()
}
let reader=Reader()
let originalHistory=reader.history.count
for scenario in 0...9 {
    reader.startLab(scenario)
    precondition(reader.active && reader.lab)
    if [0,1,9].contains(scenario) {
        precondition(wait(45){reader.ready && !reader.data.isEmpty},"No measurements in scenario \(scenario): \(reader.status)")
        reader.faults()
        precondition(wait(25){reader.codes != "Ожидание…"},"No DTC response")
        reader.stop()
    } else {
        precondition(wait(45){!reader.active},"Scenario \(scenario) did not stop")
        let expected:[Int:String]=[2:"напряжение",3:"Время ожидания",4:"ошибка ответа",5:"имитация разрыва",6:"Нет данных",7:"Ошибка формата",8:"Ошибка формата"]
        precondition(reader.status.localizedCaseInsensitiveContains(expected[scenario]!),"Unexpected stop: \(reader.status)")
    }
    precondition(reader.lastLab?.scenario==scenario)
    precondition(reader.lastLab?.outcome == ([0,1,9].contains(scenario) ? .readings : .protected))
    precondition(!reader.active && !reader.ready && reader.data.isEmpty && !reader.canExport)
    precondition(reader.history.count==originalHistory)
    print("Reader Test Lab scenario \(scenario) passed")
}
reader.startLab(1)
reader.stop()
precondition(reader.lastLab?.outcome == .interrupted)
reader.startLab(0)
precondition(wait(30){reader.ready && !reader.data.isEmpty})
reader.stop()
precondition(!reader.canExport)
print("Reader session isolation passed")

reader.startLab(10)
precondition(wait(45){reader.ready && !reader.data.isEmpty})
precondition(reader.log.contains{$0.hasPrefix("0120 →")})
precondition(reader.log.contains{$0.hasPrefix("0140 →")})
reader.stop()
reader.startLab(11)
precondition(wait(45){!reader.active})
precondition(reader.status.contains("неверная маска PID"))
precondition(!reader.log.contains{$0.hasPrefix("0140 →")})
print("Extended capability discovery passed")

reader.startLab(12)
precondition(wait(20){reader.data[12] != nil},reader.status)
precondition(reader.labSources == [0x7E8:[12],0x7E9:[12,13]])
precondition(reader.labRPM == [0x7E8:1726,0x7E9:800])
precondition(reader.data[12]==1726 && reader.sensors.map{$0.id} == [12])
reader.stop()
precondition(reader.lastLab?.difference==926 && reader.lastLab?.measurements==1)
precondition(reader.lastLab?.summary.contains("CAN 7E9 · 800")==true)
precondition(reader.labSources.isEmpty && reader.labRPM.isEmpty)
for scenario in [13,14] {
    reader.startLab(scenario)
    precondition(wait(20){!reader.active})
    precondition(reader.lastLab?.outcome == .protected && reader.lastLab?.difference==nil)
    precondition(reader.status.contains(scenario==13 ? "конфликт" : "состав ЭБУ"),reader.status)
    precondition(reader.data.isEmpty && reader.labRPM.isEmpty)
}
print("Virtual ECU source isolation passed")

reader.startLab(15)
precondition(wait(20){reader.status.contains("Ищу датчики")})
precondition(!reader.ready)
precondition(wait(20){reader.data[51]==101},reader.status)
precondition(reader.ready && reader.sensors.map{$0.id} == [51])
reader.stop()
precondition(!reader.canExport && reader.history.count==originalHistory)
print("Extended-only sensor discovery passed")

precondition(reader.lastLab?.outcome == .readings && reader.lastLab?.scenario==15)
reader.startLab(2)
precondition(reader.lastLab==nil)
reader.stop("Unexpected adapter error",cause:.adapter)
precondition(reader.lastLab?.outcome == .unexpected)
reader.clearLabReport()
precondition(reader.lastLab==nil)
print("Test Lab summaries and outcomes passed")
