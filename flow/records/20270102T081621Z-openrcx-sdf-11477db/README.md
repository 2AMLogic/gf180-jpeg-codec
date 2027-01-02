# Issue #31: SPEF and SDF from OpenRCX on the current route, 2027-01-02

On the January 2 routed DEF, OpenRCX wrote a SPEF for every routed net in
**42 s**, and OpenROAD wrote a complete SDF from it in **46 s**. klt's own
extraction had not finished on the same route after about 7 h
([route record](../20270102T000146Z-heavylong-route-9f2bf23/)).

**This is not evidence for any T1 item.** The committed request does not use
this path, and the SPEF and SDF are not committed. It shows that the path works
on the current netlist (`01774401…`). The
[earlier probe](../20270102T051920Z-openrcx-probe-4826b02/) used the superseded
one and never got an SDF from a session that finished.

## Results

One corner, `tt_025C_3v30`, 20 ns clock, propagated, SRAM Liberty
`tt_025C_3v30`, OpenROAD `26Q3-1510-g6cb3f2b704` on a loaded dispatch worker.

| | |
|---|---|
| Input DEF SHA-256 | `8b7f89dc…` |
| SPEF | 58,251 of 72,852 nets, 78,297,602 bytes |
| Nets without parasitics | 14,601, all unrouted: 14,013 with one terminal, 588 with none |
| SDF | 49,846,293 bytes, complete, 32 `CLK`-to-`Q` arcs on each of the three SRAMs |
| Setup | worst **-9.41 ns**, TNS -404.28 ns, 148 failing endpoints |
| Hold | worst +0.56 ns |
| Minimum period | 29.41 ns (34.0 MHz) |

The worst path runs from `u_tl/_4269_` through the table ROM and `u_arb1` to
SRAM M1 (`u_m1/u_macro/D[2]`), the path #434 tracks. The route stage's own
estimate for this corner was +0.97 ns, and its corner sweep read +0.77 ns. The
earlier probe saw the same gap. #34 owns the measurement of record.

## How the SDF was written

`sdf.tcl` reads the DEF, both Liberty files and the SPEF, then runs klt's own
`write_sdf` command (`-divider . -include_typ`). It is a plain OpenROAD script
because `klt sta` does not finish on this design: its minimum-pulse-width census
blocks the report
([klayout-tools#12641](https://github.com/2AMLogic/klayout-tools/issues/12641)).

## Why klt's extraction stalls

`coupling-cost.py` times the calls the stalled phase makes, on the real GDS. The
whole Metal1 layer stands in for a supply net, and Metal2 polygons are grouped
into artificial upper nets. Each row extrapolates from 40 checks.

| Upper nets | Candidates | Per check | One supply net |
|---|---:|---:|---:|
| one polygon each | 54,864 | 68 ms | about 3,760 s |
| about 17 polygons each, scattered | 58,000 | 7,684 ms | about 445,000 s |

Real nets fall between the two. The fleet job spent at least 24,254 s on one
item, which fits, but that process was not profiled and the net is not named in
its log. Filed as
[klayout-tools#12653](https://github.com/2AMLogic/klayout-tools/issues/12653).
`klt place-and-route` cannot select OpenRCX:
[klayout-tools#12654](https://github.com/2AMLogic/klayout-tools/issues/12654).

## Reproduce

Run this from the repository root, in one shell. Stay in the root: the
`openroad` wrapper on the dispatch workers mounts the working directory, and
would not see the checkout from elsewhere. Set `PDK_ROOT` to your own install.

```sh
export PDK_ROOT=$HOME/.ciel          # the directory that holds gf180mcuD/
rec=flow/records/20270102T081621Z-openrcx-sdf-11477db
route=flow/records/20270102T000146Z-heavylong-route-9f2bf23/s00/files/build/pnr/klt
work=flow/.klt/orcx                  # gitignored; sdf.tcl names this path

mkdir -p $work
gunzip -c $route/jpeg_codec_top.def.gz > $work/jpeg_codec_top.def
gunzip -c $route/jpeg_codec_top.gds.gz > $work/jpeg_codec_top.gds
for f in extract-request.json sdf.tcl; do
  sed -e "s|<repo>|$PWD|g" -e "s|<PDK_ROOT>|$PDK_ROOT|g" $rec/$f > $work/$f
done

uvx --from klayout-tools==0.10.18 klt extract $work/extract-request.json --format json > $work/extract-report.json
openroad -no_init -exit $work/sdf.tcl > $work/sdf.log 2>&1
```

`klt extract` resolves the DEF and `out/` beside its request, so the SPEF lands
at `$work/out/jpeg_codec_top.nom.spef`, which is the path `sdf.tcl` reads. The
SDF is written to `$work/jpeg_codec_top_route.sdf`.

The cost probe needs only the GDS and took about 6 minutes:

```sh
uvx --from klayout-tools==0.10.18 python $rec/coupling-cost.py $work/jpeg_codec_top.gds
```

These commands were run from a clean checkout on 2027-01-02, after the results
above were recorded. The SPEF and SDF had the same byte counts, and `sdf.log`
was identical once host paths were masked. With the SPEF moved away, `sdf.tcl`
stopped at `read_spef` with exit 1. The cost probe gave 66 ms and 7,628 ms per
check.

The SPEF and SDF carry a date line, so their hashes do not reproduce.
