import Foundation

let reader=Reader()
func until(_ seconds:Double,_ condition:()->Bool){
    let deadline=Date().addingTimeInterval(seconds)
    while !condition() && Date()<deadline && reader.active {
        RunLoop.main.run(until:Date().addingTimeInterval(0.02))
    }
    precondition(condition(),"Replay stopped: \(reader.status) / \(reader.checkLabel) / \(reader.hybridStatus)")
}
reader.replay(port:UInt16(CommandLine.arguments[1])!)
until(30){reader.canStartCheck}
precondition(reader.canReadHybrid && reader.canReadModule)
reader.startCheck()
precondition(reader.checking && reader.checkCount==11)
reader.readModule(.srs)
reader.faults()
precondition(reader.moduleRequest==nil && reader.codes=="Нет запроса")
until(110){!reader.checking}
let first=reader.checkReport!
print(first.text)
precondition(first.items.count==11 && first.items.allSatisfy{$0.state == .received},"Incomplete check: \(first.text)")
precondition(!first.text.contains("JTJBJRBZ") && !reader.log.joined().contains("JTJBJRBZ"))
precondition(first.text.contains("U0230") && first.text.contains("P0171"))
reader.startCheck()
until(15){reader.completedChecks>=1}
reader.cancelCheck()
until(12){!reader.checking}
let partial=reader.checkReport!
precondition(partial.id != first.id && partial.context.contains("прервана"))
precondition(partial.items.dropFirst(2).allSatisfy{$0.state == .skipped})
precondition(!partial.text.contains("U0230"))
reader.stop()
precondition(reader.lastReport != nil && reader.checkReport?.id==partial.id)
precondition(!reader.canStartCheck && reader.hybridSample==nil && reader.moduleReports.isEmpty)
print("Full Reader TCP replay, 11 sections, cancellation, privacy and session cleanup passed")
