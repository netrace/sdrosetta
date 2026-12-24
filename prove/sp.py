import sys,wave,array,math,cmath,zlib,struct
def load(p):
    w=wave.open(p);return array.array('h',w.readframes(w.getnframes())),w.getframerate()
def png(p,rows,sx,sy):
    rows=[bytes(v for v in q for _ in range(sx)) for q in rows for _ in range(sy)];W=len(rows[0])
    c=lambda t,d:struct.pack('>I',len(d))+t+d+struct.pack('>I',zlib.crc32(t+d))
    open(p,'wb').write(b'\x89PNG\r\n\x1a\n'+c(b'IHDR',struct.pack('>IIBBBBB',W,len(rows),8,0,0,0,0))+c(b'IDAT',zlib.compress(b''.join(b'\0'+q for q in rows)))+c(b'IEND',b''))
def fft(a):
    n=len(a)
    if n==1:return a
    e,o=fft(a[::2]),fft(a[1::2]);r=[cmath.exp(-2j*math.pi*k/n)*o[k] for k in range(n//2)]
    return [e[k]+r[k] for k in range(n//2)]+[e[k]-r[k] for k in range(n//2)]
if __name__=='__main__':
    x,r=load(sys.argv[1]);lo,hi=float(sys.argv[3]),float(sys.argv[4]);n=int(sys.argv[5]);hop=max(n//4,len(x)//1500)
    W=[.5-.5*math.cos(2*math.pi*i/n) for i in range(n)];a,b=int(lo*n/r),int(hi*n/r)
    z=[[20*math.log10(abs(v)+1) for v in fft([x[k+i]*W[i] for i in range(n)])[a:b]] for k in range(0,len(x)-n,hop)]
    al=sorted(v for q in z for v in q);l,h=al[len(al)//3],al[int(len(al)*.998)]
    sy=max(1,400//(b-a));png(sys.argv[2],[[int(255*max(0,min(1,(q[j]-l)/(h-l)))) for q in z] for j in range(b-a-1,-1,-1)],max(1,1400//len(z)),sy)
