"""Loopback ELM test. No connection to a vehicle."""
import socket,subprocess,sys
script=[('ATZ','ATZ\rELM327 v1.5'),('ATE0','ATE0\rOK'),('ATL0','OK'),('ATH0','OK'),('ATS1','OK'),('ATTP0','OK'),('0100','SEARCHING...\r41 00 08 18 00 00'),('ATDP','ISO 15765-4 (CAN 11/500)'),('010C','41 0C 1A F8'),('010D','41 0D 00'),('0105','41 05 7B'),('03','43 01 01 71')]
with socket.socket() as s:
    s.bind(('127.0.0.1',0))
    s.listen()
    s.settimeout(8)
    proc=subprocess.Popen([sys.argv[1],str(s.getsockname()[1])])
    try:
        conn,_=s.accept()
        with conn:
            conn.settimeout(5)
            for cmd,reply in script:
                data=b''
                while not data.endswith(b'\r'):
                    chunk=conn.recv(64)
                    assert chunk and len(data)<64
                    data+=chunk
                assert data==(cmd+'\r').encode(), data
                conn.sendall((reply+'\r>').encode())
            assert proc.wait(timeout=6)==0
    finally:
        if proc.poll() is None:proc.kill()
