
// Appended to a temporary copy of Reader.swift only in the macOS test target.
extension Reader {
    func replay(port:UInt16) {
        begin()
        replayExtended=true // Only this test-only loopback extension can enable extended replay.
        channel = .direct
        let socket=NWConnection(host:.ipv4(IPv4Address("127.0.0.1")!),port:NWEndpoint.Port(rawValue:port)!,using:.tcp)
        tcp=socket
        socket.stateUpdateHandler={[weak self] state in
            guard let self=self else{return}
            switch state {
            case .ready:self.listen(socket);self.initialize()
            case .failed(let error):self.stop(error.localizedDescription)
            default:break
            }
        }
        socket.start(queue:.main)
    }
}
