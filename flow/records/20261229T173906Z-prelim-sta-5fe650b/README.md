# Issue #432 — preliminary wire-aware STA of the archived route at the five §10 pairings, 2026-12-29

**Preliminary.** This record times the December 28 routed implementation
(`../20261228T100121Z-heavylong-route-bcc08f0/`) with *estimated* interconnect
and the five `spec/codec.md` §10 library pairings, to name the paths that miss
the 20 ns clock. It is not signoff, not T1 item 5 evidence, and not a
substitute for #34, which owns the extracted-parasitic five-view STA, decision
0007's matched-path W re-derivation and item 5. Two limits run through every
number: the SRAM views come from reduced-array schematic characterisation
(`flow/README.md`), and the parasitics are a global-route estimate re-derived on
the archived placement, not the original guides (which did not survive) and not
the archived detailed-route wires. Nothing in the routed artifacts, the RTL,
the ratified spec, the clock target or any attestation changed.

## Result

Physical database rebuilt from the archived routed DEF, 20 ns clock on `clk`
with propagated clocks and the saved sweep's constraints (no I/O delays), each
view with the pinned 9-track Liberty and the §10-paired SRAM Liberty. Wire-aware
estimate, main session; slacks in ns. `endpoints` are distinct failing capture
pins (setup and hold counted separately).

| Standard-cell view | SRAM Liberty | Setup worst slack | Setup TNS | Setup endpoints | Hold worst slack | Hold TNS | Hold endpoints | Fmax (MHz) | Saved sweep setup (nominal SRAM) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `ss_125C_3v00` | `ss_125C_2v97` | **−19.9574** | −10971.90 | 2742 | +1.7148 | 0 | 0 | 25.03 | −19.6289 |
| `ss_n40C_3v00` | `ss_n40C_2v97` | **−8.1584** | −1078.26 | 485 | +1.1627 | 0 | 0 | 35.51 | −7.76698 |
| `tt_025C_3v30` | `tt_025C_3v30` | **−0.4281** | −0.5458 | 3 | +0.8646 | 0 | 0 | 48.95 | −0.150298 |
| `ff_n40C_3v60` | `ff_n40C_3v63` | +7.8776 | 0 | 0 | +0.4215 | 0 | 0 | 82.49 | +8.24766 |
| `ff_125C_3v60` | `ff_125C_3v63` | +2.9378 | 0 | 0 | +0.7346 | 0 | 0 | 58.61 | +3.26794 |

Setup misses at the three slow and nominal views, hold is met at all five, and
**one path is the worst setup path at every failing view**: launch
`u_tl/_3968_/Q` (`jc_table_load`), 22 cell stages through the table-load ROM
logic and `jc_sram_arb`, capture `u_m1/u_macro/D[2]` — the table-load write into
SRAM M1. It is also the only group that fails at the nominal view. The full
group tables, per-endpoint lists and detailed reports are in
[`summary.md`](summary.md) and [`summary.json`](summary.json); the sections
below quote them.

Counting rule, applied throughout: a failing endpoint is a distinct capture pin
whose worst path misses the check (`-endpoint_path_count 1`); TNS is the sum of
those worst slacks; so the endpoint list must reconcile with OpenROAD's TNS
metric. It does at every view: `report_check_types -format end` and
`report_checks -format summary` list the same endpoints at the same slacks
(`lists agree` true for setup and hold), the summed slack differs from the TNS
metric by at most 0.044 ns over 2742 endpoints (4-digit rounding), and the
overall worst-path report reproduces the worst-slack metric to 1e-3 ns. A zero
in the tables is a measured zero; `n/a` marks absent coverage.

## Method: how the database and the parasitics were rebuilt

The archived DEF carries placements, rows, tracks, blockages, the PDN and the
detailed-route wires, but no GCell guides (DEF has no guide section), and the
original route ODB was never collected. Three facts decided the method, each
demonstrated in the session logs:

- `estimate_parasitics -global_routing` on the DEF as read refuses with
  `EST-0005` (no guides).
- `global_route` on the DEF as read routes nothing: FastRoute skips nets that
  already carry wires (`Routed nets: 0`, `Total wirelength: 0 um`).
- `set_wire_rc -layer Metal4` — the saved sweep's own line — is inert for the
  global-route estimator in this build: a session with `set_wire_rc -res 0
  -cap 0` reproduces the Metal4 session's slack to the last digit, while a
  session with `set_layer_rc -layer <L> -capacitance 0 -resistance 0` on every
  signal layer does not. The estimator uses the per-layer RC that `read_lef`
  loads from the technology LEF; `set_wire_rc` feeds `-placement` estimates.
  The line is kept for fidelity with the saved scripts and changes nothing
  here.

So the script derives a placement-only DEF by removing every `+ ROUTED` clause
from the NETS section (58,227 clauses; COMPONENTS, PINS, ROWS, TRACKS,
BLOCKAGES, VIAS and the SPECIALNETS sections are byte-identical to the archive:
[`inputs.unrouted.txt`](inputs.unrouted.txt)), reads it with the three LEFs
(technology, 9-track standard cells, `sram_256x32`), destroys the three macro
blockages exactly as the saved route script did before its own `global_route`,
runs `global_route` with `-signal Metal2-Metal5`, restores the blockages, and
estimates. No placement, CTS, detailed route or klt post-merge flow runs.

**The reconstruction reproduces the original global-route state closely.**
Archived route stage (OpenROAD 26Q4-1310, on the CTS database before antenna
repair) against this run (26Q3-1510, on the routed database with the 82 antenna
diodes present):

| | Archived route stage | This reconstruction |
|---|---|---|
| Blockages seen by global route | 18126 | 18126 |
| Clock nets | 985 | 985 |
| Net degree, min / max | 2 / 51 | 2 / 52 |
| Resource table, Metal2–Metal5 | 2169306 / 2424611 / 2025666 / 1217290 | identical |
| Total usage, busiest layer | 5.27 %, 8.60 % | 5.27 %, 8.61 % |
| Extra congestion iterations | 1 | 1 |
| Total wirelength | 4,822,255 um | 4,823,112 um (+0.012 %) |
| Nets routed | 58,227 | 58,227 |
| Via related to pin nodes | 354,779 | 354,896 (+117, the 82 diode pins among them) |

The only input difference is the antenna-diode insertion the original global
route predated, which is also why the maximum degree moved from 51 to 52.
Dropping the three macro blockages before `global_route` changes nothing
(removing them leaves the resource table and the wirelength identical): they
are a thin ring around the macros that already block those GCells.

**Modeled interconnect is nonzero and complete over the signal nets.** The
worst `jc_table_load` path carries 8.34 ns of wire at `tt_025C_3v30`, 11.47 ns
at `ss_n40C_3v00` and 15.94 ns at `ss_125C_3v00` (arrival minus the cell-only
arrival of the same endpoint, below), 34 % of its arrival at all three; all
58,227 two-pin-or-more signal nets received guides in every session, and no
`EST-0026` ("missing route to pin") was logged — against 1,000 or more in the
archived route-stage log, whose STA therefore saw incomplete wire annotation.
What is lost with the original guides: the exact Steiner trees the saved sweep
used, so a per-net RC comparison with the sweep is not possible; the nominal
replay below bounds the effect at the design level.

## Inputs, versions, invocation

| Input | Value |
|---|---|
| Archived record | `flow/records/20261228T100121Z-heavylong-route-bcc08f0` (klt 0.10.13, OpenROAD 26Q4-1310-g98c6045c72, open_pdks `f6eeac7d`) |
| Routed DEF | `jpeg_codec_top.def.gz` → SHA-256 `ee389b90…567cb` (recomputed, [`inputs.def.sha256`](inputs.def.sha256)), 98,910,015 bytes |
| Placement-only DEF | derived, SHA-256 in [`inputs.unrouted.txt`](inputs.unrouted.txt); 51,117,952 bytes |
| OpenROAD | `26Q3-1510-g6cb3f2b704`, the repository's Docker wrapper at `openroad/orfs@sha256:bb7f3169…` — **a different build from the archived 26Q4-1310** |
| PDK | `gf180mcuD`, open_pdks `f6eeac7dad085ffcc829ccfd721f7b4ce39edcf7` (the pin, `flow/pdk.env`) |
| Libraries | `gf180mcu_fd_sc_mcu9t5v0__<view>.lib` for each view; `sram_256x32__{ss_125C_2v97, ss_n40C_2v97, tt_025C_3v30, ff_n40C_3v63, ff_125C_3v63}.lib`, each read once (the saved scripts read the nominal SRAM view three times and logged two `STA-1140` duplicate-library warnings) |
| Constraints | `create_clock -name clk -period 20.0 [get_ports clk]`, `set_propagated_clock [all_clocks]`, nothing else in the main and cell-only sessions |
| Hashes | every Liberty, LEF and saved script in [`versions.txt`](versions.txt) |
| Host | dispatch worker `loom-worker-N`, 16 vCPU shared, 2 OpenROAD threads per session, sessions sequential |

Invocation, from the repository root (`flow/sta-postroute-estimate.sh --help`
in the header; `--list-views` prints the pairings; `--only <view>` and `--out
DIR` narrow a rerun):

```sh
flow/sta-postroute-estimate.sh
```

Wall time 8 min 12 s for all five views (15 OpenROAD sessions, about 20 s each
to read the DEF, route and report, plus the cell-only per-endpoint reports).
Scratch lives in `flow/.klt/` (gitignored). The record directory is what the
script wrote; the only hand-written file is this README.

## Coverage

### Paths through the three SRAMs

`find_timing_paths` with one path per endpoint, main session, identical
endpoint counts at all five views (slacks in [`summary.md`](summary.md)):

| Macro | `A*` in | `D*` in | `WEN*` in | `CEN` in | `GWEN` in | `CLK` → `Q` out (setup / hold endpoints) |
|---|---:|---:|---:|---:|---:|---:|
| M0 (`u_m0/u_macro`) | 8 | 32 | **0** | 1 | 1 | 103 / 103 |
| M1 (`u_m1/u_macro`) | 8 | 32 | **0** | 1 | 1 | 254 / 254 |
| M2 (`u_m2/u_macro`) | 8 | 32 | **0** | 1 | 1 | 190 / 190 |

- **Into the SRAMs**: every `A`, `D`, `CEN` and `GWEN` pin is a timed setup and
  hold endpoint. The worst `D` paths are the failing groups above; the worst
  `A*` path fails at `ss_125C_3v00` on M1 (−7.65) and M2 (−7.20).
- **Out of the SRAMs**: clock-to-`Q` is timed on all three macros. The SRAM
  `Q` delay on the worst leaving path is 4.08 / 4.99 / 4.40 ns (M0 / M1 / M2)
  at `tt_025C_3v30` and 6.53 / 7.93 / 7.03 ns at `ss_125C_3v00` on the 2.97 V
  view. **At `ss_125C_3v00` the worst clock-to-`Q` path fails on all three
  macros**: M1 −2.21 ns and M2 −1.13 ns into `u_tl/_3966_/D` (`jc_table_load`),
  M0 −0.13 ns into `u_qoi/_2665_/D` (`jc_qoi`). Those endpoints do not appear
  in an `out_of_sram` group below because their *worst* paths are
  register-launched (`u_tl/_3968_/Q → u_tl/_3966_/D`, −7.36 ns;
  `u_qoi/_2535_/Q → u_qoi/_2665_/D`, −5.12 ns): the per-endpoint counting rule
  hides the SRAM-launched failure behind the worse one. Repairing the
  register-launched paths exposes it. Worst hold through `Q` is +7.39 ns or
  better.
- **`WEN*`: a measured zero, by construction.** All 96 `WEN` bits are driven
  by `gf180mcu_fd_sc_mcu9t5v0__tiel` cells (tie-low, full-word writes), so the
  pins carry no timing arc and no path. Not missing coverage.
- **SRAM to SRAM: a measured zero.** All nine `Q*` → `{A*, D*}` pairs over the
  three macros return zero paths at every view: registers sit between every
  pair. Top-level/IO cases do not arise in the main session (no I/O delays);
  they do in the `io` session, below.
- The SRAM `CLK` nets are CTS leaf nets (`clknet_1_0__leaf_clk` for M0 and M1,
  `clknet_1_1__leaf_clk` for M2), 2–3 pins each.

### Unconstrained ports, paths and pins

Identical at every view, and identical to the saved sweep's constraint set:

- 30 input ports without `set_input_delay`: `cfg_addr[9:0]`, `cfg_valid`,
  `cfg_wdata[7:0]`, `out_ready`, `pix_data[7:0]`, `pix_valid`, `rst_n`.
- 19 output ports without `set_output_delay`: `cfg_ready`, `err_cause[3:0]`,
  `out_data[7:0]`, `out_last`, `out_valid`, `pix_ready`, `status_busy`,
  `status_error`, `status_idle`.
- 20 unconstrained endpoints: those 19 output ports and `u_tl/_4206_/D`. The
  register is reached only from `rst_n` (fanout 20) through `u_tl/_2207_`
  (`inv_1`), `u_tl/place983` and `u_tl/place982` (`buf_8`, fanout 45), the
  synchronous-reset distribution inside `jc_table_load`; with no arrival on
  `rst_n` it has none. Every other register (11,901 in total, 0 unclocked) and
  every SRAM input is a constrained endpoint.
- No min-pulse-width, max-slew or max-capacitance violator at any view (the
  SRAM views constrain `CLK` to 6 ns high / 4 ns low; the clock is 10 / 10).

### Missing timing arcs and model limits

- SRAM Liberty: no pin capacitance, `max_capacitance`, `min_period` or power
  (per the views' own header); `CEN`, `GWEN` and `WEN` carry checks only for the
  characterised polarities, so a reader reports no check for a `CEN` rise
  (setup) or fall (hold) or a `WEN` rise (setup) or fall (hold). The read
  (`!CEN & GWEN`) and write (`!CEN & !GWEN`) arcs are both left active because
  no case analysis is set, as in the saved sweep: pessimistic for both checks.
- The SRAM `Q` outputs carry no pin capacitance of their own and the
  `clk_to_q` table has one input slew and two loads (20 and 100 fF); the worst
  leaving path loads `Q[0]` with 220 fF on M1, beyond the table's last index.
- The SRAM views bracket the standard-cell voltage from outside (2.97 V in the
  ss views, 3.63 V in the ff views) per §10. The effect is visible in the
  table above and in the replay below: at the ss views the paired view is
  0.33–0.39 ns more negative than the saved nominal-SRAM row, at the ff views
  it is 0.33–0.37 ns *more* negative too, so the pairing is not what moves the
  comparison — the reconstruction is.

### Parasitic annotation

Signal and clock nets: global-route estimate, Steiner trees from GCell guides,
per-layer RC from the technology LEF, no coupling, no via resistance beyond the
estimator's model. The 82 antenna diodes are in the database as loads (as they
were in the saved sweep's ODB). Special nets (PDN) are not annotated.

## The failing groups, ranked by required recovery

Group = path type :: launch module -> capture module, from each failing path's
startpoint and endpoint. Required recovery is the largest shortfall over the
views; the signoff view binds every group. Cells are `failing endpoints / worst
slack (ns)`; `0 (met)` is a measured zero.

| Rank | Group | Recovery | Views failing | `ss_125C_3v00` | `ss_n40C_3v00` | `tt_025C_3v30` |
|---:|---|---:|---:|---|---|---|
| 1 | `into_sram :: jc_table_load -> SRAM:M1` | **19.96** | 3 | 40 / −19.96 | 32 / −8.16 | 2 / −0.43 |
| 2 | `into_sram :: jc_table_load -> SRAM:M2` | **19.23** | 3 | 38 / −19.23 | 32 / −7.66 | 1 / −0.05 |
| 3 | `inter_module :: jc_quant -> jc_zigzag` | **16.69** | 2 | 15 / −16.69 | 15 / −5.17 | 0 (met) |
| 4 | `intra_module :: jc_quant -> jc_quant` | **15.09** | 2 | 632 / −15.09 | 396 / −4.02 | 0 (met) |
| 5 | `intra_module :: jc_table_load -> jc_table_load` | 11.52 | 2 | 247 / −11.52 | 10 / −1.76 | 0 (met) |
| 6 | `inter_module :: jc_quant -> jc_huff` | 6.85 | 1 | 95 / −6.85 | 0 (met) | 0 (met) |
| 7 | `intra_module :: jc_qoi -> jc_qoi` | 5.46 | 1 | 41 / −5.46 | 0 (met) | 0 (met) |
| 8 | `intra_module :: jc_dct -> jc_dct` | 5.44 | 1 | 220 / −5.44 | 0 (met) | 0 (met) |
| 9 | `inter_module :: jc_table_load -> jc_cfg_regs` | 5.39 | 1 | 45 / −5.39 | 0 (met) | 0 (met) |
| 10 | `inter_module :: jc_out_mux -> jc_bitpack` | 5.32 | 1 | 40 / −5.32 | 0 (met) | 0 (met) |
| 11 | `intra_module :: jc_header_gen -> jc_header_gen` | 5.07 | 1 | 31 / −5.07 | 0 (met) | 0 (met) |
| 12–21 | `jc_cfg_regs -> jc_downsample` 3.80 (128 ep); `jc_header_gen -> jc_cfg_regs` 3.43; `jc_cfg_regs -> jc_qoi` 3.30 (34); `jc_header_gen -> jc_out_mux` 3.23; `jc_table_load -> jc_huff` 2.47; `jc_dct -> jc_zigzag` 2.11 (1117 ep); `jc_table_load -> jc_sram_arb#4` 1.72; `jc_table_load -> jc_header_gen` 1.56; `jc_cfg_regs -> jc_mb_ctrl` 1.53; `jc_table_load -> jpeg_codec_top` 0.61 | | 1 each | all at `ss_125C_3v00` only | | |

Both `ff` views have no failing group. Attribution rules: an instance path under
`u_m0|u_m1|u_m2/u_macro/` is the SRAM; any other path's first segment maps
through `rtl/jpeg_codec_top.v` (`u_tl` → `jc_table_load`, `u_pack` →
`jc_bitpack`, `u_hdr` → `jc_header_gen`, `u_huff` → `jc_huff`, `u_qoi` →
`jc_qoi`, …; `u_arb0/1/2` → `jc_sram_arb`, `u_m0/1/2` outside `u_macro` →
`jc_sram_wrap`); an instance with no hierarchy separator is `jpeg_codec_top`'s
own glue (eight `dffq_1` and gates from the RTL top's single `always` block;
`_237_/D` is the one such endpoint); a pin with no instance is an IO port
(only in the `io` session). No path was unmapped. Path types: `intra_module`
(launch and capture in one module), `inter_module`, `into_sram`, `out_of_sram`
(none failed as a launch/capture pair at the register endpoints — the
clock-to-`Q` failures above are captured in `jc_table_load`, group 5, and
`jc_qoi`), `sram_to_sram` (zero), `io`.

Hold: no failing group at any view in the main session.

Detailed reports for every failing group's worst path, both checks:
`<view>/main/groups/<group>.<check>.rpt` (`report_checks -format full -fields
{capacitance slew fanout} -digits 4`), each with its launch and capture clock
network delays, per-net fanout, load, slew and incremental delay. The
per-endpoint lists that the group tables summarise are
`<view>/main/paths_{setup,hold}.json` and `viol_*_summary.txt`; the full dump of
every failing path is kept gzip'd as `viol_*_full.rpt.gz` (the `ct_*_end.txt`
files are OpenROAD's own per-endpoint lists). What the reports do not give:
wire delay per net (OpenROAD's full format reports one delay per driver row,
cell plus wire; the wire share is given per path by the cell-only session), and
resistance or coupling (not modelled).

## The three worst groups: sizing and buffering versus pipeline depth

Measurements first, hypotheses labelled. Cell-only = the same endpoint's
arrival with every layer's RC at 0 (pin capacitance only); wire = arrival minus
cell-only.

| Group (binding view `ss_125C_3v00`) | Arrival | Cell-only | Wire | Cell stages | Max fanout | Delay on nets with fanout ≥ 8 | Clock launch / capture |
|---|---:|---:|---:|---:|---:|---:|---|
| 1. `jc_table_load -> SRAM:M1`, `u_tl/_3968_/Q → u_m1/u_macro/D[2]` | 47.01 | 31.07 | 15.94 (34 %) | 22 | 24 | 14.93 of 40.34 | 6.68 / 6.45 (−0.22) |
| 2. `jc_table_load -> SRAM:M2`, `u_tl/_3968_/Q → u_m2/u_macro/D[2]` | 46.18 | 30.81 | 15.37 (33 %) | 22 | 24 | 14.93 of 39.51 | 6.68 / 6.35 (−0.32) |
| 3. `jc_quant -> jc_zigzag`, `u_quant/_5839_/Q → u_zz/_10665_/D` | 42.57 | 35.36 | 7.20 (17 %) | 21 | 17 | 10.61 of 36.16 | 6.41 / 6.52 (+0.12) |

**Groups 1 and 2 share one path.** Both launch from the same `jc_table_load`
flop and share their first 19 stages (the launch `Q` and 18 cells of the
table-load logic, through `u_tl/u_rom/*`); they part at the arbiter
(`u_arb1/_513_`, `_516_` → M1; `u_arb2/_379_`, `_382_` → M2). The
wire/cell ratio of that path is 0.51 / 0.53 / 0.52 at `ss_125C` / `ss_n40C` /
`tt` — within the resolution of this estimate, decision 0007's planning value
W = 0.5. That is an observation for #34's matched-path re-derivation, not the
re-derivation: the parasitics here are estimated, the cell-only reference is
the same database with the wires removed rather than the pre-route netlist, and
the route predates later RTL fixes.

- **Measured**: the path misses **cell-only by 11.1 ns at the signoff view**
  (31.07 ns against the 20 ns clock), and by 1.7 ns at `ss_n40C_3v00`
  (21.68 ns). Clock skew is −0.22 ns, a minor term. The four largest-delay
  nets are a 1× `dffq_1` launch flop driving 24 loads (173 fF, 4.36 ns) and
  three 1×-drive cells (`nand3_1`, `clkinv_1`, `aoi222_1`) with 4–6.5 ns input
  slews; 37 % of the path's delay sits on nets with fanout ≥ 8.
- **Hypothesis, sizing/buffering**: a wire-aware resynthesis (buffering the
  fanout-24 flop output and the fanout-14 / fanout-10 / fanout-11 ROM nets,
  upsizing the 1× drivers) could recover a part of the 15.94 ns wire term.
  It cannot recover the 11.1 ns cell-only shortfall: even with zero wire the
  path needs a register boundary. **Hypothesis, pipeline depth**: one register
  stage inside the table-load write path (the 0007-style split, bit-identical)
  is the response that reaches the signoff view; `jc_table_load` runs at
  configuration time only (record 0005 §2, M1/M2 table writes at 412 bytes), so
  added latency there prices as configuration latency, not per-frame cycles —
  to be confirmed in the follow-up's cycle count.
- The same launch flop feeds group 5 (`jc_table_load` intra, 247 endpoints,
  −11.52, 15 stages, max fanout 44) and groups 9, 16, 18, 19 and 21, so a
  register at `_3968_`'s fanout is the single change with the widest reach.

**Group 3, `jc_quant -> jc_zigzag`**, is a cross-module path the per-module
pre-route STA could not see (0007: "inter-module paths are not covered"): it
leaves `u_quant/_5839_`, passes through nine `jc_huff` cells
(`_1341_`–`_1353_`), returns through `u_quant/_2620_`–`_2625_` and ends in
`u_zz`. **Measured**: cell-only 35.36 ns — **a 15.4 ns cell-only shortfall** —
with wire 7.20 ns (17 %); a 4.18 ns `aoi211_1` fed by a 6.44 ns slew is the
largest term. **Hypothesis**: the depth is logic, not load; buffering recovers
little of a 17 % wire share, and the cell-only shortfall already exceeds the
clock. A register on this boundary is the likely response; record 0007 §4
priced each quantizer latency stage at +6 cycles per block (31.5 % of the
1388.9 budget at 73 cycles/block), so one stage stays well inside budget.
Group 4 (`jc_quant` intra, 632 endpoints, −15.09, cell-only 34.43, wire 6.62,
max fanout 33) carries the largest TNS of any group (−5941 ns) and launches
from the same flop `_5839_`.

Follow-ups filed for triage, each conditional on #34's extracted timing and on
the decision-record process (record 0005 §2 reserves re-porting; 0007 the
register changes): #434 (`jc_table_load`) and #435 (`jc_quant`).

## The five modules decision 0007 left open

Failing setup paths (`endpoints / worst slack, ns`) launched by each module and
captured by it, per view. `0 (met)` is a measured zero.

| Module | Role | `ss_125C_3v00` | `ss_n40C_3v00` | `tt_025C_3v30` | `ff_n40C_3v60` | `ff_125C_3v60` |
|---|---|---|---|---|---|---|
| `jc_bitpack` | launched | 0 (met) | 0 (met) | 0 (met) | 0 (met) | 0 (met) |
| `jc_bitpack` | captured | 40 / −5.32 | 0 (met) | 0 (met) | 0 (met) | 0 (met) |
| `jc_header_gen` | launched | 36 / −5.07 | 0 (met) | 0 (met) | 0 (met) | 0 (met) |
| `jc_header_gen` | captured | 33 / −5.07 | 0 (met) | 0 (met) | 0 (met) | 0 (met) |
| `jc_huff` | launched | 0 (met) | 0 (met) | 0 (met) | 0 (met) | 0 (met) |
| `jc_huff` | captured | 97 / −6.85 | 0 (met) | 0 (met) | 0 (met) | 0 (met) |
| `jc_qoi` | launched | 41 / −5.46 | 0 (met) | 0 (met) | 0 (met) | 0 (met) |
| `jc_qoi` | captured | 75 / −5.46 | 0 (met) | 0 (met) | 0 (met) | 0 (met) |
| `jc_table_load` | launched | 377 / −19.96 | 74 / −8.16 | 3 / −0.43 | 0 (met) | 0 (met) |
| `jc_table_load` | captured | 247 / −11.52 | 10 / −1.76 | 0 (met) | 0 (met) | 0 (met) |

All five miss at the signoff view, four of them only there; only
`jc_table_load` misses anywhere else, and it is the only one that misses at the
nominal view. `jc_bitpack` and `jc_huff` fail as captures of other modules'
launches (`jc_out_mux` and `jc_quant`); their own launches are clean. Against
the pre-route cell-only per-module figures of 2026-11-18 (−1.57 to −4.44 ns at
this view) the wire-aware shortfalls are two to four times larger, on a
different netlist (the archived route, which predates later RTL fixes), so the
two are not a like-for-like comparison — only the direction carries. For
`jc_dct`, which record 0014 closed cell-only, the intra-module group still
misses at `ss_125C_3v00` (220 endpoints, −5.44; cell-only about +0.9, wire 6.32 ns,
W = 0.25 on that path): the W question 0007 left open, for #34.

## Nominal replay against the saved sweep

Tolerance: **0.05 ns** on worst slack (the 4-digit resolution of the saved
metrics is 1e-6 ns; 0.05 ns is a tenth of the nominal shortfall itself).
Replay minus saved, in ns:

| View | Replay setup WS | Saved sweep setup WS (nominal SRAM) | Delta | Replay hold WS | Saved sweep hold WS | Delta | Replay / saved setup TNS |
|---|---:|---:|---:|---:|---:|---:|---|
| `tt_025C_3v30` (the prescribed pairing in both) | −0.4281 | −0.1503 | **−0.2778** | +0.8646 | +0.8564 | +0.0082 | −0.546 / −0.150 |
| `ss_125C_3v00` (saved row used the nominal SRAM) | −19.9574 | −19.6289 | −0.3285 | +1.7148 | +1.6994 | +0.0154 | −10971.9 / −10147.9 |
| `ss_n40C_3v00` (same) | −8.1584 | −7.7670 | −0.3914 | +1.1627 | +1.1522 | +0.0105 | −1078.3 / −904.4 |
| `ff_n40C_3v60` (same) | +7.8776 | +8.2477 | −0.3700 | +0.4215 | +0.4081 | +0.0134 | 0 / 0 |
| `ff_125C_3v60` (same) | +2.9378 | +3.2679 | −0.3301 | +0.7346 | +0.7278 | +0.0067 | 0 / 0 |

**Setup is outside tolerance at every view, hold inside.** The nominal row is
the one that isolates the reconstruction, since its SRAM Liberty is the same in
both runs: −0.28 ns. The cause is the reconstruction, demonstrated three ways:
(1) the delta is the same size and sign at the ff views, where the paired SRAM
view is *faster* than the saved row's, so the Liberty swap is not what moves it;
(2) the global-route state differs from the original only by the antenna-diode
insertion (+0.012 % wirelength, +117 pin vias), and the saved guides themselves
are gone, so per-net RC cannot be matched exactly; (3) this path's slack is
extremely sensitive to wire — the same endpoint swings from +4.04 ns (cell-only
worst) to −0.43 ns with wire — so a 0.012 % change in routed length on a path
whose drivers see 2.6–3.3 ns slews is enough. A fourth contributor cannot be
separated on this host: the OpenROAD build differs (26Q3-1510 against the
archived 26Q4-1310). Constraints are identical (clock and propagation only).
The saved sweep's nominal row has one failing endpoint (TNS = WS); the replay
has three, the other two at −0.07 and −0.05 ns.

**The second nominal baseline**, the route-stage STA (+0.426189 setup, +0.82356
hold, `jpeg_codec_top_route_metrics.json`), differs from the replay by −0.8543
ns setup and +0.0411 ns hold. That session ran `estimate_parasitics
-global_routing` after detailed routing and antenna repair in the same process
and logged 1,000 or more `EST-0026` missing-route warnings — most of its nets
carried pin capacitance only — and it called no `set_wire_rc`. The saved corner
sweep, which read the route ODB fresh and logged no `EST-0026`, is therefore the
baseline with complete wire annotation, and it is the one the replay is
compared against above; the route-stage figure is a third-of-a-microsecond-shy
of the cell-only picture (its +0.43 against the replay's cell-only +4.04 shows
it still had some wire), consistent with partial annotation. The sweep's −0.15
is the figure to carry.

## Cell-only and I/O-constrained sessions

`cellonly`: every layer's RC at 0 (pin capacitance only). `io`: the main
session plus `set_input_delay 2.0` / `set_output_delay 2.0` on the non-clock
ports, the convention of `flow/sta-preroute.sh`.

| View | Session | Setup WS | Setup TNS | Setup endpoints | Hold WS | Hold TNS | Hold endpoints |
|---|---|---:|---:|---:|---:|---:|---:|
| `ss_125C_3v00` | main | −19.9574 | −10971.90 | 2742 | +1.7148 | 0 | 0 |
| `ss_125C_3v00` | cellonly | −11.7069 | −4823.47 | 1108 | +0.3088 | 0 | 0 |
| `ss_125C_3v00` | io | −19.9574 | −11041.50 | 2754 | +1.7148 | 0 | 0 |
| `ss_n40C_3v00` | main | −8.1584 | −1078.26 | 485 | +1.1627 | 0 | 0 |
| `ss_n40C_3v00` | cellonly | −1.5740 | −11.47 | 15 | −0.0044 | −0.0086 | 3 |
| `ss_n40C_3v00` | io | −8.1584 | −1080.56 | 487 | +1.1627 | 0 | 0 |
| `tt_025C_3v30` | main | −0.4281 | −0.5458 | 3 | +0.8646 | 0 | 0 |
| `tt_025C_3v30` | cellonly | +4.0423 | 0 | 0 | −0.2435 | −1.5021 | 9 |
| `tt_025C_3v30` | io | −0.4281 | −0.5458 | 3 | +0.8646 | 0 | 0 |
| `ff_n40C_3v60` | main / cellonly / io | +7.8776 / +10.7410 / +7.8776 | 0 | 0 | +0.4215 / **−0.4648** / +0.4215 | 0 / −6.90 / 0 | 0 / 30 / 0 |
| `ff_125C_3v60` | main / cellonly / io | +2.9378 / +6.3910 / +2.9378 | 0 | 0 | +0.7346 / **−0.3855** / +0.7346 | 0 / −4.01 / 0 | 0 / 18 / 0 |

- Wire costs the design 8.25 ns of worst setup slack at the signoff view
  (−11.71 cell-only → −19.96), 6.58 ns at `ss_n40C`, 4.47 ns at nominal; the
  failing endpoint count more than doubles (1108 → 2742). The pre-route
  figures, which had no wire at all, were the optimistic end by that much.
- **Hold turns negative without wire**: 3 / 9 / 30 / 18 endpoints at
  `ss_n40C` / `tt` / `ff_n40C` / `ff_125C`, all SRAM input pins (`A*` and
  `CEN`; `D*` as well at `ff_n40C`), worst −0.46. The wire
  on the SRAM input nets is what holds those pins today; any repair that
  shortens those nets, or re-buffers them, has to re-check hold on the SRAM
  inputs. The signoff view keeps +0.31 cell-only.
- **I/O paths** (synthetic 2 ns delays, so indicative only): no new failure
  at the `ff` views or on the input side anywhere; at `ss_125C_3v00` twelve
  more endpoints fail — `jc_header_gen → out_last` (−11.02) and `out_data[*]`
  (−6.1 to −8.4), `jc_table_load → status_idle` (−1.82) and `status_busy`
  (−0.96), `jc_qoi → pix_ready` (−0.10); at `ss_n40C_3v00`, `out_last`
  (−1.89) and `out_data[3]` (−0.42). No I/O hold failure. The ratified
  constraint set does not bound these ports; whether it should is a spec
  question, not answered here.

## Limitations

1. Estimated parasitics from a re-derived global route, not the original guides
   and not extracted SPEF; the archived detailed-route wires (3.58 m of routed
   length against the 4.82 m global-route estimate) are not what is being timed.
2. SRAM views from reduced-array schematic characterisation; no SRAM pin
   capacitance; bracketing voltages by construction.
3. A different OpenROAD build from the archived run (26Q3-1510 against
   26Q4-1310); its share of the −0.28 to −0.39 ns replay delta is not separable
   here.
4. The archived route predates the RTL fixes that followed it; the path names
   and shortfalls describe that implementation, not `main`'s netlist.
5. No coupling, no via model beyond the estimator, no power or noise; the
   `cellonly` reference is the same database minus wire, not the pre-route
   netlist, so its W is indicative only.
6. The SRAM-to-SRAM and `WEN` zeros and the single unconstrained register are
   properties of the netlist; the IO figures rest on a synthetic 2 ns delay.

## Files

- `README.md` — this record. `versions.txt` — tool, PDK, git and every input
  hash. `inputs.def.sha256`, `inputs.unrouted.txt` — the archived DEF as
  decompressed and the placement-only DEF as derived.
- `summary.md`, `summary.json` — generated by `flow/sta-postroute-estimate.py`
  from the session outputs: every table above, the per-view group tables, the
  three breakdowns, the SRAM coverage and the unconstrained lists.
- `<view>/main/` — `main.log` (the OpenROAD transcript, including the global
  route's resource and congestion tables), `main.metrics.json` (OpenROAD's own
  metrics: `timing__setup__ws`, `timing__hold__ws`, `timing__setup__tns`,
  `timing__hold__tns`, `clock__skew__setup`, `timing__fmax`,
  `timing__unclocked__registers`), `ct_{setup,hold}_end.txt` (per-endpoint
  lists), `viol_*_summary.txt`, `viol_*_full.rpt.gz` (every failing path in
  full), `worst_{setup,hold}_full.rpt`, `groups/` (the per-group worst paths),
  `paths_{setup,hold}.json`, `sram_m{0,1,2}_{clk_to_q,into_D}_{setup,hold}.rpt`,
  `sram_m{0,1,2}_into_A_setup.rpt`, `check_setup.txt`,
  `unconstrained_summary.txt.gz`, `ct_{min_pulse_width,max_slew,max_capacitance}.txt`
  (empty: no violator).
- `<view>/cellonly/` — the same session with every layer's RC at 0, plus the
  `ep_<endpoint>.<check>.rpt` cell-only reports of every group's worst endpoint.
- `<view>/io/` — the I/O-constrained session.
- Not kept: the OpenROAD logs of the probe sessions that established the three
  facts under *Method*; each is re-established by any run of the script, whose
  `main.log` shows the `Routed nets` and `Total wirelength` lines, and by
  `flow/sta-postroute-estimate.sh --only tt_025C_3v30` with the two `set_wire_rc`
  forms swapped in the generated Tcl.
