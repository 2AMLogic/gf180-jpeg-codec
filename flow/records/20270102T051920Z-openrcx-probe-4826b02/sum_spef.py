import sys
g=c=r=tot=0.0; n=0; sec=None
for l in open(sys.argv[1]):
    w=l.split()
    if not w: continue
    if w[0]=="*D_NET": tot+=float(w[2]); n+=1; continue
    if w[0] in("*CAP","*RES","*CONN","*END"): sec=w[0]; continue
    if sec=="*CAP":
        if len(w)==3: g+=float(w[2])
        elif len(w)==4: c+=float(w[3])
    elif sec=="*RES" and len(w)>=4: r+=float(w[3])
print("nets",n,"total",tot,"ground",g,"coupling(both sides)",c,"res",r)
