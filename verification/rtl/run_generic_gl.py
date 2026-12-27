#!/usr/bin/env python3
"""Zero-delay gate-level run of a top-level bench on a generic-gate netlist (issue #408).

Synthesizes the jpeg_codec_top sources of run_stage.py (rtl/*.v, the
gf180_sram_256x32 macro left a black box) to generic gates with Yosys, into
verification/rtl/sim_build/generic/ (untracked), then runs an unchanged cocotb
bench on that netlist plus verification/rtl/sram_macro_model.v through
verification/common/run_tb.py. Needs Yosys, cocotb and a simulator, and Pillow
for the JPEG cases of test_top_smoke; no PDK and no klt.

The deck is the one issue #408 reproduced the failure with: proc, flatten,
memory_map, abc -g AND,NAND,OR,NOR,XOR,XNOR,ANDNOT,ORNOT,MUX, with flip-flops
left unmapped. Synthesis must preserve the three SRAM instances for the
simulator to bind to the model. ABC can factor the logic differently from
the GF180 mapping (flow/netlist/), exposing unknown values from unreset
registers (#93, #408). Icarus is the default because it simulates all four
logic values.

    python3 verification/rtl/run_generic_gl.py                       # test_top_smoke
    python3 verification/rtl/run_generic_gl.py --test-module test_top_golden --testcase test_qoi_golden/case=1
    python3 verification/rtl/run_generic_gl.py --test-module test_top_golden --testcase a,b,c
        # --testcase is run_tb.py's: a comma-separated list of exact test names

The Yosys version and the netlist's SHA-256 print to stderr before the run, so
a record can cite both. Exit status as run_tb.py: 0 pass, 1 a test failed,
2 the suite did not run (a Yosys failure, no Yosys on PATH, or a --testcase
that selects nothing). As with run_stage.py, without cocotb importable the run
dies in a traceback that exits 1.
"""

import argparse
import hashlib
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(ROOT / "verification" / "common"))
sys.path.insert(0, str(ROOT / "verification" / "golden"))
sys.path.insert(0, str(HERE))

NETLIST = HERE / "sim_build" / "generic" / "netlist.v"
SCRIPT = NETLIST.with_name("generic.ys")
MACRO_MODEL = HERE / "sram_macro_model.v"
MACRO_MODULE = "gf180_sram_256x32"
TOPLEVEL = "jpeg_codec_top"
TEST_MODULES = ("test_top_smoke", "test_top_golden", "test_top_golden_edge")

EXIT_DID_NOT_RUN = 2

DECK = """\
read_verilog -lib {macro}
read_verilog {rtl}
hierarchy -check -top {top}
proc; flatten; memory_map; opt_expr; opt_clean
techmap -dont_map $dff -dont_map $dffe -dont_map $adff -dont_map $adffe -dont_map $sdff -dont_map $sdffe -dont_map $sdffce -dont_map $dlatch
opt_expr; opt_clean
abc -g AND,NAND,OR,NOR,XOR,XNOR,ANDNOT,ORNOT,MUX
opt_clean
select -assert-count 3 {top}/t:{macro_module}
write_verilog -noattr {out}
"""


class SetupError(Exception):
    """The run cannot start; maps to exit 2, never to a test verdict."""


def synthesize(rtl: list[Path]) -> dict:
    """Run the deck from the repository root; return the Yosys version and the netlist's SHA-256."""
    try:
        version = subprocess.run(["yosys", "-V"], capture_output=True, text=True, check=True).stdout.strip()
    except (OSError, subprocess.CalledProcessError) as exc:
        raise SetupError(f"yosys not available: {exc}") from exc
    NETLIST.parent.mkdir(parents=True, exist_ok=True)
    deck = DECK.format(macro=MACRO_MODEL.relative_to(ROOT), macro_module=MACRO_MODULE,
                       top=TOPLEVEL, out=NETLIST.relative_to(ROOT),
                       rtl=" ".join(str(p.relative_to(ROOT)) for p in rtl))
    SCRIPT.write_text(deck)
    run = subprocess.run(["yosys", "-q", "-s", str(SCRIPT)], cwd=ROOT, capture_output=True, text=True)
    if run.returncode != 0 or not NETLIST.is_file():
        raise SetupError(f"yosys exited {run.returncode}: {run.stderr.strip()[-2000:]}")
    return {"yosys": version, "netlist_sha256": hashlib.sha256(NETLIST.read_bytes()).hexdigest()}


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--sim", default="icarus", choices=["icarus", "verilator"])
    ap.add_argument("--test-module", choices=TEST_MODULES, default="test_top_smoke", help="cocotb module to run against the netlist (default: test_top_smoke)")
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--testcase", default=None, help="comma-separated test names to run (default: all)")
    ap.add_argument("--waves", action="store_true")
    args = ap.parse_args()

    # Imported here so --help works without cocotb installed (as run_tb.py does).
    import run_stage  # noqa: E402

    rtl = [p for p in run_stage.TOP_SOURCES if p.parent == run_stage.RTL]
    try:
        info = synthesize(rtl)
    except SetupError as exc:
        print(f"run_generic_gl: {exc}", file=sys.stderr)
        return EXIT_DID_NOT_RUN
    print(f"run_generic_gl: {info['yosys']}; {NETLIST.relative_to(ROOT)} sha256 {info['netlist_sha256']}",
          file=sys.stderr)

    import run_tb  # noqa: E402

    run_tb.TEST_DIR = HERE
    run_tb.SOURCES = [NETLIST, MACRO_MODEL]
    run_tb.TOPLEVEL = TOPLEVEL
    run_tb.TEST_MODULE = args.test_module
    extra = ["--testcase", args.testcase] if args.testcase else []
    if args.waves:
        extra.append("--waves")
    return run_tb.main(["--sim", args.sim, "--seed", str(args.seed)] + extra)


if __name__ == "__main__":
    sys.exit(main())
