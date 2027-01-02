# Issue #31 — OpenRCX on the December 28 routed DEF, a cost probe, 2027-01-02

`klt extract` with `"engine": "openrcx"` wrote a SPEF from the codec's routed
DEF in **24 s**. The step it would stand in for, klt's own
`extract --parasitics` inside `klt place-and-route`, has never returned a SPEF
for this design.

**This is not evidence for any T1 item.** It reads the superseded
[December 28 route](../20261228T100121Z-heavylong-route-bcc08f0/) (netlist
`57dbe8c4…`, not the current `01774401…`), at one corner, on the local OpenROAD
rather than the fleet image's. The committed request still asks for klt's
extraction. Changing that is a decision for the operator, not made here.

## Extraction

klt 0.10.18, OpenROAD `26Q3-1510-g6cb3f2b704`, PDK `open_pdks f6eeac7d`, one
local process on a loaded dispatch worker. Input DEF SHA-256 `ee389b90…`.

| | `rules.openrcx.gf180mcuD.nom` | `rules.openrcx.gf180mcuD.nom.magic` |
|---|---:|---:|
| Wall time | 24.1 s | 75.2 s |
| Nets with parasitics | 58,227 of 72,829 | 58,227 of 72,829 |
| Total net capacitance | 592.2 pF | 941.4 pF |
| Per um of the 3,575,875 um routed | 0.166 fF | 0.263 fF |
| SPEF SHA-256 | `29546a25…` | `6954ce4d…` |

The PDK's LibreLane `config.tcl` selects the unsuffixed file, so that column is
the one used below. The two differ by 59 %. Nothing here says which is closer
to silicon.

**The 14,602 nets without parasitics are all unrouted**: 14,013 have one
terminal and 589 have none (`classify_nets.py`). Every routed net is in the
SPEF.

## Nominal timing and SDF from that SPEF

`klt sta`, `tt_025C_3v30`, 20 ns, propagated clock, SRAM Liberty
`tt_025C_3v30`. The session did not finish (next section), so there is **no
`klt sta` report**. These values are from the sections it printed first.

- SPEF correlation: 58,227 of 58,227 nets, none missing.
- SDF: 49,890,241 bytes, complete, with 32 `CLK`-to-`Q` arcs on each of the
  three SRAMs.
- Setup: worst slack **-8.81 ns**, 70 failing endpoints, TNS -298.75 ns
  (summed from `violations.rpt`). 32 endpoints are at M1, 32 at M2 and 6 in
  the zigzag. Hold: no violation listed.

The same DEF at the same view read -0.43 ns with three failing endpoints in the
[December 29 estimate](../20261229T194847Z-prelim-sta-5fe650b/), and the worst
path starts at the same flop (`u_tl/_3968_`) and ends at the same macro (M1).
What differs is the wire model. That estimate used `set_wire_rc -layer Metal4`,
whose tech LEF entry has an area term only: 0.000277 pF/um² at 0.28 um width is
0.078 fF/um, under half of what OpenRCX extracts. So the pre-extraction slacks
on this design are likely optimistic. #34 owns the measurement of record, and
#434 the path.

## What stopped the STA session

The run was ended at a 560 s limit. All sections up to the minimum-pulse-width
check had printed 2 min 8 s after the first one (`sta-sections.log`). klt then
asks `report_check_types` for every minimum-pulse-width row, and that call had
not returned 7 min later. `census-probe.tcl` timed it alone:

| `-max_count` | 500 | 1,000 | 2,000 | 4,000 |
|---|---:|---:|---:|---:|
| Seconds | 5.2 | 16.3 | 59.4 | 181.9 |

The design has 11,901 clock sinks, two rows each. Filed as
[klayout-tools#12641](https://github.com/2AMLogic/klayout-tools/issues/12641).
It applies to `klt sta` (#34), not to `klt place-and-route`, which does not run
this census.

## A checker bug this exposed

This was the first SDF with the SRAMs in it that `flow/check-route.sh` had been
run on. The DEF is flat, so OpenSTA writes the instance as `u_m0\/u_macro`. The
checker looked for `u_m0.u_macro`, counted no arcs, and would have failed
`sdf_sram_arcs` on a good route. Fixed in the same change.

## Reproduce

From the repository root, with `<PDK_ROOT>` and `<repo>` filled in and the DEF
decompressed beside `extract-request.json`:

```sh
uvx --from klayout-tools==0.10.18 klt extract extract-request.json --format json
python3 -I classify_nets.py jpeg_codec_top.def out/jpeg_codec_top.nom.spef
python3 -I sum_spef.py out/jpeg_codec_top.nom.spef
uvx --from klayout-tools==0.10.18 klt sta sta-request.json --pdk gf180mcuD --format json
```

Run them from the root: this host's `openroad` wrapper mounts only the working
directory and the PDK. `sta-request.json` resolves its paths from `flow/`. The
SPEF and SDF are not committed; both carry a date line, so their hashes do not
reproduce.

## Files

- `extract-request.json`, `extract-report.json`, `extract-report.magic-rules.json`
- `sta-request.json`, `worst-paths.rpt`, `violations.rpt`, `sta-sections.log`
  (container timestamps of each section)
- `census-probe.tcl`, `classify_nets.py`, `sum_spef.py`

Host paths are replaced by `<repo>` and `<PDK_ROOT>`.
