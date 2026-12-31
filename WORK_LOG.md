# Work Log

Chronological record of merged PRs and closed issues, newest first.
Maintained by the Guide triage role.

## Archives

- [2026-10](work_log/WORK_LOG_2026-10.md)

## Entries

### 2026-12-30

- **PR #441**: fix: isolate smoke flow inputs by invocation
- **PR #440**: fix: use the staged PDK pin throughout the heavylong route
- **PR #439**: refactor: generate the place-and-route netlist from committed inputs
- **Issue #437** (closed): Remove the smoke flow’s newest-netlist copy
- **Issue #424** (closed): Use the staged PDK pin throughout heavylong route submission and execution
- **Issue #377** (closed): Stop committing the 8.5 MB derived P&R netlist; generate it with bind-sram.sh before place-and-route

### 2026-12-29

- **PR #436**: flow: preliminary wire-aware STA of the archived route at the five §10 pairings (#432)
- **PR #433**: chore(loom): resync installed Loom to v0.20.203
- **PR #430**: fix(rtl): reject AC Huffman tables without EOB at commit
- **PR #431**: fix: stop QOI input at the final pixel of each frame
- **Issue #432** (closed): Name the paths that miss timing on the routed codec at the five signoff views
- **Issue #429** (closed): A committed AC table without an EOB code can leave a JPEG frame unable to finish (jc_bitpack)
- **Issue #428** (closed): jc_qoi accepts one pixel byte past the frame's last pixel; a streaming host loses it and the next frame hangs
- **Issue #165** (closed): Verify full synthesis reproduces the committed netlist on a provisioned worker
- **PR #426**: chore(loom): resync installed Loom to v0.20.200

### 2026-12-28

- **PR #425**: chore(loom): resync installed Loom to v0.20.199

### 2026-12-28

- **PR #422**: Record the pinned route’s 99.5 s merge and 7 h 17 min from merge completion to timeout (Part of #31)
- **PR #421**: refactor(flow): move the route klt pin into one version file
- **PR #420**: chore(loom): resync installed Loom to v0.20.196
- **PR #419**: Record the pinned route still running at 14:12Z and rehearse the item-2 envelope path (Part of #31)
- **PR #417**: fix(flow): preflight the pinned route and key the SRAM Liberty for every swept corner (Part of #31)
- **PR #416**: Record the heavylong codec route: routing finishes, the job hits the 8 h cap after writing the GDS (Part of #31)
- **PR #415**: refactor(verify): share the golden fixture loader for odd_100x60 (#412)
- **PR #414**: feat(flow): check a codec route output's claims mechanically (Part of #31)
- **PR #413**: feat(flow): run the codec route on the fleet's heavylong profile (job submitted, collection pending)
- **PR #411**: Run lint's watchdog tests in a disposable flow directory (#403)
- **Issue #418** (closed): Read the route klt pin from one file instead of parsing the worker script
- **Issue #412** (closed): Share the golden fixture loader for odd_100x60
- **Issue #403** (closed): Run lint's watchdog tests in a disposable flow directory

### 2026-12-27

- **PR #410**: Record codec batch route attempts and restore SRAM timing
- **PR #409**: fix(rtl): reset jc_qoi idx so the mapped clear has no unknown input (#408)
- **PR #407**: fix(flow): package the SRAM views with the batch route
- **PR #406**: fix(flow): refuse to regenerate flow/netlist/ under an unpinned klt (#405)
- **PR #404**: docs(flow): record the netlist byte-identity run on a provisioned worker (#165)
- **PR #402**: chore(loom): resync installed Loom to v0.20.192
- **Issue #408** (closed): QOI frame never completes on a generic-gate netlist: unknowns from unreset jc_qoi registers
- **Issue #405** (closed): flow/synthesize.sh does not pin klt: host klt 0.10.14 regenerates a different netlist (−13,998 tie cells)

### 2026-12-26

- **PR #400**: fix(flow): parse each pre-route STA response once for both reports
- **PR #399**: refactor(verify): read the gate-level netlist once for library, fault and digest
- **PR #397**: fix(lint): fail when the jc_bitpack mutant is not the RTL plus its one change
- **PR #394**: chore(loom): resync installed Loom to v0.20.187
- **PR #392**: test(top): bound every host wait so the gate-level inject-fault control reaches a verdict (#390)
- **PR #393**: chore(loom): resync installed Loom to v0.20.186
- **Issue #398** (closed): Parse each pre-route STA response once for provenance and timing summaries
- **Issue #395** (closed): Read the gate-level netlist once for library selection, fault injection and hashing
- **Issue #396** (closed): lint.sh: check that the jc_bitpack mutant is still the RTL plus its one change
- **Issue #389** (closed): Generate the jc_bitpack negative-control mutant at run time instead of committing a copy of the RTL
- **Issue #390** (closed): Gate-level --inject-fault (every xor2_1 to or2_1) does not reach a verdict on netlist 6aa390d0

### 2026-12-25

- **PR #391**: test(top): record the 180-case golden suite on the current netlist and RTL (#382)
- **PR #387**: chore(loom): resync installed Loom to v0.20.184
- **PR #386**: test(top): byte-exact golden cases for odd_100x60 and stalled ports
- **PR #384**: chore(flow): retire the option-C SRAM size-estimate runner
- **Issue #382** (closed): Re-run the 180-case golden suite on the current synthesized netlist before it is routed
- **Issue #383** (closed): Add byte-exact golden cases for odd_100x60 and for stalled input and output ports
- **Issue #380** (closed): Retire the one-off option-C SRAM size-estimate runner (synthesize-optc.sh, sram_stdcell.v); keep its record

### 2026-12-24

- **PR #379**: fix(lint): check the klt top_golden requests against run_stage.py's TOP_SOURCES
- **PR #378**: chore(loom): resync installed Loom to v0.20.176
- **PR #375**: fix: add missing jc_cc_* sources to klt top_golden requests
- **Issue #376** (closed): No check keeps the klt top_golden request source lists in step with run_stage.py's TOP_SOURCES
- **Issue #373** (closed): klt requests omit jc_cc_pipe and its jc_cc_* modules, so negative_control.sh cannot run

### 2026-12-22

- **PR #371**: chore(loom): resync installed Loom to v0.20.165
- **PR #369**: chore(loom): resync installed Loom to v0.20.164

### 2026-12-21

- **PR #368**: docs: refresh encoder verification, timing and route status
- **PR #366**: docs: refresh the roadmap to 2026-12-21
- **Issue #367** (closed): Bring README.md status text and the #4 tracker body in line with main (frame-cycle count, place-and-route state)

### 2026-12-16

- **PR #360**: chore(loom): resync installed Loom to v0.20.144
- **PR #359**: chore(loom): resync installed Loom to v0.20.136

### 2026-12-13

- **PR #357**: chore(loom): resync installed Loom to v0.20.125

### 2026-12-11

- **PR #355**: feat(flow): vendor gf180-sram Liberty and declare macro lib for post-route timing
- **PR #353**: feat(flow): request routed SPEF and SDF with two OpenROAD threads

### 2026-12-10

- **PR #352**: docs(flow): record full-route attempt for #31 (routing exceeds session limit)
- **PR #351**: feat(flow): bind SRAM netlist name to LEF master for place-and-route

### 2026-12-09

- **PR #346**: feat(flow): pin the gf180-sram macro views and declare the SRAM macros in the P&R request; record the name mismatch that still blocks the route

### 2026-12-08

- **PR #349**: chore(loom): resync installed Loom to v0.20.112

### 2026-12-07

- **PR #347**: chore(loom): resync installed Loom to v0.20.108
- **PR #345**: chore(loom): resync installed Loom to v0.20.103
- **PR #343**: chore(loom): resync installed Loom to v0.20.101

### 2026-12-05

- **PR #340**: chore(loom): resync installed Loom to v0.20.92

### 2026-12-04

- **PR #338**: chore(loom): resync installed Loom to v0.20.87

### 2026-12-03

- **PR #332**: chore(loom): resync installed Loom to v0.20.82

### 2026-12-02

- **Issue #322** (closed): Simplify snapshot polling and remove dead code in test_config_header.py
- **PR #323**: perf: read both SRAMs together in config-header snapshots
- **Issue #278** (closed): Remove per-edge rollback history from the frame-cycle sampler
- **PR #324**: refactor(test): drop rollback history from the frame-cycle sampler
- **Issue #279** (closed): Remove the second reset from test_config_errors
- **PR #319**: test: drop the trailing DUT reset from config error checks
- **Issue #315** (closed): Avoid redundant downsampling and double golden encode in diag_odd_size.py
- **PR #321**: perf: reuse chroma planes and golden scans in the odd-size diagnostic
- **Issue #318** (closed): Count frame cycles in the entropy byte collector
- **PR #320**: refactor: count entropy frame cycles in the byte collector
- **PR #313**: test: reuse the verified QOI gradient for the corruption check
- **Issue #286** (closed): Reuse each QOI stage encoding for the golden and decoder checks
- **PR #310**: perf: render only the ODD_SIZES bounding box for scene_fbm cross-check crops
- **Issue #309** (closed): Render only the 104x60 scene_fbm bounding box for odd-size JPEG cross-check crops

### 2026-12-01

- **PR #301**: refactor(verification): hash reference images in memory for gen_images --check
- **Issue #300** (closed): Hash reference images in memory for gen_images --check and avoid double tempdir move
- **PR #293**: chore(loom): resync installed Loom to v0.20.59
- **Issue #295** (closed): Share one packed-byte block-stream helper across colour and grey RTL benches
- **PR #296**: test(rtl): share one packed-byte block-stream helper across the colour and grey benches

### 2026-11-30

- **Issue #289** (closed): Remove colour_convert.v: unused combinational converter duplicated by jc_cc_pipe test
- **Issue #291** (closed): Guide tick hand-composes the WORK_PLAN plan-body region and hand-types its _Generated: stamp
- **PR #288**: chore: resync installed Loom surfaces

### 2026-11-26

- **Issue #282** (closed): Generate only the reference pixels used by the JPEG golden cross-check
- **PR #283**: verification: generate the JPEG cross-check's 27 fixtures directly
- **Issue #277** (closed): Gate-level codec status becomes unknown before the first pixel on current main
- **PR #281**: fix: reset every jc_table_load register so gate status stays known
- **Issue #274** (closed): Require the recorded SRAM error for the pre-route timing negative control
- **PR #280**: fix: accept only the recorded ORD-2013 SRAM error in the pre-route negative control
- **Issue #169** (closed): Land the ratified 13-cycle jc_dct1d datapath and verify it on current main
- **PR #276**: feat(dct): integrate the ratified 13-cycle carry-save datapath

### 2026-11-25

- **PR #218**: record 0014 (proposed): jc_dct1d 13-cycle CSD carry-save datapath, >= 0 ns at every view; candidate RTL stays on the filing branch pending ratification

### 2026-11-20

- **PR #270**: fix: report absent negative slack without claiming a pass in pre-route STA summary
- **Issue #265** (closed): Remove unsupported pass claims from empty pre-route STA findings
- **PR #268**: test(rtl): build the top-bench colour stream from packed RGB
- **Issue #253** (closed): Build the RTL colour test stream directly from packed RGB
- **PR #264**: refactor: share the spec section 4 ref_ycc reference across the colour benches
- **Issue #261** (closed): Share the spec-derived ref_ycc formula across the three RTL benches
- **PR #257**: fix: ignore Loom's Codex account ranking file
- **Issue #255** (closed): gitignore gap: .loom/account-ranking.codex daemon artifact makes check-main-clean.sh exit 3
- **PR #256**: test: assert the dense-fixture contract instead of counting JPEG symbols
- **Issue #254** (closed): Simplify symbol counting in the dense entropy throughput test
- **PR #251**: refactor: define the shared colour arithmetic source list once in run_stage.py
- **Issue #248** (closed): Define the shared colour-stage source list once in the RTL bench runner
- **PR #250**: fix: bind the six missing RTL stage benches in the item-9 inventory
- **Issue #249** (closed): Bind the six missing RTL cocotb test modules in the item-9 inventory
- **PR #247**: test: compile the QOI reference decoder once per test
- **Issue #245** (closed): Compile the QOI reference decoder once per RTL test
- **PR #246**: verification: pin frame-cycle evidence to committed retime 3a19263
- **Issue #238** (closed): Pin the README frame-cycle evidence to a committed RTL revision
- **PR #244**: ci: run both QOI reference checks in lint
- **Issue #242** (closed): Run the QOI golden cross-check in lint and document both modes
- **PR #240**: verification: generate the QOI cross-check's 20 fixtures directly
- **Issue #239** (closed): Generate only the 20 RGB fixtures used by the QOI cross-check

### 2026-11-19

- **Issue #233** (closed): Deferred from #230: move colour_convert.v out of the design source lists (needs item-1 re-attestation)

### 2026-11-18

- **PR #232**: docs(rtl): name jc_cc_pipe as the instantiated converter in the rtl README
- **Issue #230** (closed): Remove colour_convert from design source lists and fix stale README: jc_cc_pipe is the instantiated converter
- **PR #229**: docs(rtl): correct five stale comments and re-pin attestations
- **Issue #227** (closed): Stale/contradictory latency comments in the #132 retime (jc_downsample.v:36, test_colour_pipe.py docstring)
- **PR #226**: rtl: retime the colour path to +6.83 ns by nibble-splitting the window adds (record 0007/0010)
- **Issue #132** (closed): Retime colour_convert: pipeline the RGB-to-YCbCr constant-multiplier sums to the record 0007 depth target
- **PR #223**: ci: run CI and klt signoff on merge_group checks_requested
- **Issue #222** (closed): Merge queue: add the merge_group trigger to the required-check workflow(s)
- **PR #216**: fix: divide quantizer per-block average in float to keep the fractional cycle
- **Issue #215** (closed): test_quantizer: per-block average is floored, losing the fractional cycle against the 0005 §7 budget

### 2026-11-17

- **PR #214**: docs: reattribute the frame-cycles ±1 caveat to the recorded pre-#208 bench
- **Issue #210** (closed): Decision records 0005/0009/0013 carry a present-tense +/-1 caveat that goes stale once the #208 bench fix lands
- **PR #213**: fix: derive smoke and quantizer cycle counts from integer-ps stamps
- **Issue #211** (closed): Two other benches still derive cycle figures from float-ns spans (same class as #208)
- **PR #209**: fix: count frame cycles in integer ps so the count is position-independent
- **Issue #208** (closed): test_top_frame_cycles reports a cycles_to_out_last that shifts by one depending on the test's position in the simulation
- **PR #205**: records: commit the depth-12 frame re-count; say simulated, not measured
- **Issue #197** (closed): Record 0009 follow-ups: re-count the three frame rows on the merged depth-12 tree, and drop 'measured' for two simulated figures
- **PR #202**: test(quant): check the pipelined jc_quant equivalent to jc_quant_core
- **Issue #186** (closed): Quantizer exhaustive proof covers jc_quant_core, which the chip does not instantiate
- **PR #201**: docs: record 0013 replaces the pre-0009 90.2% frame bound with the merged 0005 §7 per-depth rows
- **Issue #196** (closed): Record 0010 still cites the pre-0009 frame bound (90.2% at every depth) against the merged 0005 s7
- **Issue #203** (closed): Reconcile the one-cycle q95 §9 frame-cycle delta: decision records say 1,383,370, the restored bench reports 1,383,369
- **PR #200**: fix: import REG_CMD from cfg_host in the frame-cycle bench
- **Issue #194** (closed): test_top_frame_cycles.py cannot run on main: ImportError REG_CMD from test_top_smoke
- **PR #152**: rtl: pipeline the jc_huff symbol path to close the q95 frame gap
- **Issue #137** (closed): Close the section 9 q95 frame-rate gap: remove jc_huff's per-symbol cycle floor
- **PR #191**: chore(loom): resync installed Loom to v0.19.1306
- **PR #189**: docs: record TMPDIR=/tmp workaround for klt synthesize on dispatch hosts
- **Issue #188** (closed): flow/: record the TMPDIR path-length workaround for klt synthesize runs
- **PR #187**: flow: derive option-C synthesize request from synthesize.json at run time
- **Issue #183** (closed): Derive synthesize-optc request from synthesize.json (copy is stale after quantizer split)
- **PR #179**: fix: fail inventory closure guard on unresolved .py members
- **Issue #172** (closed): check_inventory_closure.py reports OK after checking zero members when run outside the repo root

### 2026-11-16

- **PR #161**: rtl: retime jc_quant_core to a five-stage slice-window pipeline at the measured 0007 depth
- **Issue #133** (closed): Retime jc_quant_core: pipeline the reciprocal-ROM multiply to the record 0007 depth target
- **PR #178**: feat(attest): bind record 0006's evidence script in the item-9 inventory
- **PR #175**: chore(loom): resync installed Loom to v0.19.1302
- **Issue #176** (closed): item-9 inventory does not bind diag_odd_size.py, the script record 0006's evidence rests on
- **PR #174**: flow: record the wedged issue #165 step-1 synthesize rerun attempt (20261116T051447Z)
- **PR #173**: fix: fail lint leg 7 when an index row's decision-record path strips to empty
- **PR #171**: docs: correct stage 1's retime latency pricing to L cycles per MCU, not 6L
- **PR #168**: fix(attest): bind item-9 inventory import closure; pin klt 0.9.2
- **PR #164**: dct: retime jc_dct1d to a 12-cycle vector schedule (record 0007 s4)
- **PR #149**: docs: re-derive 0005 §7 row 4 from the jc_huff FSM floor per record 0008
- **PR #145**: fix: run_tb.py verdicts count executed tests, not filtered-out XML entries
- **PR #143**: docs: correct the stage sampler stop-margin comments in the frame-cycles bench
- **Issue #163** (closed): lint leg 7: an index row whose path strips to empty passes the tracked-file check
- **Issue #160** (closed): Record 0010 §3: the stage-1 latency pricing multiplies L by 6 blocks, but stage 1's row is per-MCU not per-block
- **Issue #154** (closed): Item-9 attestation inventory omits test_top_smoke.py, which the attested golden bench imports
- **Issue #141** (closed): Two wording inaccuracies left by #138: a "measured" slip in spec/README.md and the stage sampler stop-margin comments
- **Issue #136** (closed): Correct record 0005 section 7's Huffman budget row to the counted jc_huff floor
- **Issue #131** (closed): Retime jc_dct1d: pipeline the butterfly/multiply/combine chain to the record 0007 depth target
- **Issue #130** (closed): run_tb.py: a --testcase that matches no test exits 0 and prints "N/N passed" — a filtered run can certify nothing
- **PR #166**: fix(flow): bound every klt call with a process-group watchdog
- **Issue #156** (closed): flow/*.sh have no watchdog: an intermittent yosys/ABC wedge hangs the wrapper unbounded and leaks orphaned yosys-abc

### 2026-11-15

- **PR #162**: fix: strip #anchor and link title from decision-record links in lint leg 7
- **Issue #150** (closed): lint leg 7 false-positives on a decision-record link carrying an #anchor or a link title
- **Issue #159** (closed): item9.inventory.json pins.tools.klt still declares 0.8.0 after decision record 0009 pinned klt 0.9.2
- **PR #128**: refactor: consolidate the cfg address map and port driver into cfg_host.py
- **Issue #124** (closed): Consolidate the configuration address map and host driver duplicated across the three top-level benches
- **PR #158**: docs: record 0010 — measurement-bounded retime depth allowance for colour_convert and jc_quant_core
- **Issue #144** (closed): Record 0007 §4: publish an authorized depth for colour_convert and jc_quant_core, and price the two-stage quant case
- **PR #147**: Pin klt 0.9.2 and refresh the item-1 attestation to the whole-input-set binding
- **Issue #142** (closed): Refresh the item-1 attestation under a pinned klt 0.9.2: the committed 0.8.0 evidence does not bind the design sources (klayout-tools#4764)
- **Issue #155** (closed): yosys 0.67 ABC pass deadlocks on the AWS worker: yosys and yosys-abc block on each other's pipes (any design)
- **Issue #140** (closed): no lint leg asserts spec/README.md indexes every file in spec/decision-records/
- **PR #148**: lint: assert spec/README.md indexes every decision record, both directions
- **Issue #126** (closed): Remove flow/netlist/synth_jpeg_codec_top.run.ys: a committed machine-local duplicate the file itself says not to commit
- **PR #135**: chore(flow): untrack machine-local synth_jpeg_codec_top.run.ys and ignore regenerates

- **Issue #127** (closed): Decide what to do about the pre-route setup shortfall in jc_dct, jc_downsample and jc_quant
- **PR #134**: docs: decide the pre-route setup shortfall response in decision record 0007
- **Issue #112** (closed): Bring README, spec/README and verification/README status text in line with main
- **PR #139**: docs: bring README, spec/README and verification/README status text in line with the tree
- **Issue #119** (closed): Finding: 640 x 480 colour at q95 needs 1,740,070 cycles, 104.4% of the 30 frames/s frame period
- **PR #138**: Count per-stage boundary cycles at 640x480; decision record 0008 corrects the jc_huff budget

### 2026-11-14

- **Issue #115** (closed): Record a synthesis-only size estimate for decision 0004's option C (standard-cell RAM)
- **PR #125**: flow: size the three 256x32 memories in standard cells and record the result
- **Issue #122** (closed): Remove the dead TB constant in run_tb.py: it names the directory #96 deleted and breaks the runner's documented invocation
- **PR #129**: fix(verification): remove the dead TB constant; require --test-dir in run_tb.py
- **Issue #121** (closed): test_top_frame_cycles: the two host-stall counters read back the bench's own writes, so they cannot fail
- **Issue #113** (closed): Count cycles per frame in simulation on the two named 640 x 480 images (spec §9)
- **PR #120**: test: count cycles per frame at 640 x 480 on the two named spec §12 images
- **Issue #114** (closed): Pre-route timing of the synthesized netlist at the five spec §10 views, macros black-boxed
- **PR #123**: flow: time the synthesized netlist pre-route at the five spec §10 views
- **Issue #116** (closed): Consolidate the two identical top-level run_*.py wrappers into run_stage.py's table
- **PR #118**: refactor(verification): fold the two top-level bench wrappers into run_stage.py
- **PR #111**: docs: roadmap as of 2026-11-13

### 2026-11-12

- **PR #107**: Bump Repo Skills 0.25.10 -> 0.26.1

### 2026-11-07

- **PR #105**: Bump Repo Skills 0.25.1 -> 0.25.10

### 2026-11-06

- **PR #103**: verification: run the golden suite on the gate-level netlist
- **Issue #102** (closed): Run the 180-case byte-exact golden suite on the zero-delay gate-level netlist

### 2026-11-05

- **PR #99**: chore: remove smoke_placeholder skeleton superseded by real codec benches
- **Issue #96** (closed): Remove smoke_placeholder skeleton: superseded by real codec benches
- **PR #95**: fix(rtl): reset jc_qoi col/row to remove gate-level X
- **PR #94**: test: add zero-delay gate-level runner for the top-level smoke bench
- **Issue #93** (closed): Gate-level netlist diverges from RTL on the QOI path (status_idle goes X, frame never completes)
- **Issue #89** (closed): Re-run the top-level smoke bench on the synthesized gate-level netlist (zero delay)
- **PR #91**: test: byte-exact top-level golden suite with klt negative control
- **Issue #88** (closed): T1 item 5 (functional half): byte-exact klt functional-verification suite with negative control

### 2026-11-02

- **PR #86**: test: cross-check odd sizes on the host-padded image
- **Issue #59** (closed): golden model differs from libjpeg-turbo on 4:2:0 odd-size image (odd_100x60)

### 2026-10-31

- **PR #82**: Bump Repo Skills 0.24.7 -> 0.25.1

### 2026-10-30

- **PR #61**: docs: diagnose odd-size 4:2:0 libjpeg mismatch and propose padding record

