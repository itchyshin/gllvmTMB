import numpy as np, itertools as I, random, time
from collections import Counter
P=2**31-1; random.seed(1); rng=np.random.default_rng(1)
def rk(M):
    M=[r[:] for r in M]; r=0
    for c in range(len(M[0])):
        k=next((i for i in range(r,len(M)) if M[i][c]%P),None)
        if k is None: continue
        M[r],M[k]=M[k],M[r]; inv=pow(M[r][c],-1,P); R=M[r]=[x*inv%P for x in M[r]]
        for i in range(r+1,len(M)):
            f=M[i][c]
            if f: M[i]=[(x-f*y)%P for x,y in zip(M[i],R)]
        r+=1
        if r==len(M):break
    return r
def J(L,E,diag=False,zero=float):
    p=len(L);out=[]
    for i,j in E:
        r=[0]*(2*p+(p if diag else 0))
        for k in(0,1): r[2*i+k]+=L[j][k]; r[2*j+k]+=L[i][k]
        out.append(r)
    if diag:
        for i in range(p):
            r=[0]*(3*p); r[2*i]=2*L[i][0]; r[2*i+1]=2*L[i][1]; r[2*p+i]=1; out.append(r)
    return out
def modL(p): 
    L=[[random.randrange(1,P) for _ in(0,1)] for _ in range(p)]; L[0][1]=0; return L
def ranks(p,E,n=3,**k): return max(rk(J(modL(p),E,**k)) for _ in range(n))
def pairs(p): return list(I.combinations(range(p),2))
if __name__=="__main__":
    # drop the L12 column = same rank as gauge free; check both
    for p in range(3,13):
        E=pairs(p); L=modL(p); M=J(L,E); D=J(L,E,diag=True); dr=lambda M:[[x for c,x in enumerate(r) if c!=1] for r in M]
        print(p,'offdiag',rk(M),rk(dr(M)),2*p-1,'full',rk(D),rk(dr(D)),3*p-1)
    for p in(5,6):
        E=pairs(p); perms=list(I.permutations(range(p))); Ls=[modL(p) for _ in range(4)]; tab=Counter();orb={}
        fl=[rng.normal(size=(p,2)) for _ in range(5)]; amb=Counter(); mins=[]
        for m in range(2*p-1,len(E)+1):
            for S in I.combinations(E,m):
                r=max(rk(J(L,S)) for L in Ls); ok=r==2*p-1; tab[m,ok]+=1
                assert rk(J(Ls[0],S,diag=True))==r+p
                s=[np.linalg.svd(np.array(J(L,S),float),compute_uv=0) for L in fl]
                q=[x[2*p-2]/x[0] for x in s]
                if ok: mins.append(min(q))
                for t in(1e-2,3e-3,1e-3,1e-4,1e-8): amb[t]+= q[0]<t
                key=min(tuple(sorted(tuple(sorted((g[a],g[b]))) for a,b in S)) for g in perms) if m<=2*p+3 else None
                orb.setdefault((m,ok,key),0); orb[m,ok,key]+=1
        print(p,sorted(tab.items())); print('fail count, single float draw by threshold',dict(amb),'min ratio among ok',min(mins))
        for k,v in sorted(orb.items(),key=str):
            miss=[e for e in E if e not in k[2]] if k[2] else None
            print(k[0],k[1],'n=',v,'missing',miss, 'mindeg',min(Counter(x for e in k[2] for x in e).get(i,0) for i in range(p)) if k[2] else '')
    rngp=np.random.default_rng(3)
    for p in(10,20,50):
        t=time.time();s=np.linalg.svd(np.array(J(rngp.normal(size=(p,2)),pairs(p)),float),compute_uv=0);print(p,'svd s',time.time()-t,s[2*p-2]/s[0],s[2*p-1]/s[0])
    # zero loading for one trait
    for p in(5,6,7):
        L=modL(p); L[-1]=[0,0]; print('zero trait p',p,'rank',rk(J(L,pairs(p))),'need',2*p-1)
        L=modL(p); 
        for i in range(2,p): L[i][1]=0
        print('  2nd factor on 1 trait: rank',rk(J(L,pairs(p))))
        L[2][1]=7; print('  2nd factor on 2 traits: rank',rk(J(L,pairs(p))))
        L[3][1]=9; print('  2nd factor on 3 traits: rank',rk(J(L,pairs(p))))
    # counting-rule false accepts for p=7..8: random patterns
    def count_ok(p,S):
        if len(S)<2*p-1: return False
        d=Counter(x for e in S for x in e); return all(d[i]>=2 for i in range(p))
    def strong(p,S):  # edge bounds through bipartition: |E inside parts| >=3 for every split, every subset bound
        for m in range(2**(p-1)):
            if sum(((m>>a)^(m>>b))&1==0 for a,b in S)<3: return False
        # deg of every subset T: edges touching T >= 2|T| if complement>=3 nodes
        for m in range(1,2**p):
            k=bin(m).count('1')
            if p-k>=2 and sum(((m>>a)|(m>>b))&1 for a,b in S)<2*k: return False
        return True
    for p in(6,7,8):
        E=pairs(p);c=Counter()
        for _ in range(1500):
            m=random.randint(2*p-1,2*p+2); S=random.sample(E,min(m,len(E))); c[ranks(p,S,2)==2*p-1,count_ok(p,S),strong(p,S)]+=1
        print('p',p,'(rank ok, simple count ok, strong count ok)',dict(c))
