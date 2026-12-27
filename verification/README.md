# verification

cocotb benches, driven through the runner vendored from
`2AMLogic/gf180-polysynth` (pinned in `/reuse.lock.json`; divergences in
`spec/decision-records/0001-harness-divergence.md`).

## Simulator versions

The pinned toolchain is Icarus Verilog 14.0 and Verilator 5.053 (OSS CAD Suite
2026-09-16), with cocotb 2.1.0. Ubuntu's apt Verilator cannot build cocotb
2.1's shim, so do not use it.

## Cold start

```sh
bash .github/scripts/install-oss-cad-suite.sh      # -> ~/oss-cad-suite
export PATH="$HOME/oss-cad-suite/bin:$PATH"
python3 -m venv .venv && . .venv/bin/activate
pip install cocotb==2.1.0

python3 verification/rtl/run_stage.py top_golden
bash verification/klt/negative_control.sh          # mutant must exit exactly 3
bash .github/scripts/lint.sh
```

`run_tb.py` exit status: `0` all tests passed, `1` the suite ran and a test
failed, `2` the suite did not run (build error, import error, empty results).
A negative control must require exactly `1`.

`run_tb.py` has no default sources, top level, test module or test directory
(record 0001, addenda 2026-11-05 and 2026-11-14). `verification/rtl/run_stage.py`
supplies them from a table keyed by bench name, and is the one way to launch
every bench here:

```sh
python3 verification/rtl/run_stage.py <name> [run_tb.py flags]
```

| Name | Bench | Top level |
|---|---|---|
| `colour` | `test_colour.py` | `colour_tb_top` |
| `colour_pipe` | `test_colour_pipe.py` (#132) | `colour_pipe_tb_top` |
| `downsample` | `test_downsample.py` (#132) | `tb_downsample_top` |
| `dct` | `test_dct.py` (#43) | `jc_dct` |
| `quantizer` | `test_quantizer.py` (#44) | `jc_quant` |
| `config_header` | `test_config_header.py` (#46) | `tb_config_top` |
| `entropy` | `test_entropy.py` | `tb_entropy_top` |
| `qoi` | `test_qoi.py` | `tb_qoi_top` |
| `top_smoke` | `test_top_smoke.py` (#48) | `jpeg_codec_top` |
| `top_golden` | `test_top_golden.py` (#88) | `jpeg_codec_top` |

An unknown name exits `2` with the list above. The one bench outside the
table is the gate-level run `verification/rtl/run_top_smoke_gl.py`, which
carries its own netlist, PDK-pin and fault-injection logic (see below).
`test_top_frame_cycles.py` has no row of its own either: it reuses the
`top_golden` row's sources and top level and is launched with
`--test-module test_top_frame_cycles` (see below).

## Golden JPEG model and libjpeg cross-check

`verification/golden/jpeg_golden.py` is the integer-only, stdlib-only golden
encoder (spec §11, record 0003). From the repo root:

```sh
python3 -m unittest discover -s verification/golden -p 'test_*.py'
python3 verification/golden/crosscheck_libjpeg.py                   # needs Pillow 10.2.0
python3 verification/golden/crosscheck_libjpeg.py --negative-control  # must exit exactly 1
```

The cross-check decodes every golden file in Pillow and compares its
entropy-coded segment with libjpeg-turbo's, for 64 x 48 and 16 x 16 images at
qualities 10, 50, 75 and 95, colour 4:2:0 and grey. Exit `0` all pass, `1` a
case failed, `2` it did not run (Pillow missing or not 10.2.0). Each normal run
appends one timestamped record under `verification/records/`; never edit or
delete an earlier one. The negative control writes none.

## Golden QOI model and qoi.h cross-check

Run both commands from the repository root with a host C compiler (`$CC`,
default `cc`).

```sh
python3 verification/golden/qoi_crosscheck.py                 # expected exit 0
python3 verification/golden/qoi_crosscheck.py --inject-fault  # expected exit 1
```

For each RGB fixture, the normal run compares the Python encoder's output
byte for byte with the vendored `qoi.h` encoder's output and checks that the
C decoder recovers the original pixels. The negative control changes the
Python encoder's index hash so the comparison detects a byte mismatch.

## Entropy stage bench (`verification/rtl/`)

`verification/rtl/test_entropy.py` drives `jc_zigzag -> jc_huff -> jc_bitpack`
(RTL: `rtl/jc_*.v`, ports per decision record 0005) with two `sram_model.v`
instances standing in for M1/M2 and a pass-through stand-in for the quantizer
(`tb_entropy_top.v`). Its integer reference is written from spec section 6
only; Annex K table data comes from the golden module, the worked-example
bytes are pinned in the test.

```sh
python3 verification/rtl/run_stage.py entropy         # icarus; same exit codes as run_tb.py
```

Covers: the section 6 worked example (12 bytes), all-zero block, position 63
non-zero, ZRL runs, `FF 00` stuffing, DC chain across components and frames,
size-10 AC and size-11 DC, output/input/memory back-pressure, and 600 seeded
random blocks. Not covered here: cycle counts against the record 0005 budget
rows, and the byte-exact comparison with the golden encoder (#34).

## Configuration / table-load / header bench (`verification/rtl/`)

`verification/rtl/test_config_header.py` drives `jc_cfg_regs`, `jc_table_load`,
`jc_header_gen` and `jc_out_mux` (top `tb_config_top.v`) with two
`sram_model.v` instances for M1/M2, using its read/write client port and the
`dbg_*` read backdoor. Oracles are
written from spec sections 7, 8 and T.81 Annex C, not from the RTL or the
golden framing code. The configuration address map and the cfg-port driver
(`cfg_write`, `wait_idle`, `configure`, `write_table`, `commit`) live once in
`verification/rtl/cfg_host.py`, shared with the two top-level benches; it
holds no expected-bytes oracle.

```sh
python3 verification/rtl/run_stage.py config_header     # icarus; same exit codes as run_tb.py
python3 verification/rtl/gen_table_rom.py --check  # rtl/jc_table_load_rom.v is current
```

Covers: Annex K reset load (busy until done) and its header, colour/grey/QOI
headers at sizes 1 and 65535, every rejection rule (`ZERO_QUANT`,
`BAD_HUFFMAN` variants, `BAD_CONFIG`, `ADDR_UNMAPPED`, `TABLE_INVALID`),
writes while busy, canonical codes (16-bit code, chain tables, random valid
tables) against an independent Annex C computation, partial commits, and random
memory and output stalls. Not covered: cycle budgets, the golden comparison
(#34). Note the spec section 7 figure 625 B includes `EOI`: the header is 623 B.

## QOI stage bench (`verification/rtl/`)

`verification/rtl/test_qoi.py` drives `jc_qoi` (RTL: `rtl/jc_qoi.v`) on
`sram_model.v`, an M0 model with a write port and the record 0005 A = 2
timing (`tb_qoi_top.v`). `jc_qoi` emits the chunk stream only, so each image
is compared byte for byte with `qoi_golden.qoi_encode(...)[14:-8]`; one test
adds the header and end marker and decodes the result with the vendored
`qoi.h` (`qoi_dec_ref.c`, needs a C compiler).

```sh
python3 verification/rtl/run_stage.py qoi              # icarus; same exit codes as run_tb.py
```

Covers: six image classes (flat, gradient, noise, runs, index hits, DIFF/LUMA
edges), 1-pixel images, runs of 62/63, per-frame index clear with a poisoned
array and back-to-back frames, out_ready/input/M0 back-pressure, and cycles
per pixel on `noise_64x48` (seed 7), whole frame and steady state, against
5.43 (spec §8) and 4 (record 0005 §7). Simulated cycles, not measurements.

## Top-level smoke bench (issue #48)

`verification/rtl/test_top_smoke.py` drives `jpeg_codec_top` (all of
`rtl/`) with `sram_macro_model.v`, a pin-accurate model of the
`gf180-sram` 256 x 32 macro (`CEN`/`GWEN` active low, per-bit `WEN`, one-cycle
read latency). It configures the chip through the configuration port, feeds
block-ordered pixels, and checks: colour (32 x 16, and 20 x 18 with host edge
padding) and grey (16 x 8) output decodes in Pillow 10.2.0 without warning and
has the right size; QOI (12 x 9) decodes with `qoi.h`; and, as a stronger
check than the issue asks for, every output is byte-identical to the golden
encoder (the full item-5 comparison is #34). One colour case runs with
random input and output stalls. Needs cocotb 2.1.0, Pillow 10.2.0 and a C
compiler.

```sh
python3 verification/rtl/run_stage.py top_smoke   # icarus; same exit codes as run_tb.py
```

### Gate-level run (issue #89)

`verification/rtl/run_top_smoke_gl.py` runs the same `test_top_smoke.py`,
unchanged, on the synthesized `flow/netlist/jpeg_codec_top_synth.v` with zero
delay: the PDK cell models of the library the netlist is mapped to (found from
the netlist) from the tree `flow/pdk.env` pins, and `sram_macro_model.v`. It
exits 2 before simulating if the PDK pin does not match.

```sh
python3 verification/rtl/run_top_smoke_gl.py --testcase test_colour_decodes,test_grey_decodes
python3 verification/rtl/run_top_smoke_gl.py --inject-fault --testcase test_grey_decodes   # expect exit 1
python3 verification/rtl/run_top_smoke_gl.py --klt-request OUT --testcase ...             # klt request
```

Four of the five tests pass at gate level on the netlist this run recorded
(`verification/records/20261105T053856Z-24bab41/`, netlist sha256
`871dc5df…` — a netlist no longer in the tree); `test_qoi_decodes` diverges
there (it never finishes) and, with no `--testcase`, the run only ended at
the 4 000 000 cycle cap the bench had at the time, about an hour (the waits
are bounded per frame now, see below). Keep it out of any required job.
That gate-level X was filed as #93 and fixed by PR #95. A second gate-level
startup X (#277: the status pins go unknown at 3.78 us, before any host
write) was traced to registers of `jc_table_load` outside the synchronous
reset; the fix resets them, and the smoke bench's
`test_reset_reaches_known_idle` now fails in seconds at gate level if a
netlist regresses that way. The current netlist (`6aa390d0…`) includes
the depth-13 DCT. It reached known idle at 26.84 µs and matched all 787
golden JPEG bytes in colour case 47. [Gate and RTL results](records/20261126T0320Z-reset-gl-6aa390d/README.md).
On December 25, 2026, all 180 golden cases passed on it at zero delay with the
pinned Icarus 14.0:
[180-case gate run](records/20261225T195029Z-golden-gl-6aa390d/README.md).
The [reset diagnosis](records/20261126T0215Z-reset-gl-c99a0cd/README.md)
compares the failing netlist with the first reset fix (`c99a0cd2…`).
The earlier [180-case gate run](records/20261106T1803Z-golden-gl-e32b0e8/)
covers netlist `e32b0e8b…`, including QOI.

## Top-level golden comparison (issue #88, functional half of T1 item 5)

`verification/rtl/test_top_golden.py` drives `jpeg_codec_top` with
`sram_macro_model.v` (same driver and block ordering as the smoke bench) and
compares every output byte for byte with the golden models
(`jpeg_golden.encode`, `qoi_golden.qoi_encode`). Images come from
`verification/images/gen_images.py`; the sha256 of each generated PPM/PGM is
checked against `SHA256SUMS` before it is encoded. A mismatch is a finding, never
a reason to change the golden model.

Covered (180 cases): all 10 named §12 images at 64 x 48 and 16 x 16 (the CI
sizes) for colour 4:2:0 and grey at qualities 10, 50, 75 and 95 (host-scaled
Annex K, both DQT windows loaded through the configuration port and
committed), and for QOI. Deferred: 640 x 480 (a 180-case sweep at that size
would be hours of simulator time — three 640 x 480 colour rows have their own
bench below, issue #113). `odd_100x60` and
stalled-port runs have their own module (below, issue #383). Cycle counts are
not a result here.

```sh
python3 verification/rtl/run_stage.py top_golden  # icarus; exit 0 pass, 1 test failed, 2 did not run
cd verification/klt
uvx --from "klayout-tools[functional-verification]==0.8.0" klt functional-verification \
    top_golden.request.json -o <outdir>        # klt: 0 pass, 3 a test failed, 1 request/env error
bash verification/klt/negative_control.sh      # mutant with 0xFF stuffing off must exit exactly 3
```

Both request files hand-list the `top_golden` sources, so an `rtl/*.v` added,
removed or renamed leaves them stale and klt dies in elaboration (exit 1).
Lint step 12 (`bash .github/scripts/lint.sh`) compares each file's `sources`,
resolved relative to `verification/klt/`, with `TOP_SOURCES` in
`verification/rtl/run_stage.py`, order included (`negctl/jc_bitpack_nostuff.v`
stands in for `rtl/jc_bitpack.v` in the negative control). When it fails, fix
both request files as its missing/extra lines say and regenerate
`manifests/attest/item9.json`, which pins both files' hashes.

Reports of the committed runs are under `verification/records/`
(append-only): the November 5 pair `top-golden-*.json` and
`top-golden-negctl-*.json` (Icarus 13.0 and cocotb 2.1.0 on the host, not the
pinned Icarus 14.0), and the December 25 run on the current sources
([records/20261225T203443Z-golden-rtl-da3871d](records/20261225T203443Z-golden-rtl-da3871d/README.md), Icarus 14.0 and cocotb 2.1.0). Needs only
cocotb and a simulator; Pillow is not used by this suite.

### Non-MCU size and stalled ports (issue #383)

`verification/rtl/test_top_golden_edge.py` compares the same top with the same
golden models on what the 180-case suite leaves out (33 cases):

- `odd_100x60` in colour and grey at qualities 10, 50 and 95, and in QOI.
  Colour and grey host streams are edge-replicated (spec §2), QOI is raster
  at the true size, and SOF0 must say 100 x 60.
- `noise_max_entropy` 64 x 48 and `odd_100x60`, colour, grey (both q95) and
  QOI, each with no stalls, input gaps, output stalls and both, at seed 383.
  All must equal the golden bytes. Stall cycles are counted from the port
  signals and must be non-zero exactly where a port was stalled.
- A negative control: a zero-padded colour or grey stream must mismatch.

```sh
python3 verification/rtl/run_stage.py top_golden --test-module test_top_golden_edge
# GOLDEN_EDGE_JSON=<path> also writes the per-case bytes, cycles and stall counts
```

`run_top_smoke_gl.py --test-module test_top_golden_edge` selects it for the
gate-level run; no gate-level result is recorded for it. The RTL record,
including a mutant that loses a byte on an output stall, is
`verification/records/20261225T1418Z-golden-edge/`.

### Gate-level golden run (issue #102)

`verification/rtl/run_top_smoke_gl.py --test-module test_top_golden` runs the
same 180-case byte-exact suite against the committed synthesized netlist
`flow/netlist/jpeg_codec_top_synth.v` (zero delay, seed 1, no SDF), instead of
the smoke bench (`--test-module` defaults to `test_top_smoke`, so earlier usage is
unchanged). With `--klt-request OUTDIR` it writes the `klt functional-verification`
request and `netlist.sha256` for a new append-only record under
`verification/records/`; the record README gives the run command, the netlist hash
it covers and the `--inject-fault` negative control (must exit exactly 1). The
script needs cocotb importable: without it the run dies in a traceback that
also exits 1, so a negative control must check for the test summary, not the
exit code alone. A mismatch between gate level and RTL is an RTL/netlist finding;
the golden model is never adjusted.

The current record is
`verification/records/20261225T195029Z-golden-gl-6aa390d/` (netlist `6aa390d0…`,
180 of 180, Icarus 14.0). The suite took 223 min of simulator time on a
shared host that day (66 min of wall time with four groups at once), so it
was split into ten groups selected by test name. Each
group's request is the one `--klt-request` writes plus a `testbench.testcase`
list, and the reports were checked together with
`python3 verification/rtl/golden_coverage.py OUT.json REPORT.json ...`, which
passes only when the reports hold each of the 180 case names exactly once, all
passed and none skipped. An archived request runs from the repository root
with `--base-dir .`. Run `--inject-fault` directly, never through
`--klt-request`: the corrupted netlist lives in a temporary directory that is
removed when the script exits. On this netlist the whole-netlist fault
reaches its verdict in one to two minutes of wall time on a shared host:
`status_idle` stays low after reset and the case fails at its 16 384-cycle
bound (see "Bounds on the host's waits" below, issue #390;
[record](records/20261225T232126Z-inject-fault-6aa390d/README.md)).
`--fault-scope` stays available for a fault limited to one module: limited
to the DCT datapath
(`--inject-fault --fault-scope jc_dct1d`) a JPEG case runs its frame to the
end and fails on the bytes, in about a minute. A scope the case's mode does
not use leaves that case passing, so a scoped control is valid only for a
case that exercises the module.

### Generic-gate run (issue #408)

`verification/rtl/run_generic_gl.py` runs the same benches on a second,
PDK-free mapping: Yosys synthesizes the `TOP_SOURCES` of `run_stage.py`
(`rtl/*.v`, the macro a black box) to generic gates with the deck issue #408
reproduced with (`abc -g AND,NAND,OR,NOR,XOR,XNOR,ANDNOT,ORNOT,MUX`,
flip-flops unmapped) into `verification/rtl/sim_build/generic/`, then
`run_tb.py` runs that netlist with `sram_macro_model.v`. Needs Yosys, cocotb
and a simulator; no PDK and no klt. `--test-module` and `--testcase` are as in
`run_top_smoke_gl.py`; the Yosys version and the netlist's SHA-256 print to
stderr. Keep the default `icarus`: four-state is the point. abc factors the
logic differently from the gf180 mapping, so a register that is never reset
can read unknown here where the netlist of record happens to be clean; that
is how #408 was found after the 180-case gate run had passed. The 20 QOI
cases take about three minutes:

```sh
python3 verification/rtl/run_generic_gl.py --test-module test_top_golden --testcase test_qoi_golden/case=1
```

The record is `verification/records/20261227T200049Z-generic-gl-7ffcef22/`
(before and after the `jc_qoi` `idx` reset). It also notes that
`flow/netlist/jpeg_codec_top_synth.v` (`6aa390d0…`) and the #102 record on it
predate that reset: `flow/synthesize.sh --check` reports `drifted` on the
fixed `rtl/` until the netlist is regenerated.

### Bounds on the host's waits (issue #390)

The top-level benches wait on the design in three places, and each wait is
bounded: a design that never answers fails its case with a message naming
the signal instead of hanging the simulator. At gate level, a few hundred
cycles a second on a shared host, a hang is not a detection. Before this,
`cfg_host.cfg_write` had no bound at all and the other two waits ended only
at 4 000 000 cycles.

| Wait | Bound, in clock cycles | Longest legitimate wait | Margin |
|---|---|---|---|
| `cfg_ready` (`cfg_host.cfg_write`) | 256 | 4 | 64x |
| `status_idle` (`cfg_host.wait_idle`) | 16 384 | 2 681 | 6.1x |
| `out_last` (`Host.run_frame`) | the lesser of 4 000 000 and 4096 + 16 per pixel byte, divided by `1 - max(in_gap, out_gap)` | 22 079 cycles for 6 656 bytes | 5.0x or more |

- `cfg_ready` is low only for one table-word read-modify-write; 4 cycles is
  the longest over the 4 917 writes of `config_header` with its memory
  stalls.
- `status_idle`: the Annex K reset load is the longest, 2 681 cycles; a
  commit is shorter. After the final frame transfer the host starts checking
  for idle on the next clock edge.
- `out_last`: over the 216 frames of the smoke, golden and edge suites on
  `rtl/` whose cycle count the benches log, the least margin is the grey
  `odd_100x60` with output stalls, 22 079 cycles for 6 656 bytes against a
  bound of 110 592. Only the 128- and 256-byte grey frames take more than
  3.44 cycles per pixel byte, and their fixed cost sits inside the slack.
  The three 640 x 480 rows stay under the unchanged ceiling, at 2.7x.

A host that stalls a port on purpose (`in_gap`, `out_gap`: the probability
of holding it closed on a cycle) stretches the frame, so the frame bound,
ceiling included, uses the open fraction of the slower port. Input and output
bytes can transfer on different edges. For the 16 x 8 grey frame at 99% stalls
on both ports (seed 13), the bound is 614 400 cycles and the byte-exact RTL
run takes 33 918. The margins above are against the unscaled bound.

The bound is in cycles, not wall time, so it holds on any host; a stalled
frame now ends in about the time a legitimate frame of its size takes. The
whole-netlist fault keeps `status_idle` low after reset, so the control
fails in `Host.reset`:

```sh
python3 verification/rtl/run_top_smoke_gl.py --inject-fault --test-module test_top_golden \
    --testcase test_colour_golden/case=4
#   AssertionError: timeout: status_idle did not rise within 16384 cycles
#   icarus: 0/1 passed, exit 1
```

`verification/rtl/test_host_bounds.py` pins the contract with no cocotb, no
simulator and no PDK, and lint step 13 runs it. With a stub `cocotb` and
hand-stepped coroutines, a design that never raises `cfg_ready`, `status_idle`
or `out_last` fails after exactly its bound with the signal named, and the
frame bound stays at least 2x above every frame of the committed `edge.json`
and `cycles.json` records. The gate-level control's wall times, the margins
and the RTL suites as run with the bounds are in the
[record](records/20261225T232126Z-inject-fault-6aa390d/README.md).

## Cycles per frame at 640 x 480 (issue #113, spec §9)

`verification/rtl/test_top_frame_cycles.py` is the only bench that counts
cycles per frame at the §9 target size. It drives `jpeg_codec_top` with
`sram_macro_model.v` (same driver and block ordering as the smoke and golden
benches) on three colour 4:2:0 rows at 640 x 480 — `scene_fbm` at q50,
`noise_max_entropy` at q50 and `noise_max_entropy` at q95 — and reports the
cycles from frame start to the `out_last` beat, which is the figure §9 names.

```sh
# from the repository root; writes cycles.json beside the command
FRAME_CYCLES_JSON=$PWD/cycles.json \
  python3 verification/rtl/run_stage.py top_golden --test-module test_top_frame_cycles
# icarus; exit 0 every row in range, 1 a row failed, 2 did not run
```

Why its own module: the 180-case golden suite's committed records rest on a
180/180/0/0 shape, so neither `test_top_golden.py` nor `test_top_smoke.py` is
touched. The one new mechanism is the `out_last` timestamp — `Host.cycles` in
`test_top_smoke.py` is frame start to `status_idle`, a strict superset — so a
`CycleHost` subclass inside the new module times that beat and also pins
`in_gap` / `out_gap` at 0. The host's no-stall freedom is structural there
(`out_ready` held at 1, `pix_valid` held while a byte is pending), and the
DUT side is observed, not assumed (see the per-stage attribution below).

Each row additionally checks the image sha256 against `SHA256SUMS`, that the
pixel stream is exactly 921,600 bytes, that `status_error` is 0, that the
output decodes in Pillow 10.2.0 at (640, 480) mode RGB, and that it is
byte-identical to `jpeg_golden.encode`. A count outside the mechanical range
[921,600, 1,666,667] fails the run as a finding to file, never something to
tune away. Takes about 11 minutes of simulator time for the three rows (the
per-stage sampler's per-edge signal reads slow the simulation ~35%), so it
is deliberately in no CI or required job.

Evidence: `verification/records/20261114T0551Z-frame-cycles-62d88e1/`
(`cycles.json` machine-written by the bench, `report.json` the `klt
functional-verification` verdict). Simulated cycles, never measurements. The
run found that `noise_max_entropy` at q95 needs 1,740,070 cycles, 104.4% of
the 1,666,667-cycle frame period — filed as #119; the §9 target row is met at
the reset-default q50 on both images §9 names.

### Per-stage attribution (issue #119)

The same bench also answers *where the cycles go*. One sampler coroutine
classifies, per clock edge of the frame window (frame start to the
`out_last` beat, inclusive), every stage-boundary handshake of
`jpeg_codec_top` — `pix`, `s2` … `s7`, `bp`, `out`, read as top-level wires,
no RTL change — as stalled (`valid && !ready`), starved (`!valid && ready`),
transferred or idle, plus the `m0_en` / `m1_en` / `m2_en` port occupancy and
the `hf_m1_req && !hf_m1_gnt`, `hf_m2_req && !hf_m2_gnt`,
`qa_pend && !qa_gnt` arbitration-stall counts, all as new machine-written
keys in `cycles.json` (schema_version 2). The two former stall counters —
`out_ready_stall_cycles` and `pix_valid_gap_cycles` — each read back a
signal the bench itself drove one statement earlier and could never fail;
they are replaced by DUT-side observations (`pix_valid && !pix_ready`, real
input backpressure; `out_valid && !out_ready`, 0 by construction here). The
no-stall guarantee itself is unchanged and structural: `out_ready` is held
at 1 and `pix_valid` at 1 while a byte is pending.

Instrumentation is non-intrusive: the three rows' committed cycle and byte
figures reproduce exactly. One measurement-definition note: `cycles_to_out_last`
is the integer-ps span of start-to-beat (issue #208: the earlier float-ns
quotient floored one cycle low on rows carrying accumulated simulator clock
drift, ~1 ps over earlier tests, so the count shifted with the test's
position in the simulation); the sampler records the true integer edge count
(`stage_sample_cycles`) beside it, and the bench asserts the two agree. The
finding:
the binding stage at q95 is **`jc_huff`** (`s6` stalls 1,268,261 of
1,740,071 true cycles, 72.9%; `s7`/`bp`/`out` stalls are ~0), confirming the
predicted 1448.2 cycles/MCU FSM floor within 0.13% and contradicting record
0005 §7's Huffman budget row (952 cycles/MCU, ~2.1 cycles per symbol priced,
against a real ≥4). Arbitration and M1 access time are exonerated. Decision
record `spec/decision-records/0008-huff-cycle-budget.md` disposes of the
finding; evidence in
`verification/records/20261115T0046Z-frame-stages-61644ee/`.
