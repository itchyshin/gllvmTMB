import sys,collections,statistics as st
d=collections.defaultdict(dict)
for l in sys.stdin:
    if l.startswith("ROW"):
        _,p,s,re,un,w,*x=l.split(); d[(re,un,int(p),s)][w]=x
g=collections.defaultdict(list)
for k,v in d.items():
    if len(v)==4: g[k[:3]].append((k[3],v))
for k in sorted(g):
    c=g[k]; print("REML" if k[0]=="TRUE" else "ML  ","psi" if k[1]=="TRUE" else "no psi","p",k[2],"n",len(c))
    for w in ("shipped","aihalf","expected","observed"):
        z=[(v[w],v["shipped"],s) for s,v in c]; ok=[(a,b,s) for a,b,s in z if a[0]!="NA" and b[0]!="NA"]
        dl=[float(a[1])-float(b[1]) for a,b,s in ok]
        print("   %-9s med %.2fs ratio %.1f [%.1f] err %d conv!=0 %d worse>1e-4 %d better>1e-4 %d range %.1e..%.1e steps %s maxgrad %.0e"%(w,st.median(float(a[0]) for a,b,s in ok),st.median(float(b[0])/float(a[0]) for a,b,s in ok),min(float(b[0])/float(a[0]) for a,b,s in ok),len(z)-len(ok),sum(a[2]!="0" for a,b,s in ok),sum(x>1e-4 for x in dl),sum(x<-1e-4 for x in dl),min(dl),max(dl),st.median(int(a[4]) for a,b,s in ok),max(float(a[3]) for a,b,s in ok)))
