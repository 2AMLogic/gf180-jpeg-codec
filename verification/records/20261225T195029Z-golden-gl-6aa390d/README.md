# Gate-level golden run on the current netlist, issue #382

The 180-case byte-exact suite `verification/rtl/test_top_golden.py` (colour,
grey and QOI; golden models `jpeg_golden.encode` / `qoi_golden.qoi_encode`)
run against the committed synthesized netlist, zero delay, no SDF, seed 1.

- Netlist: `flow/netlist/jpeg_codec_top_synth.v`, sha256
  `6aa390d0340fb57f977a7a89c1d8508e0e3d087ccd9664c252f6ac4108acb69c`
  (`netlist.sha256`, as written by `run_top_smoke_gl.py --klt-request`; the
  file on `main` at `da3871d`, the same as in the November 26 reset record).
  Every group report repeats it under `environment.sources`.
- Result: **180 of 180 passed, 0 failed, 0 skipped.** `coverage.json` is
  what `verification/rtl/golden_coverage.py` found: the ten group reports
  together hold each of the 180 case names exactly once. Simulated evidence,
  not a measured figure.
- Tools: `klt functional-verification` 0.10.10, Icarus Verilog 14.0 (devel,
  OSS CAD Suite 2026-09-16, the pinned build), cocotb 2.1.0, Python 3.12.3,
  gf180mcuD at open_pdks `f6eeac7d` as `flow/pdk.env` pins.
- Split into ten groups by test name and run four at a time on shared host
  `loom-crew-4`. First start 19:50:29 UTC, last end 20:56:34 UTC
  on 2026-12-25: 1 h 06 min 05 s of wall time. The per-test real times sum
  to 223 min. The November 6 run on `e32b0e8b…` was one
  process for 106 min 42 s.
- No case failed, so there is no finding to file. The golden models and the
  image hashes are unchanged.

| Group | Tests | Per-test real time | Start to end (UTC) |
| --- | --- | --- | --- |
| `colour-0-19` | 20 | 29.4 min | 19:50:29 to 20:20:07 |
| `colour-20-39` | 20 | 27.6 min | 19:52:28 to 20:20:20 |
| `colour-40-63` | 24 | 36.5 min | 19:52:13 to 20:28:56 |
| `colour-64-71` | 8 | 20.3 min | 20:29:01 to 20:49:35 |
| `colour-72-79` | 8 | 14.3 min | 20:20:09 to 20:34:41 |
| `grey-0-39` | 40 | 37.6 min | 19:51:58 to 20:29:44 |
| `grey-40-63` | 24 | 26.4 min | 20:20:25 to 20:47:04 |
| `grey-64-71` | 8 | 9.1 min | 20:47:07 to 20:56:34 |
| `grey-72-79` | 8 | 11.5 min | 20:29:46 to 20:41:31 |
| `qoi-0-19` | 20 | 10.0 min | 20:41:33 to 20:52:04 |

## Reproducing

Each group directory holds the request as run (`request.json`) and the klt
report (`report.json`); `run.txt` is the result table from the transcript with
the tool versions. The requests are the ones
`python3 verification/rtl/run_top_smoke_gl.py --klt-request OUT --test-module test_top_golden --testcase <case names>`
writes, with paths relative to the repository root and `$PDK_ROOT` for the
PDK tree, so they run from any checkout. From the repository root, with
Icarus 14.0, cocotb 2.1.0 and `klt functional-verification` 0.10.10 in one
environment:

```sh
. flow/pdk.env                      # exports PDK_ROOT and refuses a tree off the pin
d=verification/records/20261225T195029Z-golden-gl-6aa390d
klt functional-verification $d/colour-40-63/request.json --base-dir . \
    -o /tmp/gl-colour-40-63 --format json > report.json
#   klt exit: 0 every test passed, 3 a test failed, 1 the run did not start
python3 verification/rtl/golden_coverage.py coverage.json $d/*/report.json
klt functional-verification $d/colour-40-63/request.json --base-dir . \
    --check $d/colour-40-63/report.json
#   --check: 0 the sources still hash to what the report recorded, 3 drift
```

`--base-dir .` is what makes an archived request resolve from the
repository root instead of its own directory. One caveat with OSS CAD
Suite's `bin/vvp`: its wrapper puts the suite's `lib/` ahead of the system
libraries, so `libpython3.12` there resolves an older `libexpat` and cocotb
cannot start (the transcript ends in `gpi_load_users`). This run used the
suite's real `libexec/vvp` with only `libvvp.so.1` added to `LD_LIBRARY_PATH`
([klayout-tools#11266](https://github.com/2AMLogic/klayout-tools/issues/11266)).

## Negative control

```sh
python3 verification/rtl/run_top_smoke_gl.py --inject-fault --fault-scope jc_dct1d \
    --test-module test_top_golden --testcase test_colour_golden/case=4
```

Every `xor2_1` in module `jc_dct1d` of a temporary copy of the netlist becomes
an `or2_1` (426 instances). One case ran and failed:
`icarus: 0/1 passed`, exit 1, as required
(`negative-control.txt`: the script's output without the simulator's specify
block warnings).

`--fault-scope` was added for this record. On its own, `--inject-fault`
corrupts every `xor2_1` in the netlist, and on this netlist that reached no
verdict on the five cases tried (colour 64 and 4, grey 4, QOI 0 and 12), each
still running when killed after 2.5 to 15 minutes: a hang, not a detection
([#390](https://github.com/2AMLogic/gf180-jpeg-codec/issues/390)). The
November 6 control on `e32b0e8b…` did reach a verdict that way.
