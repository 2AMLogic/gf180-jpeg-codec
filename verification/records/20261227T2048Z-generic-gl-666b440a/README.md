# Gate-level verification of the QOI index reset (#408)

The standard `test_top_golden` bench drove the codec with its normal reset
and seed 1. Both gate-level runs used four-state Icarus at zero delay.
The inputs and golden comparisons came from the existing test suite. The
only instrumentation was a passive trace on a separate baseline replay.

- Generic mapping with Yosys 0.67+post (`b8e7da6f`) and the #408 deck.
  The runner reads `verification/rtl/sram_macro_model.v` as a library black
  box, then the design sources directly under `rtl/`. It runs
  `proc; flatten; memory_map`, leaves the sequential cells unmapped, runs
  `abc -g AND,NAND,OR,NOR,XOR,XNOR,ANDNOT,ORNOT,MUX`, and checks that all
  three SRAM instances survive before writing the netlist. The simulator
  supplies the behavioral macro model. The fixed netlist matched the output
  of the literal `read_verilog rtl/*.v` deck byte for byte. Including the
  behavioral model in the design source list tripped the SRAM count check.
- Baseline RTL at `a86ad08b2738a758d2f2f16c525797353d480cb1`. The fixed RTL
  resets `idx` in the synchronous reset of `rtl/jc_qoi.v`.
  [Input and netlist digests](netlist.sha256).
- Icarus 13.0 (stable), cocotb 2.1.0, Python 3.12.12 on December 27, 2026.

| Run | Result |
| --- | --- |
| Generic gates, QOI case 1 before reset fix | Failed at the 16,384-cycle bound. Accepted 3 of 768 input bytes and emitted the 14-byte header. |
| Generic gates, QOI case 1 with reset fix | Passed, 31 golden bytes in 908 frame cycles. |
| Generic gates, all QOI cases with reset fix | 20 of 20 passed. |
| Generic gates, colour and grey JPEG case 4 with reset fix | Both passed. Colour matched 629 bytes in 2,144 frame cycles. Grey matched 333 bytes in 1,047. |
| Generic gates, default smoke bench | 6 of 6 passed. |
| RTL with reset fix | 180 of 180 passed. |
| GF180 gates, QOI cases 0–19 and both JPEG case 4 controls with reset fix | 22 of 22 passed. |

[Baseline transcript](before.txt) · [Fixed transcripts](after.txt)

## Mapped index-clear failure

In the baseline RTL, `idx` starts unknown and the `S_IDLE` to `S_CLEAR`
transition assigns it zero. In the baseline generic netlist, bit 4 of
`u_qoi.idx` takes its next value from `_007893_`. The following excerpt
shows the gate structure, using aliases for the named nets.

```text
Q = u_qoi.idx[4]
S = _036799_
E = _036811_
T = _036807_ & _036808_
H = _036797_
D4 = ~((~(Q & S)) & H & ~((Q | E) & rst_n & ~(Q & T)))
```

On the accepted start in `S_IDLE`, reset is released and `S=0`, `E=0`,
`T=1`, `H=1`. The hold term is disabled, the state decode blocks the
increment carry and the hash load, and the start enables `T`. In this
state, the low `S_CLEAR` decode (`_014019_`) makes `_036808_` high and
reduces `_036807_` to the start enable `_036283_`. The
implemented logic reduces to `Q & ~Q`. Either known value of `Q` yields
zero. An unknown `Q` yields X in four-state simulation. A passive trace
showed `idx=xxxxxx` and `D4=x` before the clear, followed by
`state=0001` (`S_CLEAR`) and `idx=0x0000`. The clear counter then
cannot reach a known `idx == 63` to advance the state machine.
Resetting `idx` gives the clear logic a known input.

## GF180 synthesis and signoff

The pinned klt 0.9.2 and the repo's open_pdks revision
`f6eeac7dad085ffcc829ccfd721f7b4ce39edcf7` regenerated the GF180 netlist
and its place-and-route derivative. The synthesis report lists 73,175
instances including three SRAMs. `flow/synthesize.sh --check` reported
`status: match`, and `flow/bind-sram.sh --check` passed. The regenerated
item 1 attestation recorded a passing netlist-freshness check.
The December 25 gate-level suite remains evidence for netlist
[`6aa390d0…`](../20261225T195029Z-golden-gl-6aa390d/README.md).

## Reproducing

From the repository root with Yosys, cocotb 2.1.0 and Icarus on `PATH`.

```sh
cases=$(python3 -c 'print(",".join([f"test_qoi_golden/case={i}" for i in range(20)] + ["test_colour_golden/case=4", "test_grey_golden/case=4"]))')
python3 verification/rtl/run_generic_gl.py --test-module test_top_golden --testcase "$cases"
python3 verification/rtl/run_stage.py top_golden
python3 verification/rtl/run_top_smoke_gl.py --test-module test_top_golden --testcase "$cases"
```

To reproduce the baseline, use the same generic runner with
`rtl/jc_qoi.v` from `a86ad08` in a scratch checkout. Select
`--testcase test_qoi_golden/case=1` and expect exit 1.
