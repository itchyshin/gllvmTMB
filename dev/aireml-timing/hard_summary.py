import sys,collections
g=collections.defaultdict(list)
for l in open(sys.argv[1]):
    if l.startswith("ROW"):
        h,a,b,c=[x.split() for x in l[3:].split("|")]
        g[("REML" if h[5]=="TRUE" else "ML","psi" if h[6]=="TRUE" else "nopsi")].append((h,a,b,c))
for k,v in g.items():
    ok=[r for r in v if r[1][0]!="NA" and r[2][0]!="NA"]
    d=[float(r[2][0])-float(r[1][0]) for r in ok]
    print(k,"n",len(v),"errors old/new",sum(r[1][0]=="NA" for r in v),sum(r[2][0]=="NA" for r in v),
      "| conv!=0 old/new",sum(r[1][1]!="0" for r in ok),sum(r[2][1]!="0" for r in ok),
      "| new worse >1e-4:",sum(x>1e-4 for x in d),"better:",sum(x< -1e-4 for x in d),"worst %.3f best %.3f"%(max(d),min(d)),
      "| state",dict(collections.Counter(r[2][4] for r in ok)),
      "| median s %.2f %.2f"%(sorted(float(r[1][3]) for r in ok)[len(ok)//2],sorted(float(r[2][3]) for r in ok)[len(ok)//2]))
    m=[r for r in ok if len(r[3])>1 and r[3][0]!="NA"]
    if m:
        best=[min(float(r[i][0]) for i in (1,2,3)) for r in m]
        print("    below best found by >1e-4: old",sum(float(r[1][0])-b>1e-4 for r,b in zip(m,best)),"new",sum(float(r[2][0])-b>1e-4 for r,b in zip(m,best)),"new with 15 starts",sum(float(r[3][0])-b>1e-4 for r,b in zip(m,best)),"of",len(m))
