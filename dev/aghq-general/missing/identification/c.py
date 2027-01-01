import numpy as np, itertools as I
from collections import Counter
from fractions import Fraction as F
import b0
rng=np.random.default_rng(11)
# (1) number of COMPLEX solutions (C=LL', complex symmetric)
def csolve(p,S,c,n=400,it=60):
    a=np.array([e[0] for e in S]);b=np.array([e[1] for e in S]);m=len(S);r=np.arange(m)
    X=rng.normal(size=(n,p,2))+1j*rng.normal(size=(n,p,2));good=[]
    for _ in range(it):
        f=(X[:,a]*X[:,b]).sum(2)-c
        Jm=np.zeros((n,m,p,2),complex);Jm[:,r,a]+=X[:,b];Jm[:,r,b]+=X[:,a];Jm=Jm.reshape(n,m,2*p)
        G=Jm@Jm.conj().transpose(0,2,1)+1e-13*np.eye(m)
        d=(Jm.conj().transpose(0,2,1)@np.linalg.solve(G,f[...,None]))[...,0].reshape(X.shape)
        s=np.minimum(1,2/np.sqrt((abs(d)**2).sum((1,2))+1e-300));X=X-s[:,None,None]*d
        X=np.where(np.isfinite(X)&(abs(X)<1e6),X,1.0)
    f=abs((X[:,a]*X[:,b]).sum(2)-c).max(1);return X[f<1e-11]
for m in(11,12,13):
    E,O=b0.orbits(6,m)
    for M in O:
        S=[e for e in E if e not in M]
        L=rng.normal(size=(6,2));Jm=np.zeros((m,6,2))
        for r,(i,j) in enumerate(S): Jm[r,i]+=L[j];Jm[r,j]+=L[i]
        s=np.linalg.svd(Jm.reshape(m,-1),compute_uv=0)
        if (s>1e-9*s[0]).sum()<11: continue
        k=Counter()
        for t in range(6):
            L=rng.normal(size=(6,2));c=np.array([(L@L.T)[e] for e in S]);out=[]
            if m>11: pass
            X=csolve(6,S,c) if m==11 else csolve(6,S,c)
            for x in X:
                C=x@x.T
                if abs(C).max()<200 and not any(abs(C-D).max()<1e-4*(1+abs(C).max()) for D in out): out.append(C)
            k[len(out)]+=1
        print(m,M,'complex solution counts',dict(k),flush=True)
# (2) exact rational example, missing 4-cycle 01,02,13,23; psi=1
best=None
for _ in range(60000):
    L=rng.integers(-3,4,size=(6,2)); L[0,1]=0
    C=L@L.T
    if L[0,0]<=0 or (abs(L).sum(1)==0).any(): continue
    s45=int(C[4,5]);d=int(C[4,4]*C[5,5]-s45**2)
    if d==0 or s45==0: continue
    q=lambda i,j:(int(C[i,4]*C[j,4]),int(C[i,5]*C[j,5]),int(C[i,4]*C[j,5]+C[i,5]*C[j,4]))
    A,B=q(0,3),q(1,2)
    n=(A[1]*B[2]-A[2]*B[1],A[2]*B[0]-A[0]*B[2],A[0]*B[1]-A[1]*B[0])
    x=(F(int(C[5,5]),d),F(int(C[4,4]),d),F(-s45,d)) # u,v,w
    # w + s45(uv-w^2)=0 on x+t n
    qa=s45*(n[0]*n[1]-n[2]**2);qb=n[2]+s45*(x[0]*n[1]+x[1]*n[0]-2*x[2]*n[2])
    if qa==0 or qb==0: continue
    t=-qb/qa;u,v,w=[a+t*b for a,b in zip(x,n)];D=u*v-w*w
    if D<=0 or u<=0: continue
    c=[(int(C[i,4]),int(C[i,5])) for i in range(4)]
    Q=lambda a,b:a[0]*b[0]*u+a[1]*b[1]*v+(a[0]*b[1]+a[1]*b[0])*w
    h=[Q(a,a) for a in c]+[v/D,u/D]
    psi=[int(C[i,i])+1-h[i] for i in range(6)]
    if min(psi)<=F(1,10): continue
    C2=[[Q(c[i],c[j]) for j in range(4)]+[F(c[i][0]),F(c[i][1])] for i in range(4)]
    C2+= [[F(c[j][0]) for j in range(4)]+[h[4],F(s45)],[F(c[j][1]) for j in range(4)]+[F(s45),h[5]]]
    dif=max(abs(C2[i][j]-int(C[i,j])) for i in range(6) for j in range(i))
    den=max(z.denominator for r in C2 for z in r)
    sc=den-20*min(float(dif),3)
    if best is None or sc<best[0]: best=(sc,L.copy(),C2,psi,C.copy())
_,L,C2,psi,C=best
print('L=',L.tolist());print('C1',C.tolist());print('C2',[[str(z) for z in r] for r in C2]);print('psi2',[str(z) for z in psi])
A=np.array([[float(z) for z in r] for r in C2]);w,V=np.linalg.eigh(A);print('eig C2',w);K=V[:,-2:]*np.sqrt(w[-2:]);
th=np.arctan2(K[0,1],K[0,0]);R=np.array([[np.cos(th),-np.sin(th)],[np.sin(th),np.cos(th)]]);print('L2',(K@R).round(6).tolist())
# rank at the example
E=[e for e in I.combinations(range(6),2) if e not in((0,1),(0,2),(1,3),(2,3))]
for M in(L,K@R):
    Jm=np.zeros((11,6,2))
    for r,(i,j) in enumerate(E): Jm[r,i]+=M[j];Jm[r,j]+=M[i]
    print('sv',np.linalg.svd(Jm.reshape(11,-1),compute_uv=0)[[0,-1]])
# (3) greedy global certificate coverage
def cert(p,S):
    S=set(S);adj=lambda i,j:(min(i,j),max(i,j)) in S
    for T in I.combinations(range(p),5):
        if sum(e in S for e in I.combinations(T,2))<9: continue
        K=set(T);ch=True
        while ch:
            ch=False
            for k in range(p):
                if k not in K and sum(adj(k,j) for j in K)>=2: K.add(k);ch=True
        if len(K)==p: return True
    return False
E=list(I.combinations(range(6),2))
print('cert p6',{m:(sum(cert(6,S) for S in I.combinations(E,m))) for m in range(11,16)})
