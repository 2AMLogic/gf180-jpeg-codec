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

From the repository root, with `<repo>` and `<PDK_ROOT>` filled in and the
route record's DEF decompressed beside `extract-request.json`:

```sh
uvx --from klayout-tools==0.10.18 klt extract extract-request.json --format json
openroad -no_init -exit sdf.tcl
uvx --from klayout-tools==0.10.18 python coupling-cost.py jpeg_codec_top.gds
```

The SPEF and SDF carry a date line, so their hashes do not reproduce.
