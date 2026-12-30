import numpy as np, itertools as I, time
from collections import Counter
rng=np.random.default_rng(5)
def solve(p,S,c,n=300,it=80):
    a=np.array([e[0] for e in S]);b=np.array([e[1] for e in S]);m=len(S);X=rng.normal(size=(n,p,2))*1.0
    f=lambda X:(X[:,a]*X[:,b]).sum(2)-c
    lam=np.full(n,.1);F=f(X);o=(F**2).sum(1);r=np.arange(m)
    for _ in range(it):
        Jm=np.zeros((n,m,p,2));Jm[:,r,a]+=X[:,b];Jm[:,r,b]+=X[:,a];Jm=Jm.reshape(n,m,2*p)
        H=np.einsum('nij,nik->njk',Jm,Jm)+lam[:,None,None]*np.eye(2*p)
        d=np.linalg.solve(H,np.einsum('nij,ni->nj',Jm,F)[...,None])[...,0]
        Y=X-d.reshape(X.shape);G=f(Y);q=(G**2).sum(1);ok=q<o
        X[ok]=Y[ok];F[ok]=G[ok];o[ok]=q[ok];lam=np.where(ok,np.maximum(lam*.2,1e-13),np.minimum(lam*4,1e6))
    return X[o<1e-20]
def distinct(Xs):
    out=[]
    for X in Xs:
        C=X@X.T
        if np.abs(C).max()<50 and not any(np.abs(C-D).max()<1e-4*(1+np.abs(C).max()) for D in out): out.append(C)
    return out
def orbits(p,m):
    E=list(I.combinations(range(p),2));seen=set();out=[]
    for M in I.combinations(E,len(E)-m):
        k=min(tuple(sorted(tuple(sorted((g[a],g[b]))) for a,b in M)) for g in I.permutations(range(p)))
        if k not in seen: seen.add(k);out.append(k)
    return E,out
best=None
for p,ms in((5,(9,10)),(6,(11,12,13,14,15))):
  for m in ms:
    E,O=orbits(p,m)
    for M in O:
        S=[e for e in E if e not in M]
        L=rng.normal(size=(p,2));Jm=np.zeros((m,p,2))
        for r,(i,j) in enumerate(S): Jm[r,i]+=L[j];Jm[r,j]+=L[i]
        s=np.linalg.svd(Jm.reshape(m,-1),compute_uv=0)
        if (s>1e-9*s[0]).sum()<2*p-1: continue
        cnt=Counter();pos=0;hits=[]
        for t in range(40 if m>11 else 60):
            L=rng.normal(size=(p,2))*.8;C0=L@L.T;c=np.array([C0[e] for e in S])
            D=distinct(solve(p,S,c)); cnt[len(D)]+=1
            alt=[C for C in D if np.abs(C-C0).max()>1e-3 and (np.diag(C)<np.diag(C0)+.5-.02).all()]
            pos+=bool(alt)
            if alt and m==11:
                for C in alt:
                    sc=np.diag(C).max()
                    if best is None or sc<best[0]: best=(sc,M,L,C)
        print(p,m,'missing',M,'real solutions count:freq',dict(sorted(cnt.items())),'alt with psi>0 when psi0=.5:',pos,flush=True)
print(best and best[1]);
if best:
    np.savez('best.npz',L=best[2],C=best[3],M=np.array(best[1]));print(best[2]);print(best[3])
