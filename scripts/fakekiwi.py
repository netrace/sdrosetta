#!/usr/bin/env python3
"""Pretends to be a KiwiSDR on this computer: fakekiwi.py FILE.wav PORT (16 bit, one channel). Only what SDRosetta asks for: /status and the
sound over a WebSocket, whatever the frequency. Prints the commands it gets."""
import base64, hashlib, socket, struct, sys, threading, time, wave
wav, port = sys.argv[1], int(sys.argv[2])
def serve(c):
    try:
        h = b""
        while b"\r\n\r\n" not in h:
            b = c.recv(4096)
            if not b: return
            h += b
        head = h.decode("latin1"); keys = {k.strip().lower(): v.strip() for k, _, v in (l.partition(":") for l in head.split("\r\n")[1:])}
        if "sec-websocket-key" not in keys:
            t = b"status=active\nname=Fake\nusers=0\nusers_max=4\next_api=4\n"; c.sendall(b"HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nConnection: close\r\nContent-Length: %d\r\n\r\n" % len(t) + t); return
        ok = base64.b64encode(hashlib.sha1((keys["sec-websocket-key"] + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
        c.sendall(f"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: {ok}\r\n\r\n".encode()); print("connected", head.split("\r\n")[0], flush=True)
        def frame(d): c.sendall(b"\x82" + (bytes([len(d)]) if len(d) < 126 else b"\x7e" + struct.pack(">H", len(d))) + d)
        def take(n):
            b = b""
            while len(b) < n:
                x = c.recv(n - len(b))
                if not x: raise ConnectionError
                b += x
            return b
        tuned = threading.Event()
        def play():
            tuned.wait(); w = wave.open(wav); r = w.getframerate(); n = r // 20; t0 = time.time(); k = 0
            try:
                while x := w.readframes(n): frame(b"SND" + b"\x80" + struct.pack("<I", k) + struct.pack(">H", 500) + x); k += 1; time.sleep(max(0, t0 + k / 20 - time.time()))
            except OSError: pass
        frame(b"MSG audio_init=0 audio_rate=%d sample_rate=%d" % ((wave.open(wav).getframerate(),) * 2)); threading.Thread(target=play, daemon=True).start()
        while True:
            a, b = take(2); n = b & 127; n = struct.unpack(">H", take(2))[0] if n == 126 else n; m = take(4); d = bytes(x ^ m[i % 4] for i, x in enumerate(take(n)))
            if a & 15 == 8: print("closed", flush=True); return
            if a & 15 == 1 and b"keepalive" not in d: print("  ", d.decode(), flush=True)
            if d.startswith(b"SET mod"): tuned.set()
    except (ConnectionError, OSError): print("gone", flush=True)
    finally: c.close()
s = socket.create_server(("127.0.0.1", port))
while True: threading.Thread(target=serve, args=(s.accept()[0],), daemon=True).start()
