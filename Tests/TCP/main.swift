import Foundation
#if os(Linux)
import Glibc
let fd=socket(AF_INET,Int32(SOCK_STREAM.rawValue),0)
#else
import Darwin
let fd=socket(AF_INET,SOCK_STREAM,0)
#endif
var addr=sockaddr_in()
addr.sin_family=sa_family_t(AF_INET)
addr.sin_port=UInt16(CommandLine.arguments[1])!.bigEndian
addr.sin_addr.s_addr=inet_addr("127.0.0.1")
let result=withUnsafePointer(to:&addr){p in
    p.withMemoryRebound(to:sockaddr.self,capacity:1){
        connect(fd,$0,socklen_t(MemoryLayout<sockaddr_in>.size))
    }
}
precondition(result==0)
let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
var parser=Prompt()
func query(_ cmd:String)throws->String {
    try handle.write(contentsOf:ELMChannel.direct.encode(cmd))
    while true {
        var block=[UInt8](repeating:0,count:3)
        let count=read(fd,&block,3)
        precondition(count>0)
        let data=Data(block.prefix(count))
        precondition(!data.isEmpty)
        if let result=try parser.feed(data){return result}
    }
}
for q in ELMChannel.start {
    let reply=try query(q)
    if q=="0100"{precondition(OBD.pids(reply)==[5,12,13])}
    if q=="ATDP"{precondition(reply.contains("CAN"))}
}
let expected:[Int:Double]=[5:83,12:1726,13:0]
for sensor in Sensor.all where expected[sensor.id] != nil {
    let answer=try query(sensor.request)
    precondition(sensor.decode(answer)==expected[sensor.id])
}
let code=try query("03")
precondition(OBD.faults(code,can:true)=="P0171")
print("TCP OK: 83 °C / 1726 rpm / 0 km/h / P0171")
