# Golden comparison: `odd_100x60` and stalled ports — issue #383

RTL cocotb run of `jpeg_codec_top` with `sram_macro_model.v`, using
`verification/rtl/test_top_golden_edge.py`. Every figure is simulated.

- Design: `rtl/` at `e59540a` (unchanged by this work).
- Test module sha256: `3a76ae473210868ea20748f81db8a6ca9ac7c655cecef1c64c48d43339a0ab5b`.
- Simulator: Icarus 13.0 (host), cocotb 2.1.0, `run_tb.py` seed 1. This is
  not the pinned Icarus 14.0.
- Not run: gate level.

```sh
GOLDEN_EDGE_JSON=edge.json python3 verification/rtl/run_stage.py top_golden \
  --test-module test_top_golden_edge
```

## Result

33/33 passed, exit 0 (`run.txt`: the result table and verdict from the
transcript). `edge.json` is written by the bench: bytes, output sha256, cycles
and port stall counts for each golden case.

- `odd_100x60` matched the golden bytes in colour and grey at q10, q50 and q95,
  and in QOI. The JPEG SOF0 size is 100 x 60.
- Stalled runs (input gaps, output stalls, both) matched the golden bytes in
  colour, grey and QOI on both images. `in_gap_cycles` and `out_stall_cycles`
  are non-zero exactly where the port was stalled, and 0 otherwise.

## Negative controls

**Wrong padding** (in the module, so it runs every time): a zero-padded host
stream differs from the golden bytes. Colour: index 713, 1229 bytes against
1028. Grey: index 359, 794 bytes against 598.

**Byte lost on output stall** (scratch only, not committed as RTL):
`mutant.diff` changes `rtl/jc_out_mux.v` to accept one scan byte from its
source at the first stalled cycle. The same module run on it gave 21 passed,
12 failed, exit 1 (`mutant-run.txt`). The failures are exactly the 12 `out`
and `both` cases; the `none` and `in` cases of the same images and modes pass.
