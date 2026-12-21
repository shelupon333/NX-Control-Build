"""Synthetic NX loopback. Assert routing and ISO-TP framing without vehicle access."""
import socket
import subprocess
import sys

def frames(source, payload, ext=b""):
    data = bytes.fromhex(payload)
    width = 7-len(ext)
    if len(data) <= width:
        chunks = [bytes([len(data)])+data]
    else:
        chunks = [bytes([16,len(data)])+data[:width-1]]
        for i in range(width-1,len(data),width):
            chunks.append(bytes([32+len(chunks)])+data[i:i+width])
    return "\r".join(source+" "+(ext+chunk).hex(" ").upper() for chunk in chunks)

with socket.socket() as server:
    server.bind(("127.0.0.1",0))
    server.listen()
    server.settimeout(15)
    process = subprocess.Popen([sys.argv[1],str(server.getsockname()[1])])
    header,ext,show = "7DF",b"",False
    try:
        conn,_ = server.accept()
        with conn:
            conn.settimeout(12)
            line = b""
            while True:
                byte=conn.recv(1)
                if not byte: break
                if byte!=b"\r":
                    line+=byte
                    assert len(line)<20
                    continue
                q,line=line.decode(),b""
                reply="OK"
                if q=="ATZ": reply="ELM327 v1.5"
                elif q=="ATRV": reply="13.8V"
                elif q=="ATDP": reply="ISO 15765-4 (CAN 11/500)"
                elif q=="ATDPN": reply="A6"
                elif q in ("ATE0","ATS1","ATL0","ATTP0"): pass
                elif q in ("ATH1","ATH0"): show=q=="ATH1"
                elif q.startswith("ATSH"):
                    assert not ext and show
                    header=q[4:]
                    assert header in ("7DF","7E2","750","7B0","780")
                elif q in ("ATCEA2A","ATCEA40","ATCEA"):
                    assert header=="750"
                    ext=bytes.fromhex(q[5:])
                elif header=="7DF":
                    if q=="0100":
                        reply="41 00 00 18 00 00"
                        if show: reply=frames("7E8",reply)+"\r"+frames("7EA","41 00 00 00 00 01")
                    elif q=="0902":
                        assert show
                        reply=frames("7E8","49 02 01 "+b"JTJBJRBZ700000001".hex())
                    else:
                        assert not show
                        reply={"010C":"41 0C 1A F8","010D":"41 0D 00","03":"43 01 01 71"}[q]
                elif header=="7E2":
                    assert show and not ext
                    if q=="03": reply=frames("7EA","43 00")
                    elif q=="015B": reply=frames("7EA","41 5B 99")
                    else:
                        assert q in ("2192","2181","2187","218A","2161","2162","2167","2168","2170","2171","2175","219B")
                        body={"2192":"30 00 00 30 00 00 11","2181":"30 00 "*17,"218A":"80 00"}.get(q,"50 02 50 80 01 01 50 01")
                        reply=frames("7EA","61 "+q[2:]+" "+body)
                else:
                    assert show
                    if header=="750": assert ext in (b"\x2a",b"\x40")
                    if q=="1902FF":
                        payload="59 02 FF C2 30 00 08" if ext==b"\x40" else "59 02 FF"
                    else:
                        assert ext==b"\x2a" and q in ("2130","2116")
                        payload="61 "+q[2:]+(" A6 A8 A9 A8 00" if q=="2130" else " 40 41 42 43 00")
                    reply=frames(f"{int(header,16)+8:03X}",payload,ext)
                conn.sendall((reply+"\r>").encode())
        assert header=="7DF" and not show and not ext
        assert process.wait(timeout=10)==0
    finally:
        if process.poll() is None: process.kill()
