# Golden comparison at RTL on the current sources, issue #382

The RTL half of the December 25 re-run; the gate-level half is the
[180-case gate run](../20261225T195029Z-golden-gl-6aa390d/README.md).
`jpeg_codec_top` is built from `rtl/` with `sram_macro_model.v` and driven
by `verification/rtl/test_top_golden.py` (the 180 cases), through `klt
functional-verification` with the repository's own request
`verification/klt/top_golden.request.json`, copied here unchanged as
`request.json`.

- Design: `rtl/` at `da3871d` (`main`), unchanged by this work.
  `environment.sources` in `report.json` carries the sha256 of each of the
  35 sources.
- Result (`report.json`, `status: pass`, klt exit 0): `test_count` 180,
  `passed_count` 180, `failed_count` 0, `skipped_count` 0. One run, one
  process: 20:34:43 to 20:40:38 UTC on 2026-12-25,
  5 min 55 s of wall time; the per-test real times sum to 5.9 min.
  `run.txt` is the result table from the transcript. Simulated evidence, not
  a measured figure.
- Tools: klt 0.10.10, Icarus Verilog 14.0 (devel, OSS CAD Suite 2026-09-16,
  the pinned build), cocotb 2.1.0, Python 3.12.3, seed 1. The November 5
  reports used Icarus 13.0 on the host.
- No case failed, so there is no finding to file. The golden models and the
  image hashes are unchanged.

## Reproducing

From the repository root, with Icarus 14.0, cocotb 2.1.0 and `klt
functional-verification` 0.10.10 in one environment:

```sh
. flow/pdk.env
klt functional-verification verification/records/20261225T203443Z-golden-rtl-da3871d/request.json \
    --base-dir verification/klt -o /tmp/rtl-full --format json > report.json
klt functional-verification verification/records/20261225T203443Z-golden-rtl-da3871d/request.json \
    --base-dir verification/klt --check verification/records/20261225T203443Z-golden-rtl-da3871d/report.json
```

The request's paths are relative to `verification/klt/`, where the original
lives, so `--base-dir verification/klt` runs the archived copy the same way.
klt exits 0 when every test passed, 3 when a test failed, 1 when the run did
not start; `--check` exits 0 while the sources hash to what the report
recorded. The OSS CAD Suite `vvp` caveat in the gate-level record applies
here too.

## Negative control

The suite's own mutant, `negctl/jc_bitpack_nostuff.v` (`rtl/jc_bitpack.v`
with 0xFF byte stuffing off), ran through
`verification/klt/top_golden.negative_control.request.json` the same way
(`negative-control/`): klt exit 3 with 55 of
180 cases failed, so the comparison is not vacuous.
