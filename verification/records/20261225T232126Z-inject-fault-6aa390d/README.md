# Gate-level `--inject-fault` control with bounded host waits, issue #390

The whole-netlist negative control of `run_top_smoke_gl.py` (every `xor2_1`
replaced by `or2_1` in a temporary copy of the netlist) reached no verdict on
netlist `6aa390d0…`: `cfg_host.cfg_write` waited `while True` on `cfg_ready`,
and the top-level driver's other waits ended only at 4 000 000 cycles, about
an hour a case at gate level. This record is the control run with every wait
of the driver bounded, and the RTL suites under the same bounds. All cycle
figures are simulated. Wall-clock figures are from a shared host and say how
long a verdict took that day, nothing about the design.

- Design: `rtl/` and `flow/netlist/jpeg_codec_top_synth.v` are unchanged
  (netlist sha256
  `6aa390d0340fb57f977a7a89c1d8508e0e3d087ccd9664c252f6ac4108acb69c`, the file
  on `main` at `cc74f92`). Golden models, image hashes and earlier records
  are unchanged.
- Benches: `verification/rtl/cfg_host.py`, `test_top_smoke.py`,
  `test_top_golden.py`, `test_top_frame_cycles.py` and the new
  `test_host_bounds.py`; their sha256 as run, with the sources', is in
  `sha256.txt`. `test_top_smoke.py` as committed differs from the file of
  the runs in one comment only; its code is unchanged.
- Tools: Icarus Verilog 14.0 (devel) (s20260301-451-gc9ed76463-dirty), the
  pinned OSS CAD Suite 2026-09-16 build; cocotb 2.1.0; Python 3.12.3;
  gf180mcuD at open_pdks `f6eeac7d` as `flow/pdk.env` pins.
- Host: one 16-vCPU shared worker, load average 28 to
  69 during the gate-level runs. `uptime` at each start is in
  the transcript headers. The suite's `vvp` is the suite's `libexec/vvp` with only
  `libvvp.so.1` on `LD_LIBRARY_PATH`, as in the December 25 gate record.

## The bounds

| Wait | Bound, in clock cycles | Longest legitimate wait | Margin |
|---|---|---|---|
| `cfg_ready`, `cfg_host.cfg_write` | 256 | 4 | 64x |
| `status_idle`, `cfg_host.wait_idle` | 16 384 | 2 681 | 6.1x |
| `out_last`, `Host.run_frame` | the lesser of 4 000 000 and 4096 + 16 per pixel byte | 22 079 cycles for 6 656 bytes | 5.0x |

- The bounds are in cycles, so they hold on any host. Each is small enough
  that a stalled design fails in about the time a legitimate case of that
  size takes, and each failure names the signal it waited for.
- `cfg_ready` is low only while `jc_table_load` does a read-modify-write of
  one table word. 4 cycles is the longest wait over the 4 917 writes of
  `config_header` (`rtl-config_header.txt`), which stalls its memories on half
  the cycles; the top-level benches never wait more than 4 for it either.
- `status_idle`: the Annex K reset load is the longest, 2 681 cycles at RTL
  and at gate level; a commit is shorter, and a frame is idle two cycles
  after `out_last`.
- `out_last`: the frame bound is proportional to the pixel stream. Over the
  216 frames of the smoke, golden and edge suites whose cycle count the
  benches log, the least margin is 5.0x: the grey `odd_100x60` image at
  100 x 60 with output stalls, 22 079 cycles for 6 656 bytes against a
  bound of 110 592. Only the 128- and 256-byte grey frames take more than
  3.44 cycles per pixel byte, at most 5.12 (the smoke bench's 16 x 8 grey
  frame: 655 cycles for 128 bytes, a fixed cost the 4096-cycle slack
  covers). The three 640 x 480 rows stay under the unchanged 4 000 000
  ceiling at 2.7x (`frame-cycles.json`: scene_fbm q50 at 1 498 496 cycles,
  noise_max_entropy q50 at 1 498 499 and noise_max_entropy q95 at 1 498 550
  cycles to out_last).

Why these three shapes: `cfg_ready` and `status_idle` have one legitimate
length each, so a fixed bound fits them; a frame's length grows with its
pixels and with stalls on its ports, so a fixed bound is either far too
loose for the CI sizes (the old 4 000 000) or too tight for 640 x 480. The
default fault stays the whole netlist: the fault then reaches control logic
that every mode uses, so the control does not depend on where synthesis put
the XOR cells or on which mode a case runs. A `--fault-scope` limited to
the DCT datapath cannot fail a QOI case.

## Gate-level control

Each command is `python3 verification/rtl/run_top_smoke_gl.py` followed by
the arguments in the first column, from the repository root. "Wall clock"
is compile and run; "test" is cocotb's real time for the test.

| Arguments | Transcript | Wall clock | Test | Verdict | Load |
|---|---|---|---|---|---|
| no fault, `--test-module test_top_golden --testcase test_colour_golden/case=4` | `gl-base-colour4` | 2:12.39 | 88.77 s | 1/1 passed, exit 0 | 59 |
| `--inject-fault --test-module test_top_golden --testcase test_colour_golden/case=4` | `gl-fault-colour4` | 2:44.67 | 129.79 s | 0/1 passed, exit 1 | 69 |
| `--inject-fault --test-module test_top_golden --testcase test_colour_golden/case=64` | `gl-fault-colour64` | 1:35.53 | 74.40 s | 0/1 passed, exit 1 | 57 |
| `--inject-fault --test-module test_top_golden --testcase test_grey_golden/case=4` | `gl-fault-grey4` | 1:17.61 | 58.72 s | 0/1 passed, exit 1 | 49 |
| `--inject-fault --test-module test_top_golden --testcase test_qoi_golden/case=0` | `gl-fault-qoi0` | 1:17.18 | 56.25 s | 0/1 passed, exit 1 | 33 |
| `--inject-fault --testcase test_grey_decodes` (smoke bench) | `gl-fault-smoke-grey` | 1:35.74 | 66.25 s | 0/1 passed, exit 1 | 28 |
| `--inject-fault --testcase test_qoi_decodes` (smoke bench) | `gl-fault-smoke-qoi` | 1:20.39 | 65.74 s | 0/1 passed, exit 1 | 34 |

Every fault run fails the same way, in `Host.reset()`: the fault keeps
`status_idle` low after reset, the reset load never ends, and
`wait_idle` stops at its bound after 16 387 cycles of simulation with
`AssertionError: timeout: status_idle did not rise within 16384 cycles`.
The suite runs and reports `icarus: 0/1 passed`, exit 1. The QOI cases fail
there too, because the reset load serves every mode. Without the fault the
same colour case passes (`gl-base-colour4.txt`).

## Re-run on 2026-12-26

The four golden-suite control commands, run again from the repository root
on the same benches and netlist (`sha256.txt`) and the same tools, with a
load average of 15 to 24 at the starts. Each ended with the same failure,
`status_idle did not rise within 16384 cycles`, and `icarus: 0/1 passed`,
exit 1 (transcripts `rerun-gl-*.txt`).

| Arguments after `--inject-fault --test-module test_top_golden` | Transcript | Wall clock | Test |
|---|---|---|---|
| `--testcase test_colour_golden/case=4` | `rerun-gl-fault-colour4` | 1:08.75 | 50.71 s |
| `--testcase test_colour_golden/case=64` | `rerun-gl-fault-colour64` | 1:00.41 | 44.97 s |
| `--testcase test_grey_golden/case=4` | `rerun-gl-fault-grey4` | 1:02.50 | 48.83 s |
| `--testcase test_qoi_golden/case=0` | `rerun-gl-fault-qoi0` | 1:05.26 | 53.12 s |

The RTL suites under the bounds were run again the same day with the same
result: `top_smoke` 6/6 in 5 s, `config_header` 11/11 in 7 s, the edge suite
33/33 in 2:12 and `top_golden` 180/180 in 3:59 of wall clock.

## RTL suites under the bounds

```sh
python3 verification/rtl/run_stage.py top_smoke
python3 verification/rtl/run_stage.py top_golden
python3 verification/rtl/run_stage.py top_golden --test-module test_top_golden_edge
python3 verification/rtl/run_stage.py config_header
FRAME_CYCLES_JSON=<path> python3 verification/rtl/run_stage.py top_golden \
    --test-module test_top_frame_cycles
```

| Suite | Transcript | Wall clock | Result | Longest wait |
|---|---|---|---|---|
| `top_smoke`: 6 tests, one with input and output stalls | `rtl-top_smoke` | 0:05.24 | 6/6 passed, exit 0 | cfg_ready 1, status_idle 2681 |
| `top_golden`: the 180 byte-exact cases | `rtl-top_golden` | 4:58.05 | 180/180 passed, exit 0 | cfg_ready 4, status_idle 2681 |
| `top_golden --test-module test_top_golden_edge`: 33 cases, `odd_100x60` and stalled ports | `rtl-top_golden_edge` | 3:18.51 | 33/33 passed, exit 0 | cfg_ready 4, status_idle 2681 |
| `config_header`: 11 tests, 4 917 configuration writes with 50% memory stalls | `rtl-config_header` | 0:10.66 | 11/11 passed, exit 0 | cfg_ready 4, status_idle 2681 |
| `top_golden --test-module test_top_frame_cycles`: three 640 x 480 colour rows | `rtl-frame_cycles` | 22:25.89 | 3/3 passed, exit 0 | cfg_ready 4, status_idle 2681 |

`frame-cycles.json` is the frame-cycle bench's own file for this run; its
three rows reproduce the committed record
(`20261126T0054Z-frame-cycles-depth13-c04ef09`, 1 498 496 to 1 498 550
cycles to `out_last`). `config_header` ran with `waits_instrumentation.py`
on `PYTHONPATH`, a wrapper that only counts the driver's waits; the
top-level benches log theirs per case (`longest waits` lines).

## Contract test, no PDK

`python3 verification/rtl/test_host_bounds.py` runs in lint (step 13) with
no cocotb, simulator or PDK (`host-bounds.txt`). With a stub `cocotb` and
hand-stepped coroutines it shows that a design which never raises
`cfg_ready`, `status_idle` or `out_last` fails after exactly its bound with
the signal named, that a design which answers passes, and that the frame
bound stays at least 2x above every frame of the committed `edge.json` and
`cycles.json` records (least margin 2.67x, the 640 x 480 rows). Three
scratch mutants of the driver, applied to a copy and not committed, each
fail it with exit 1: `cfg_write` waiting `while True` again, the frame loop
back on the fixed 4 000 000 cycles, and the frame bound four times looser.

## Reproducing the gate-level control

```sh
. flow/pdk.env                      # exports PDK_ROOT and refuses a tree off the pin
python3 verification/rtl/run_top_smoke_gl.py --inject-fault --test-module test_top_golden \
    --testcase test_colour_golden/case=4
#   AssertionError: timeout: status_idle did not rise within 16384 cycles
#   icarus: 0/1 passed, exit 1
```

Check for the `0/1 passed` line, not the exit status alone: a missing cocotb
also exits 1. `--inject-fault` must be run directly, never through
`--klt-request`; the corrupted netlist lives in a temporary directory.


## Addendum 2026-12-26: review changes to the driver

The sections above describe the driver as of the runs they list. Review then
changed it:

- The frame bound is divided by (1 - `in_gap`)(1 - `out_gap`), so a host that
  stalls on purpose does not fail a correct frame (grey 16 x 8, seed 13,
  `out_gap` 0.95 timed out at 6 144 cycles; it now passes at 6 914).
- Both drivers read the `out_last` handshake from the ports, so a beat on the
  last allowed edge counts whichever coroutine resumes first.
- The per-case `longest waits` log lines are removed: they missed the
  configuration writes made through `cfg_host` directly, and in
  `rtl-top_golden.txt` read cfg_ready 1 where the longest was 4. The maxima
  in this record's tables come from `waits_instrumentation.py`.

`review-rtl.txt` is the changed driver under that instrumentation:
`top_smoke` 6/6, the stalled grey case above 1/1, `top_golden` 180/180, the
edge suite 33/33 and `config_header` 11/11, longest waits cfg_ready 4 and
status_idle 2681. The gate-level control was not re-run; the wait it fails on,
`cfg_host.wait_idle`, is unchanged. The 640 x 480 frame-cycle bench was started on noise_max_entropy q95 and stopped before it finished, for lack of time: the `CycleHost` change is covered by the contract test only.

### Frame sampler recheck

On `85cbb91`, the 16 x 8 grey frame at seed 13 returned all 347 golden
bytes. The stage sampler counted 346 output transfers over 652 clocks. The
driver stopped the sampler on the final transfer edge before it sampled that
edge. With the sampler counting through its own accepted `out_last`, the
same frame recorded 347 transfers over 653 clocks. The final sample and the
output monitor both timestamped the beat at 33 430 ns (Icarus 13.0,
cocotb 2.1.0).

The standalone host contract runs the sampler and output monitor with the
driver. It checks the beat on the deadline with the driver scheduled first
and with the observers scheduled first. Running that test against `85cbb91`
reproduced the missing clock in the driver-first order.

The frame bound now scales with the slower port's open fraction. At 99%
stalls on both ports the same grey frame completed byte-for-byte in 33 918
clocks against a limit of 614 400. With 95% stalls on the output alone it
completed in 6 914 clocks.

The previously failing 640 x 480 `test_noise_max_entropy_q95` case passed
and wrote its frame record. Its 1 498 550 sampled clocks and 360 997 output
transfers matched the timestamp interval and the golden byte count. Every
stage bucket, SRAM occupancy count and arbitration stall count matched the
[depth-13 record](../20261126T0054Z-frame-cycles-depth13-c04ef09/cycles.json).
The driver completed on the beat and observed idle on the following edge
(1 498 551 clocks from frame start).

```sh
python3 verification/rtl/run_stage.py top_golden --test-module test_top_frame_cycles \
    --testcase test_noise_max_entropy_q95
```

### Reviewed benches at 6c0132b

The first block of [sha256.txt](sha256.txt) identifies the sources used for
the original simulations. The last block lists the same 23 paths at
`6c0132be17035eb1500a69ee64c4f6c3e975ea84`, after the driver and sampler
changes. This command checks the snapshot from the repository root when
those source files are checked out.

```sh
record=verification/records/20261225T232126Z-inject-fault-6aa390d
sed '1,/^Reviewed sources at 6c0132b/d' "$record/sha256.txt" | sha256sum --check
```

The final run in [host-bounds.txt](host-bounds.txt) passed all 12 checks on
that revision with Python 3.12.3. The earlier 9-check runs and scratch
mutant results in the same file used the original benches.

On the same revision, all three 640 x 480 cases passed individually with
Icarus 13.0 and cocotb 2.1.0. The sampler counted every golden byte through
the accepted `out_last` edge. The stage counters, SRAM occupancy and
arbitration stalls for each case matched the depth-13 record. The commands,
cycle counts and byte counts are at the end of [rtl-frame_cycles.txt](rtl-frame_cycles.txt).
