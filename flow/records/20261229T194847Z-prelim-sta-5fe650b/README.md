# Preliminary wire-aware STA of the December 28 route

Issue #432. This December 29 replay times the archived routed JPEG codec at
the five library pairings in [spec §10](../../../spec/codec.md). It estimates
signal and clock parasitics from a fresh global route of the archived
placement. The original guides and route ODB were unavailable. The SRAM
Liberty uses reduced-array schematic characterization. Issue #34 owns
extracted-parasitic STA, decision 0007's wire-margin re-derivation and T1
item 5 evidence.

## Results at 20 ns

The main session uses a propagated `clk` and the saved sweep's clock-only
constraints. Setup and hold are counted independently. Each design-wide
endpoint contributes its worst slack once to TNS.

| Standard-cell view | Paired SRAM Liberty | Setup worst slack (ns) | Setup TNS (ns) | Setup endpoints | Hold worst slack (ns) |
|---|---|---:|---:|---:|---:|
| `ss_125C_3v00` | `ss_125C_2v97` | −19.9574 | −10971.90 | 2742 | +1.7148 |
| `ss_n40C_3v00` | `ss_n40C_2v97` | −8.1584 | −1078.26 | 485 | +1.1627 |
| `tt_025C_3v30` | `tt_025C_3v30` | −0.4281 | −0.5458 | 3 | +0.8646 |
| `ff_n40C_3v60` | `ff_n40C_3v63` | +7.8776 | 0 | 0 | +0.4215 |
| `ff_125C_3v60` | `ff_125C_3v63` | +2.9378 | 0 | 0 | +0.7346 |

Hold has zero failing endpoints in all five main sessions. The worst setup
path at each failing view runs from `u_tl/_3968_/Q` through the table ROM and
SRAM arbiter to `u_m1/u_macro/D[2]`. At nominal the two failing launch/capture
groups are `jc_table_load` to M1 (two pins) and to M2 (one pin).

[The generated summary](summary.md) ranks independent launch/capture groups.
It queries each launch hierarchy and then groups the returned paths by
capture. Group counts can overlap when distinct launch sets reach the same
capture pin. The I/O session uses the same independent searches. The detailed setup and hold lists reconcile with OpenROAD's
endpoint counts, worst slacks and TNS. The largest observed TNS residual is
0.0437 ns over 2742 endpoints at four decimal places.

At slow/hot the independent search identifies SRAM-launch failures from all
three macros. M1 and M2 launch into `u_tl/_3966_/D` at −2.2119 and −1.1313 ns.
M0 launches into `u_qoi/_2665_/D` at −0.1251 ns. A worse register-launched
path to each pin accounts for its design-wide endpoint entry. All five
modules named in [decision 0007](../../../spec/decision-records/0007-pre-route-setup-shortfall.md)
have failing paths at slow/hot. `jc_bitpack`, `jc_huff` and `jc_table_load`
also launch failing paths at slow/cold. The summary gives the
distinct capture-pin counts for each launch/capture pair.

## The largest setup misses

Cell-only slack is the slack OpenROAD reports for the matched path with all
interconnect removed: Metal1–Metal5 RC and Via1–Via4 resistance are zero,
leaving pin capacitance only. It uses the reported required time, including
clock and library timing. For the wire comparison, data delay is arrival
minus launch clock insertion, so the difference includes the effect of
interconnect on cell loading and slew. The comparison requires the same data
pins and transitions, including the launch pin and transition. A different
cell-only path or transition is marked unavailable.

| Group and view | Wire-aware slack (ns) | Cell-only slack (ns) | Wire-aware data delay (ns) | Cell-only data delay (ns) | Interconnect effect (ns) |
|---|---:|---:|---:|---:|---:|
| `jc_table_load` → M1, slow/hot | −19.9574 | −4.9014 | 40.3361 | 26.5924 | 13.7437 |
| `jc_table_load` → M2, slow/hot | −19.2305 | −4.6415 | 39.5074 | 26.3324 | 13.1750 |
| `jc_quant` → `jc_zigzag`, slow/hot | −16.6865 | unmatched | 36.1625 | unmatched | unavailable |
| `jc_quant` → `jc_quant`, slow/hot | −15.0856 | −10.6348 | 34.6516 | 30.1373 | 4.5143 |
| `jc_dct` → `jc_dct`, slow/hot | −5.4428 | −1.4290 | 25.2841 | 21.2148 | 4.0693 |
| `jc_table_load` → M1, slow/cold | −8.1583 | +2.6563 | 28.3250 | 18.5036 | 9.8214 |
| `jc_table_load` → M1, nominal | −0.4281 | +7.4259 | 20.6782 | 13.5579 | 7.1203 |

The nominal +4.0017 ns cell-only design worst is a zigzag endpoint. The
table's +7.4259 ns is for the nominal M1 path. The M1 interconnect effect is
34–35% of data delay, with effect to cell-only-delay ratios of 0.52, 0.53 and
0.53 at slow/hot, slow/cold and nominal. The ratio for the cited DCT path is
0.19 at slow/hot. These ratios describe the archived placement with
estimated parasitics and fixed cell sizes. They inform the investigation in
#34, where decision 0007's planning assumption must be re-derived.

**Table-load to M1 and M2.** The two paths share the launch flop and table ROM
before taking different arbiter branches. The slow/hot M1 launch flop
drives 24 loads (0.173 pF and 4.36 ns at its output). The later ROM nets have
fanouts 14, 10 and 11, and several single-drive cells see input slew above
4 ns. Sizing or buffering those nets and registering the default table
write are hypotheses to compare in #434. The cell-only run uses the
original cell sizes, so it gives no bound on the benefit of a resize.
Measure reset/default-load and commit latency if a register changes the
configuration schedule.

**Quantizer to zigzag.** The archived path from `u_quant/_5839_/Q` to
`u_zz/_10665_/D` runs through `s6_data[2]`, `s6_ready` in Huffman and
`s5_ready` in the quantizer. The largest driver arc is about 4.18 ns with
6.44 ns input slew. With interconnect removed, the worst path between the
same two flops takes a different pin sequence and still misses by
−11.6900 ns, so no interconnect delay is stated for this group. That miss
motivates investigating a boundary that cuts the ready chain and preserves
the ready/valid handshake.
An extra arithmetic stage alone may leave that chain intact. A sizing
experiment and a handshake-preserving register boundary remain hypotheses
for #435. [Decision 0012](../../../spec/decision-records/0012-quant-pipeline-depth.md)
prices the five-stage case at 77 cycles/block (462 cycles/MCU). One added
latency cycle per block is six cycles per MCU for the six-block case.
Measure stalls, block and frame cycles, and byte identity for the actual
proposed boundary before adopting that price.

## I/O sensitivity and coverage

I/O-session group counts are every violating capture pin per launch, from the
independent searches. They are not the design-wide winners. At slow/hot, hold
paths from `cfg_addr[0]` reach 42 `jc_cfg_regs` and one `jc_table_load` capture
pin, and M1 launches setup failures into 17 `jc_table_load` pins.

The main and cell-only sessions have 30 non-clock inputs and 19 outputs
without delay. The main `check_setup` also identifies `u_tl/_4206_/D`, driven
through the synchronous-reset distribution from `rst_n`. The I/O session
applies a 2 ns input and output delay to the same port sets at all five
views. Each I/O log records both sets, and each `check_setup.txt` reports
zero missing port delays.

| View | I/O setup endpoints | I/O hold endpoints | I/O worst hold (ns) |
|---|---:|---:|---:|
| `ss_125C_3v00` | 2754 | 643 | −4.2578 |
| `ss_n40C_3v00` | 487 | 443 | −2.5632 |
| `tt_025C_3v30` | 3 | 317 | −1.3289 |
| `ff_n40C_3v60` | 0 | 21 | −0.0519 |
| `ff_125C_3v60` | 0 | 142 | −0.7642 |

The 12 added slow/hot setup endpoints are outputs. The I/O hold failures
include input-launched paths at all five views. The worst slow/hot hold
path launches at `cfg_wdata[5]` and is captured in `jc_cfg_regs`. The 2 ns
delays are a sensitivity case inherited from the pre-route flow. With
clock-only constraints and no interconnect, hold fails at nominal and both fast views
and meets at slow/cold by +0.0008 ns.

All 8 address bits, 32 data bits, `CEN` and `GWEN` are timed setup and hold
endpoints on every SRAM, but not for both polarities. The SRAM views carry no
`CEN` or `WEN` check for a setup rise or a hold fall, so those four cases are
untimed. They also carry no SRAM pin capacitance (nor `max_capacitance`), so
nets into the macro see wire and via load only and their delays are
optimistic. Clock-to-Q coverage is 103, 254 and 190 capture pins on M0, M1
and M2 respectively, for both checks at all five views. All 96 `WEN` bits are
tied low and have zero timed paths. All nine SRAM-to-SRAM pairs return zero
paths. The logs and full reports give the endpoint probes and clock-to-Q
evidence. The SRAM views have limited slew/load sampling.

**Parasitic annotation.** After each view's estimate,
`report_parasitic_annotation -report_unannotated` lists 14,778 unannotated
drivers and no partially annotated driver. By database connectivity, 14,013
are alone on their nets and 765 have no net, so every driver with a connected
load is annotated. The [summary](summary.md) gives the counts per view.

## Reconstruction and replay limits

The [December 28 archive](../20261228T100121Z-heavylong-route-bcc08f0/)
contains the routed DEF and Verilog. On that DEF, the estimator requires
guides and FastRoute skips nets that already have wires. The script derives
a placement-only DEF by removing 58,227 `+ ROUTED` clauses from NETS, retaining
the components, pins, rows, tracks, vias, blockages and power routes. It
briefly removes the three matching macro placement blockages, routes
signals on Metal2–Metal5 and estimates on the resulting guides. Signal and
clock RC use the technology LEF's per-layer values. The cell-only session
zeros the metal layers and the via resistance. The main runs route 58,227 nets and log no
`EST-0026` missing-route-to-pin warnings. The estimates omit coupling and
power-network parasitics.

The nominal corner-sweep comparison uses the same nominal SRAM Liberty
and clock constraints. Replay setup is −0.4281 vs −0.1503 ns (−0.2778 ns)
and hold is +0.8646 vs +0.8564 ns (+0.0082 ns). Setup exceeds the 0.05 ns
replay tolerance. The original sweep used OpenROAD 26Q4-1310 with the
original guides. This replay uses 26Q3-1510 with rebuilt guides. At the
design level, global-route length changes from 4,822,255 to 4,823,112 µm
(+0.0178%). The design-wide total does not measure the RC on the critical
path. The contributions of the guide reconstruction and tool build to
the setup delta remain unresolved. Non-nominal saved rows also used the
nominal SRAM Liberty and serve as context.

The second nominal baseline, the route-stage STA, reports +0.426189 ns
setup and +0.823560 ns hold. The replay deltas are −0.8543 ns and +0.0411 ns.
The route-stage log has at least 1,000 `EST-0026` warnings after antenna
repair. The saved corner sweep logged zero such warnings and is the
primary comparison.

## Reproduction

From the repository root with the pinned GF180 PDK and OpenROAD on PATH:

```sh
flow/sta-postroute-estimate.sh
```

`--list-views` prints the five pairings, `--only VIEW` selects a view, and
`--out DIR` reserves a fresh destination. `--record DIR` selects the route
archive used for both the replay inputs and saved baseline. Relative
paths are resolved from `flow/`. The script writes
[versions and input hashes](versions.txt), the
[archived DEF hash](inputs.def.sha256), the
[derived DEF hash and counts](inputs.unrouted.txt), raw reports and logs, the
[Markdown summary](summary.md) and [structured results](summary.json).

The five views in this record were run as two concurrent `--only` groups and
assembled into one directory; the connectivity classification and the summary
were then run once over all five.

The checked-in text reports and logs have whitespace normalized.
