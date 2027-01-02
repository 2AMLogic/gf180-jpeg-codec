# The supply nets' real Metal1/Metal2.. shapes are not separable without the
# extraction, so use whole layers as the lower net and DEF-like short wires above.
import time,sys,random
import klayout.db as kdb
from klayout_tools.extract_parasitics_neighbours import neighbour_index
ly=kdb.Layout(); ly.read(sys.argv[1]); top=ly.top_cell()
r1=kdb.Region(top.begin_shapes_rec(ly.find_layer(34,0))); r1.flatten()
r2=kdb.Region(top.begin_shapes_rec(ly.find_layer(36,0))); r2.flatten()
polys=[p for p in r2.each()]; random.seed(1); random.shuffle(polys)
K=58000
nets=[kdb.Region() for _ in range(K)]
for i,p in enumerate(polys): nets[i%K].insert(p)
# scattered nets: worst case; also compact nets: one polygon each
for label,ns in (("one-polygon nets",[kdb.Region(p) for p in polys[:K]]),("17-polygon scattered nets",nets)):
    s=time.perf_counter(); near=neighbour_index(ns); t0=time.perf_counter()-s
    s=time.perf_counter(); pos=near(r1,0); t1=time.perf_counter()-s
    s=time.perf_counter(); n=0
    for q in pos[:40]:
        if r1.bbox().overlaps(ns[q].bbox()): o=r1&ns[q]; o.area(); n+=1
    t2=(time.perf_counter()-s)/max(n,1)
    print(f"{label}: index {t0:.1f}s query {t1:.1f}s candidates {len(pos)} per-check {t2*1e3:.0f}ms -> {len(pos)*t2:.0f}s for the item",flush=True)
