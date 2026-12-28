# average spectrum of a stretch of band from a KiwiSDR: python3 scripts/kiwiscan.py host port kHz_from kHz_to file.txt [seconds per stretch]
# a single connection, waterfall only: a few tens of kB/s. Writes lines "kHz dB(median) dB(maximum)"
import socket,os,struct,sys,time,base64
H,P,A,B,OUT=sys.argv[1],int(sys.argv[2]),float(sys.argv[3]),float(sys.argv[4]),sys.argv[5];SEC=float(sys.argv[6]) if len(sys.argv)>6 else 8
s=socket.create_connection((H,P),timeout=12);buf=b''
s.sendall(f"GET /{int(time.time()*1000)}/W/F HTTP/1.1\r\nHost: {H}:{P}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: {base64.b64encode(os.urandom(16)).decode()}\r\nSec-WebSocket-Version: 13\r\n\r\n".encode())
while b'\r\n\r\n' not in buf:
    d=s.recv(4096)
    if not d: sys.exit('closed at once')
    buf+=d
h,buf=buf.split(b'\r\n\r\n',1)
if b'101' not in h.split(b'\r\n')[0]: sys.exit(h[:80].decode())
def send(t,op=1):
    t=t.encode() if isinstance(t,str) else t;m=os.urandom(4);n=len(t)
    s.sendall(bytes([0x80|op])+(bytes([0x80|n]) if n<126 else b'\xfe'+struct.pack('>H',n))+m+bytes(b^m[i%4] for i,b in enumerate(t)))
def need(n):
    global buf
    while len(buf)<n:
        d=s.recv(65536)
        if not d: raise EOFError
        buf+=d
    r,buf=buf[:n],buf[n:];return r
def frame():
    while True:
        a,b=need(2);n=b&127
        if n==126:n=struct.unpack('>H',need(2))[0]
        elif n==127:n=struct.unpack('>Q',need(8))[0]
        d=need(n)
        if a&15==9: send(d,10);continue
        if a&15==8: raise EOFError
        return d
Z=6;span=30000/2**Z;res={}
send('SET auth t=kiwi p=')
for c in('SET ident_user=test','SET maxdb=0 mindb=-120','SET wf_comp=0','SET wf_speed=4','SET keepalive'): send(c)
cf=A+span/2;ka=time.time();t00=time.time()
try:
    while cf-span/2<B:
        send(f'SET zoom={Z} cf={cf:.3f}');t0=time.time();rows=[];x0=None
        while time.time()-t0<SEC+1.5:
            d=frame()
            if time.time()-ka>2: send('SET keepalive');ka=time.time()
            if d[:3]!=b'W/F':
                t=d[4:].decode('latin1')
                if any(k.split('=')[0] in('too_busy','down','ip_limit','redirect') or k.startswith('badp=') and k!='badp=0' for k in t.split()): sys.exit(t[:200])
                continue
            x,f,q=struct.unpack('<III',d[4:16])
            if f&0xffff!=Z or time.time()-t0<1.5: continue
            if x!=x0: x0=x;rows=[]
            v=d[16:]
            if len(v)>=1024: rows.append(v[:1024])
        if rows:
            start=x0*30000/(1024<<14)
            for i in range(1024):
                c=sorted(r[i] for r in rows);k=round(start+i*span/1024,2);res[k]=(c[len(c)//2]-255,c[-1]-255)
        print(f'{cf:.0f} kHz: {len(rows)} rows of {x0 and x0*30000/(1024<<14):.1f}',flush=True)
        cf+=span
except EOFError: print('connection closed')
s.close()
with open(OUT,'w') as o:
    for k in sorted(res):
        if A<=k<=B: o.write(f'{k} {res[k][0]} {res[k][1]}\n')
print(len(res),'points in %.0f s'%(time.time()-t00))
