import sys
r=[l.split() for l in open(sys.argv[1])]
for lo,hi in ((0,300),(300,600),(600,1000),(1000,1500),(1500,1e9)):
    v=[x for x in r if lo<int(x[1])*int(x[2])<=hi]
    if v: print("obs %5d-%-6s n %4d | missed by >1e-3: 3 starts %4.1f%%  10 starts %4.1f%% | worst %.2f %.2f | s per start mean %.2f max %.2f"%(lo,int(hi) if hi<1e9 else "",len(v),*[100*sum(float(x[j])>1e-3 for x in v)/len(v) for j in (9,11)],*[max(float(x[j]) for x in v) for j in (9,11)],sum(float(x[14]) for x in v)/len(v),max(float(x[14]) for x in v)))
