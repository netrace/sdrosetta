# registra da un KiwiSDR: [MODO=lsb] python3 prove/kiwirec.py host porta cartella secondi 1 nome=kHz [nome=kHz …]
# una connessione per volta e solo il tempo che serve: rispettare i limiti dei proprietari
import socket,os,struct,sys,time,base64,wave
MOD='lsb low_cut=-3000 high_cut=-200' if os.environ.get('MODO')=='lsb' else f"usb low_cut={os.environ.get('BASSO','100')} high_cut=3400"
from concurrent.futures import ThreadPoolExecutor
H,P=sys.argv[1],int(sys.argv[2]);OUT=sys.argv[3];SEC=float(sys.argv[4]);W=int(sys.argv[5])
def rec(job):
    name,f=job.split('=');f=float(f);buf=b''
    try: s=socket.create_connection((H,P),timeout=20)
    except Exception as e: return f'{name} {f} errore {type(e).__name__} {e}'
    try:
        s.sendall(f"GET /{int(time.time()*1000)}/SND HTTP/1.1\r\nHost: {H}:{P}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: {base64.b64encode(os.urandom(16)).decode()}\r\nSec-WebSocket-Version: 13\r\n\r\n".encode())
        while b'\r\n\r\n' not in buf: 
            d=s.recv(4096)
            if not d: return name+' chiuso subito'
            buf+=d
        h,buf=buf.split(b'\r\n\r\n',1)
        if b'101' not in h.split(b'\r\n')[0]: return name+' '+h[:80].decode()
        def send(t,op=1):
            t=t.encode() if isinstance(t,str) else t;m=os.urandom(4);n=len(t)
            s.sendall(bytes([0x80|op])+(bytes([0x80|n]) if n<126 else b'\xfe'+struct.pack('>H',n))+m+bytes(b^m[i%4] for i,b in enumerate(t)))
        def need(n):
            nonlocal buf
            while len(buf)<n:
                d=s.recv(65536)
                if not d: raise EOFError
                buf+=d
            r,buf=buf[:n],buf[n:];return r
        send('SET auth t=kiwi p=');pcm=[];rate=12000;t0=time.time();ka=0;started=False;msgs=[]
        while len(pcm)*0+sum(map(len,pcm))<SEC*rate*2 and time.time()-t0<SEC+25:
            a,b=need(2);n=b&127
            if n==126:n=struct.unpack('>H',need(2))[0]
            elif n==127:n=struct.unpack('>Q',need(8))[0]
            d=need(n)
            if a&15==9: send(d,10);continue
            if a&15==8: break
            if d[:3]==b'MSG':
                t=d[4:].decode('latin1')
                for k in t.split():
                    if k.startswith('audio_rate='): 
                        rate=int(k[11:]);send(f'SET AR OK in={rate} out=44100')
                    if k.startswith('sample_rate='):
                        for c in ('SET squelch=0 max=0','SET genattn=0','SET gen=0 mix=-1',f'SET mod={MOD} freq={f:.3f}','SET agc=1 hang=0 thresh=-100 slope=6 decay=1000 manGain=50','SET compression=0','SET ident_user=test','SET keepalive'): send(c)
                        started=True
                    if k.split('=')[0] in('too_busy','badp','down','inactivity_timeout','ip_limit','redirect'): msgs.append(k)
            elif d[:3]==b'SND' and started: pcm.append(d[10:])
            if started and time.time()-ka>2: send('SET keepalive');ka=time.time()
        x=b''.join(pcm)
        x=x[rate*2:]                                # il primo secondo è assestamento
        import array;v=array.array('h',x[:len(x)//2*2]);v.byteswap()
        w=wave.open(f'{OUT}/{name}.wav','wb');w.setnchannels(1);w.setsampwidth(2);w.setframerate(rate);w.writeframes(v.tobytes());w.close()
        return f'{name} {f} {len(v)/rate:.0f}s picco {max(map(abs,v),default=0)} {msgs}'
    except Exception as e: return f'{name} {f} errore {type(e).__name__} {e}'
    finally:
        try: s.sendall(b'\x88\x80\0\0\0\0')      # chiusura corretta: il posto si libera subito per gli altri
        except OSError: pass
        s.close();time.sleep(2)
with ThreadPoolExecutor(W) as p:
    for r in p.map(rec,sys.argv[6:]): print(r,flush=True)
