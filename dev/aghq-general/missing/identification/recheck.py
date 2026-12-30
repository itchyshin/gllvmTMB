import itertools, random, math
from fractions import Fraction as F
P=2**31-1
def rank(M):
    M=[r[:] for r in M]; rk=0
    for c in range(len(M[0])):
        pv=next((i for i in range(rk,len(M)) if M[i][c]%P),None)
        if pv is None: continue
        M[rk],M[pv]=M[pv],M[rk]; inv=pow(M[rk][c],P-2,P); M[rk]=[x*inv%P for x in M[rk]]
        for i in range(len(M)):
            if i!=rk and M[i][c]: f=M[i][c]; M[i]=[(x-f*y)%P for x,y in zip(M[i],M[rk])]
        rk+=1
    return rk
p=6; pairs=list(itertools.combinations(range(p),2)); random.seed(5)
Ls=[[(random.randrange(1,P),random.randrange(1,P)) for _ in range(p)] for _ in range(2)]
def row(L,i,j):
    r=[0]*(2*p); r[2*i],r[2*i+1]=L[j]; r[2*j],r[2*j+1]=L[i]; return r
rows=[{q:row(L,*q) for q in pairs} for L in Ls]
tot=bad=0; by={}
for k in range(11,16):
    for G in itertools.combinations(pairs,k):
        tot+=1
        if max(rank([R[q] for q in G]) for R in rows)<2*p-1: bad+=1; by[k]=by.get(k,0)+1
print("patterns",tot,"fail",bad,by)
# second solution for the example: solve by a rank-2 check. Missing 12,13,24,34 (1-based)
L=[(3,0),(-2,-2),(-3,-3),(0,-1),(1,3),(-1,-1)]; S=[[F(a[0]*b[0]+a[1]*b[1]) for b in L] for a in L]
miss=[(0,1),(0,2),(1,3),(2,3)]; T=[r[:] for r in S]
psi=[F(11,2),F(1),F(1),F(1,2),F(3),F(1,3)]
for i in range(6): T[i][i]=S[i][i]+1-psi[i]          # communalities of the alternative
def det3(M,r,c):
    a=[[M[i][j] for j in c] for i in r]
    return a[0][0]*(a[1][1]*a[2][2]-a[1][2]*a[2][1])-a[0][1]*(a[1][0]*a[2][2]-a[1][2]*a[2][0])+a[0][2]*(a[1][0]*a[2][1]-a[1][1]*a[2][0])
# fill each missing entry from the 2x2 block of traits 5,6 (rank two: T_ij = T_iB inv(T_BB) T_Bj)
B=(4,5); d=T[4][4]*T[5][5]-T[4][5]**2; inv=[[T[5][5]/d,-T[4][5]/d],[-T[4][5]/d,T[4][4]/d]]
for i,j in miss:
    T[i][j]=T[j][i]=sum(T[i][B[a]]*inv[a][b]*T[B[b]][j] for a in range(2) for b in range(2))
ok=all(det3(T,r,c)==0 for r in itertools.combinations(range(6),3) for c in itertools.combinations(range(6),3))
psd=all(T[i][i]>=0 for i in range(6)) and all(T[i][i]*T[j][j]-T[i][j]**2>=0 for i,j in pairs)
print("alternative rank two exactly:",ok,"psd:",psd,"S12 true/alt",S[0][1],T[0][1],"psi>0",min(psi)>0,"observed equal",all(T[i][j]==S[i][j] for i,j in pairs if (i,j) not in miss))
r=[[ (L[j][0] if k==2*i else L[j][1] if k==2*i+1 else L[i][0] if k==2*j else L[i][1] if k==2*j+1 else 0)%P for k in range(12)] for i,j in pairs if (i,j) not in miss]
print("local rank at the example",rank(r),"needed 11")
