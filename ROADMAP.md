# Roadmap

`gf180-jpeg-codec` is a baseline JPEG encoder plus a QOI lossless path on the
gf180mcu open PDK, carried from a ratified spec to a routed, verified layout.
The deliverable it is driving toward is T1 on the klayout-tools evidence
checklist (#4): the encoder placed and routed with three `gf180-sram`
256 x 32 macros, DRC and LVS clean, byte-exact against the committed golden
encoders after layout, and timed at the five library views of
`spec/codec.md` §10 against the 50 MHz signoff clock for 640 x 480 at
30 frames/s.

Status as of 2026-12-25, `main` @ `da3871d`. This file orders the work. The
evidence of record is `manifests/gf180-jpeg-codec.signoff.json` (the graded
verdict), the run records under `flow/records/` and `verification/records/`,
and the decision records under `spec/decision-records/`.

## Where it stands

On the README's maturity ladder the block has passed "RTL byte-exact on the
reference image set" and is stopped before "synthesized with timing met": the
logic has been timed before routing, with misses left at the slow, hot view,
and nothing is routed.

Done and evidenced on `main`:

- **Spec**: `spec/codec.md` (ratified 2026-10-17) and the decision records
  indexed in [`spec/README.md`](spec/README.md), now through 0014.
- **Golden models** under `verification/golden/`, cross-checked against
  libjpeg-turbo and the vendored `qoi.h`
  (`verification/records/crosscheck-*.json`).
- **RTL verification.** The 180-case top-level suite passed byte-for-byte
  against the golden models on `jpeg_codec_top`, most recently on December 25
  on `rtl/` at `da3871d`
  ([record](verification/records/20261225T203443Z-golden-rtl-da3871d/README.md),
  #382). Its negative control failed as expected (55 of 180 cases).
- **Gate-level verification (#102, #382).** On December 25, all 180 cases
  passed at zero delay on the current synthesized netlist `6aa390d0…`
  (SHA-256), with the pinned Icarus 14.0.
  [180-case gate run](verification/records/20261225T195029Z-golden-gl-6aa390d/README.md)
  The November 6 run covered the earlier netlist `e32b0e8b…`
  ([record](verification/records/20261106T1803Z-golden-gl-e32b0e8/README.md)).
- **Current netlist.** `flow/netlist/jpeg_codec_top_synth.v` (`6aa390d0…`,
  SHA-256) has 73,127 instances with three black-boxed SRAM macros
  (`flow/netlist/report.json`). On November 26, this netlist reached known
  idle after reset and matched all 787 golden JPEG bytes in colour case 47
  at zero delay. [Reset and case 47 results](verification/records/20261126T0320Z-reset-gl-6aa390d/README.md)
  On December 25 all 180 golden cases passed on it at zero delay (#382).
- **Pre-route timing, cell delays only** (#114, `flow/README.md`). The first
  run missed the 20 ns clock by up to 31.07 ns; record 0007 answered with
  pipelining, and record 0014 (operator ruling, 2026-11-25) with a 13-cycle
  `jc_dct1d` datapath. `jc_dct` now meets setup at all five views, +0.63 ns
  at `ss_125C_3v00` (`flow/records/20261126T000252Z-49ecc4e/`). The last run
  of all twelve modules (`flow/records/20261118T170201Z-55a500a/`) left five
  others negative at that view: `jc_bitpack`, `jc_header_gen`, `jc_huff`,
  `jc_qoi` and `jc_table_load`, between -1.57 and -4.87 ns. No wire
  parasitics, SRAM paths or inter-module paths are in these numbers.
- **Cycles per frame, simulated**: on the 13-cycle tree the three
  640 x 480 colour rows count 1,498,496 to 1,498,550 cycles, 89.9% of the
  1,666,667-cycle frame period, byte-exact on every row
  (`verification/records/20261126T0054Z-frame-cycles-depth13-c04ef09/`).
- **Option C sized** (#115): standard-cell RAM in place of the macros costs
  about 3.77 mm² of extra cell area, measured against the netlist of
  2026-11-14 (`flow/README.md`). Decision 0004 still adopts the macro.
- **Macro views in hand**: `reuse.lock.json` pins `gf180-sram` at `a9c6ebae`
  with the LEF, the GDS and five Liberty views vendored under
  `layout/macros/gf180-sram/`; `flow/place-and-route.json` declares the three
  instances, their Liberty and post-route SPEF and SDF (PRs #346, #353,
  #355), and `flow/bind-sram.sh` renames the macro to the LEF master
  `sram_256x32` for place-and-route (PR #351).

Against the T1 checklist tracked in #4, the committed verdict (klt 0.9.2,
unchanged since 2026-11-26) reads 3 met, 1 not applicable, 7 unmet of 11:

| Item | State | Evidence or blocker |
|---|---|---|
| 1 Design sources | met | `manifests/attest/item1.json` |
| 2 Layout | unmet | #31 |
| 3 DRC clean | unmet | #32, needs #31 |
| 4 LVS clean | unmet | #33, needs #31 |
| 5 Corner verification | unmet | functional half committed but uncited (`manifests/README.md`); STA half is #34 |
| 6 Monte Carlo | not applicable | `manifests/codec-item6-statement.json` |
| 7 Post-layout verification | unmet | #36, needs #31 and #34 |
| 8 Characterization report | unmet | #37, needs #34 and #36 |
| 9 Testbenches shipped | met | `manifests/attest/item9.json` |
| 10 Repo hygiene | met | `manifests/attest/item10.json` |
| 11 Power delivery | unmet | #40, needs #31 and #33 |

No routed GDS exists. The one full-route attempt (2026-12-10, one thread)
passed floorplan, placement and CTS and was killed in detailed routing at a
two-hour session limit (`flow/README.md`, "Full-route attempt").

## Now

1. **#31 Layout: finish the route.** Every blocker named on the issue has
   cleared and its hold was lifted on 2026-12-20 (auto-selected in an
   attended decision round, not an operator ruling). Run `flow/bind-sram.sh`
   to prepare the netlist for a local route. Done when
   `klt place-and-route flow/place-and-route.json` reproduces a committed
   routed GDS, the response reports `power.pdn: true`, and the routed DEF,
   routed Verilog, SPEF and SDF are recorded. The `--check ... --rerun`
   pass must succeed and item 2 must read `met`.
   The run needs a worker that allows more than two hours of detailed
   routing; `flow/README.md` "Cold start" has the invocation and tool pin.
2. **#354, the remainder.** The Liberty is vendored and declared (PR #355).
   The #31 request specifies SDF export at the nominal `tt_025C_3v30` corner.
   Check that the routed SDF contains clock-to-Q arcs for all three SRAMs
   and that the reported slack includes the macro timing.
3. **Bring the status text in line with `main`.** The body of #4 still
   describes the empty tree of 2026-10-17. `README.md` still says the macro
   naming decision is open and place-and-route stops at floorplanning, and
   quotes the 2026-11-20 frame-cycle count rather than the 13-cycle one. No
   issue is filed for either.

## Next

In dependency order once #31 lands, each already filed:

- **#32 DRC** and **#33 LVS** on the routed GDS, then **#40** (`klt erc`
  supply spec). The PDN reach to the macro supply pins has only been read
  off an unrouted DEF (`flow/README.md`); #33 and #40 grade it.
- **#34 Five-view STA** with SPEF and the macro Liberty, cited together with
  the committed functional report so item 5 can grade. It also carries
  record 0014's conditional +6.7 ns target for `jc_dct1d`.
  Decision 0007 defers the pipelining decision for `jc_bitpack`,
  `jc_header_gen`, `jc_huff`, `jc_qoi` and `jc_table_load` until #34
  measures their setup slack with routed interconnect.
  [Decision 0007](spec/decision-records/0007-pre-route-setup-shortfall.md)
- **#36 Post-layout verification** needs the routed Verilog and a slow-view
  SDF from #31 to re-run #34's 180 cases with back-annotated timing.
  **#37** then uses the results for the characterization report (Fmax, area, power).

## Later

- **Does the macro close the access budget?** Record
  `0005-rtl-microarchitecture.md` budgets every SRAM access at 2 cycles, to
  be checked against the macro's Liberty clock-to-Q at the slow views
  (spec §14); the views now exist, so this folds into #34.
- **Stretch row (1280 x 720, 100 MHz).** First question: what Fmax the
  routed target design reaches (#37).
- **Decoders (JPEG and QOI).** Deferred by spec §14 until item 5 closes.
- **Shuttle seat and measured silicon.** The last ladder rungs; no seat is
  recorded in this repository.

## Blocked and waiting

- **#32, #33, #34, #36, #37, #40** wait on #31's routed output, in the order
  above.
- **#165** (full synthesis reproduces the committed netlist) is parked on
  worker qualification. A host passing the check was found on 2026-12-07;
  lifting the park is a Champion or operator step, and an unpinned dispatch
  may land on a host that still fails.
- **Tool pin.** The verdict is graded with klt 0.9.2, while the
  place-and-route cold start pins a klayout-tools commit
  ([klayout-tools#9341](https://github.com/2AMLogic/klayout-tools/pull/9341)).
  Records `0001-pdk-pin.md` and `0009-klt-pin-and-attest-binding.md` still
  read "proposed", pending human ratification.
- **Housekeeping, not design work:** the Repo Skills upgrade (#363, PR #364)
  waits on an upstream installer fix, and #109 is a standing hold digest.

## Not planned

Progressive or arithmetic-coded JPEG, a processor, a camera or display
interface, and designing an SRAM macro in this repo (README scope). Removing
`rtl/colour_convert.v` was closed as not planned (#289, #233).

## Open direction questions

1. The macro name binding on #31 (a scripted rename between synthesis and
   place-and-route) and the lifting of #31's hold were both auto-selected,
   not operator rulings. Does the operator ratify the scripted rename, or
   should the module name change in the RTL and the netlist be
   re-synthesized?
2. Which klayout-tools build is the tool of record for the route and the
   post-route evidence: the commit pinned in `flow/README.md`, or a release
   that contains it, with records `0001-pdk-pin.md` and
   `0009-klt-pin-and-attest-binding.md` ratified at the same time?
3. The vendored SRAM Liberty views come from reduced-array schematic
   characterization and `flow/README.md` calls the resulting SRAM slack
   "indicative". Is STA on these views acceptable evidence for item 5, or
   does item 5 wait for a layout-extracted characterization of the macro?
4. `odd_100x60` and stalled-port runs are byte-exact RTL cases in
   `verification/rtl/test_top_golden_edge.py` (#383), beside the 180-case
   suite. Should the post-layout re-run in #36 include them?
