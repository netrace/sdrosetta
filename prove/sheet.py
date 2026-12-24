# una riga per registrazione: tempo in orizzontale, 0-3400 Hz in verticale
import sys,math
from concurrent.futures import ProcessPoolExecutor
from sp import load,png,fft
def one(p):
    x,r=load(p);n=512;W=[.5-.5*math.cos(2*math.pi*i/n) for i in range(n)];hop=max(1,(len(x)-n)//700);b=int(3500*n/r)
    z=[[20*math.log10(abs(v)+1) for v in fft([x[k+i]*W[i] for i in range(n)])[:b]] for k in range(0,len(x)-n,hop)][:700]
    al=sorted(v for q in z for v in q);l,h=al[len(al)//2],al[int(len(al)*.997)]
    z+=[[l]*b]*(700-len(z))
    return [[int(255*max(0,min(1,(q[j]-l)/max(6,h-l)))) for q in z] for j in range(b-1,-1,-1)]
if __name__=='__main__':
    with ProcessPoolExecutor(6) as e: R=list(e.map(one,sys.argv[2:]))
    rows=[]
    for i in range(0,len(R),2):
        a=R[i];c=R[i+1] if i+1<len(R) else [[0]*700]*len(a)
        m=min(len(a),len(c));rows+=[a[len(a)-m+k]+[255]*6+c[len(c)-m+k] for k in range(m)]+[[255]*1406]*4
    png(sys.argv[1],rows,1,1 if len(rows)>700 else 2)
