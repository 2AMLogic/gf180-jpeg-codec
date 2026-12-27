# Generic-gate run of the golden QOI cases before and after the jc_qoi idx reset (issue #408)

The `test_top_golden` cases of `verification/rtl/test_top_golden.py` run
against a generic-gate netlist of `jpeg_codec_top`, zero delay, no SDF, in
four-state Icarus: before the fix, at `a86ad08`, and after it, with `idx`
reset in `!rst_n` (`rtl/jc_qoi.v`). The bench is unchanged: the normal reset
sequence, no forced values, no simulator initialization overrides, seed 1.
Simulated evidence, not a measured figure.

- Deck: the one issue #408 reproduced the failure with, now
  `verification/rtl/run_generic_gl.py`: `proc; flatten; memory_map`,
  `abc -g AND,NAND,OR,NOR,XOR,XNOR,ANDNOT,ORNOT,MUX`, flip-flops left as
  `$dff`, the `gf180_sram_256x32` macro a black box filled by
  `verification/rtl/sram_macro_model.v`. Sources are listed in the order of
  `run_stage.py`'s `TOP_SOURCES` rather than in Yosys's expansion of
  `rtl/*.v`, so the netlist digests below are not those of the issue's
  literal scratch script; the deck is the same.
- Tools: Yosys 0.67+post (`b8e7da6f`), Icarus Verilog 13.0 (stable), cocotb
  2.1.0, Python 3.12.3. Runs on 2026-12-27, 20:00 to 20:20 UTC.
- Netlists (`netlist.sha256`): before
  `d7364237e86fbb23585d45c3e9d469df94d54db03b70e33f10af43d57befa73c`, after
  `7ffcef22e3bb9b848eb8b77442f465621bc7d85ce0bbbd0268ef024ffe3d1e50`. The
  wrapper prints the digest on every run and it was the same on each of the
  four after runs.
- Transcripts: `before.txt` and `after.txt` (result tables, byte and cycle
  counts).

| Run | Generic gates, four-state Icarus | RTL, `run_stage.py top_golden` |
| --- | --- | --- |
| QOI case 1, `flat_gray_128` 16 x 16, before | **FAIL**: 16,384 frame cycles, 3 of 768 pixel bytes accepted, 14 output bytes (the header) | PASS, 31 bytes, 908 cycles |
| QOI case 1, after | PASS, 31 bytes, 908 cycles | PASS, 31 bytes, 908 cycles |
| QOI cases 0 to 19 (all 20), after | **20 of 20 PASS** | all 20 in the 180-case suite |
| Colour case 4, `flat_gray_128` 16 x 16 q10, after | PASS, 629 bytes, 2,144 cycles | PASS, 629 bytes, 2,144 cycles |
| Grey case 4, `flat_gray_128` 16 x 16 q10, after | PASS, 333 bytes, 1,047 cycles | PASS, 333 bytes, 1,047 cycles |

The RTL column is the full `top_golden` suite run on the fixed `rtl/`: 180 of
180 PASS, 0 failed, 0 skipped.

## Cause of the mapped index-clear failure

`idx` had no reset value, so it starts unknown in a four-state run. The RTL
clears it on the `S_IDLE` to `S_CLEAR` transition (`idx <= 6'd0`), which the
RTL simulator honours whatever `idx` held. abc folded that clear and the
`S_CLEAR` toggle of bit 4 (`idx[4] ^ (idx[3:0] == 15 & m0_gnt)`) into one
product: in `S_IDLE` the next value of `u_qoi.idx[4]` came out as
`~( ~(idx[4] & S) & ~((idx[4] | E) & ~(T & idx[4])) )` with `S` the hold
select, `E` the `S_CLEAR` end count and `T` the rest of the toggle term, both
0 in `S_IDLE`. That is 0 in two-valued logic for either value of `idx[4]`, but
with `idx[4]` unknown it is `X | X`, then `X & X`, and the final NAND with the
hold term (1 in `S_IDLE`) keeps the X. Bit 4 never cleared, so `idx == 63`
never resolved and no pixel was coded: the frame accepted 3 of 768 pixel
bytes, and the issue's monitored trace shows the state itself going unknown
at 27,540 ns.

Resetting `idx` in `!rst_n` removes the unknown, as #93 did for `col` and
`row`. Those three are the registers the FSM clears on a transition and then
reads through a counter; `cur` is also cleared on the transition but is a
plain data multiplexer with no carry, and the remaining registers of
`jc_qoi.v` (`ar`, `ag`, `ab`, `pprev`, `pc_*`, `c_data`, `c_last`) are loaded
from data before they are read. None of them failed on this mapping.

## The netlist of record is now behind `rtl/`

`flow/synthesize.sh --check` reports `status: drifted`,
`[DRIFTED] provenance.input.content_hash`, on the fixed tree and `ok` at
`a86ad08`. `flow/netlist/jpeg_codec_top_synth.v` (`6aa390d0…`) and the
180-case gate-level record on it
([`20261225T195029Z-golden-gl-6aa390d`](../20261225T195029Z-golden-gl-6aa390d/README.md))
were synthesized before the reset: they are evidence for the RTL at
`a86ad08`, not for this `rtl/`. On that netlist the same 20 QOI cases passed,
so its mapping of the clear happened not to depend on the unknown; that is a
property of one abc run, not of the RTL. Re-synthesis and a re-run of the
180 cases belong with the route (#31), where the netlist is regenerated.

## Reproducing

From the repository root with Yosys, cocotb 2.1.0 and Icarus on `PATH`.

```sh
python3 verification/rtl/run_generic_gl.py --test-module test_top_golden --testcase test_qoi_golden/case=1
#   run_generic_gl: Yosys 0.67+post ...; verification/rtl/sim_build/generic/netlist.v sha256 7ffcef22...
#   exit 0 every case passed, 1 a case failed, 2 the run did not start
python3 verification/rtl/run_generic_gl.py --test-module test_top_golden \
    --testcase "$(python3 -c "print(','.join('test_qoi_golden/case=%d' % i for i in range(20)))")"
python3 verification/rtl/run_generic_gl.py --test-module test_top_golden --testcase test_colour_golden/case=4
python3 verification/rtl/run_generic_gl.py --test-module test_top_golden --testcase test_grey_golden/case=4
python3 verification/rtl/run_stage.py top_golden
```

For the before column, check out `a86ad08` (or revert `idx <= 6'd0` in the
`!rst_n` branch of `rtl/jc_qoi.v`) and run the first command: exit 1 with
the frame-bound message of `before.txt`.
