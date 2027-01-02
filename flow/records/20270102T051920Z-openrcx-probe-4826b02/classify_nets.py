import re,sys,collections
d,s=sys.argv[1:]
spef=set(); nm={}
for l in open(s):
    m=re.match(r"\*(\d+) (\S+)$",l)
    if m: nm[m[1]]=m[2].replace("\\","")
    elif l.startswith("*D_NET"):
        k=l.split()[1]; spef.add(nm.get(k[1:],k) if k[0]=="*" else k)
nets={}; cur=None; on=False
for l in open(d):
    if l.startswith("NETS "): on=True; continue
    if l.startswith("END NETS"): break
    if not on: continue
    m=re.match(r"\s*- (\S+)(.*)",l)
    if m: cur=m[1].replace("\\",""); nets[cur]=[0,False,[]]; l=m[2]
    if cur is None: continue
    if "ROUTED" in l: nets[cur][1]=True
    if not nets[cur][1]:
        c=re.findall(r"\( (\S+) (\S+) \)",l); nets[cur][0]+=len(c); nets[cur][2]+=c
miss=[n for n in nets if n not in spef]
print("def",len(nets),"spef",len(spef),"missing",len(miss),"spef not in def",len(spef-set(nets)))
print("missing: (terminals,routed)",collections.Counter((nets[n][0],nets[n][1]) for n in miss).most_common())
print("present, unrouted:",sum(1 for n in nets if n in spef and not nets[n][1]))
print("missing pins",collections.Counter(p for n in miss for _,p in nets[n][2]).most_common(8))
print([ (n,nets[n]) for n in miss if nets[n][0]!=1][:5])
