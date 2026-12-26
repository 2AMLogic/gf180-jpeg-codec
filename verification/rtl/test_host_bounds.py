#!/usr/bin/env python3
"""Contract tests for the bounds on the top-level host driver's waits (#390).

`cfg_host.cfg_write` and `cfg_host.wait_idle` (verification/rtl/cfg_host.py)
and `Host.run_frame` (verification/rtl/test_top_smoke.py) are where the
top-level benches wait on the design: for `cfg_ready`, for `status_idle` and
for the `out_last` beat. Each wait is bounded, and a bound that fires names
the signal it waited for, so a design that never answers fails the case
instead of hanging it. At gate level a cycle costs milliseconds of wall
time, so a hang is not a detection.

This file pins that contract with no cocotb, no simulator and no PDK, so CI
(`.github/scripts/lint.sh`) can run it anywhere. `cocotb` is replaced on
`sys.modules` by a stub whose `RisingEdge` yields once per clock edge, the
coroutines are stepped by hand, the design is a plain object whose signals
hold ints (the stub is taken off `sys.modules` again after the import, so a
process that collects this file with real benches keeps its own cocotb), and
the frame bound is checked against the cycle counts of the
committed records.

    python3 verification/rtl/test_host_bounds.py

Exit 0 every contract held, 1 otherwise. No test framework: CI has no pytest,
and lint.sh is already the repo's CI check idiom.
"""

import importlib
import json
import sys
import types
from pathlib import Path
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
for sub in (HERE, HERE.parent / "golden"):
    if str(sub) not in sys.path:
        sys.path.insert(0, str(sub))


# --- a stand-in for cocotb and the design -----------------------------------

class Sim:
    """Counts the clock edges the driver has waited for."""

    edges = 0

    def install(self):
        """Put the stub cocotb on sys.modules, ahead of any installed one."""

        class RisingEdge:
            """The awaiting coroutine resumes after the next clock edge."""

            def __init__(self, clk):
                pass

            def __await__(self):
                yield

        cocotb = types.ModuleType("cocotb")
        triggers = types.ModuleType("cocotb.triggers")
        triggers.RisingEdge = RisingEdge
        clock = types.ModuleType("cocotb.clock")
        clock.Clock = object
        utils = types.ModuleType("cocotb.utils")
        utils.get_sim_time = lambda: Sim.edges * 10_000        # a 10 ns cycle, in ps
        cocotb.triggers, cocotb.clock, cocotb.utils = triggers, clock, utils
        cocotb.test = lambda *args, **kwargs: (lambda func: func)
        cocotb.parametrize = cocotb.test
        for name, mod in (("cocotb", cocotb), ("cocotb.triggers", triggers),
                          ("cocotb.clock", clock), ("cocotb.utils", utils)):
            sys.modules[name] = mod


class Sig:
    """A design signal: an int, or a function of the clock edge count."""

    def __init__(self, v=0):
        self.v = v

    @property
    def value(self):
        return self.v() if callable(self.v) else self.v

    @value.setter
    def value(self, v):
        self.v = v


class Dut:
    """The host ports and internal signals read by the stage sampler."""

    def __init__(self, **values):
        self.clk = Sig(0)
        signals = {"rst_n", "pix_valid", "pix_data", "pix_ready", "cfg_valid",
                   "cfg_addr", "cfg_wdata", "cfg_ready", "out_valid", "out_ready",
                   "out_data", "out_last", "status_idle", "status_busy",
                   "status_error", "err_cause"}
        for pair in test_top_frame_cycles.BOUNDARIES.values():
            signals.update(pair)
        for pair in test_top_frame_cycles.ARB_PAIRS.values():
            signals.update(pair)
        signals.update(test_top_frame_cycles.SRAM_PORTS)
        for name in signals:
            setattr(self, name, Sig(values.get(name, 0)))


def rises_at(edge):
    """A signal value that is 0 before clock edge `edge` and 1 from it on."""
    return lambda: int(Sim.edges >= edge)


def drive(*coros, main_first=False):
    """Step the driver, monitor and any spawned sampler once per clock edge."""
    helpers, main = list(coros[:-1]), coros[-1]

    def start_soon(coro):
        coro.send(None)  # arm the sampler's first RisingEdge on this clock
        helpers.append(coro)

        def cancel():
            if coro in helpers:
                helpers.remove(coro)
                coro.close()

        return types.SimpleNamespace(cancel=cancel)

    # An unbounded driver must fail the test instead of hanging it.
    limit = max(1_000_000, 20 * cfg_host.IDLE_CAP)
    try:
        with patch.object(test_top_smoke.cocotb, "start_soon", start_soon, create=True):
            while Sim.edges < limit:
                scheduled = [main, *helpers] if main_first else [*helpers, main]
                for coro in scheduled:
                    if coro is not main and coro not in helpers:
                        continue  # cancelled by the driver on this edge
                    try:
                        coro.send(None)
                    except StopIteration as done:
                        if coro is main:
                            return done.value
                        helpers.remove(coro)
                Sim.edges += 1
        raise AssertionError(f"the driver waited {Sim.edges} clock edges: a wait is unbounded")
    finally:
        for coro in (*helpers, main):
            coro.close()


def run(*coros, main_first=False):
    Sim.edges = 0
    return drive(*coros, main_first=main_first)


def fails(coro, cap, signal):
    """`coro` must fail after exactly `cap` clock edges, naming `signal`."""
    Sim.edges = 0
    try:
        drive(coro)
    except AssertionError as exc:
        message = str(exc)
    else:
        raise AssertionError(f"the wait on {signal} ended without failing")
    assert signal in message, f"the failure does not name {signal}: {message!r}"
    assert str(cap) in message, f"the failure does not state the bound {cap}: {message!r}"
    assert Sim.edges == cap, f"the wait on {signal} took {Sim.edges} edges, not {cap}"


# Every module that binds names from cocotb when it is imported.
STUBBED = ("cocotb", "cocotb.triggers", "cocotb.clock", "cocotb.utils", "cfg_host",
           "test_top_smoke", "test_top_golden", "test_top_frame_cycles")


def import_against_stub():
    """The driver modules bound to the stub; `sys.modules` is left as found."""
    saved = {name: sys.modules.pop(name) for name in STUBBED if name in sys.modules}
    try:
        Sim().install()
        return [importlib.import_module(n)
                for n in ("cfg_host", "test_top_smoke", "test_top_frame_cycles")]
    finally:
        for name in STUBBED:
            sys.modules.pop(name, None)
        sys.modules.update(saved)


cfg_host, test_top_smoke, test_top_frame_cycles = import_against_stub()

WRITES = 6      # configuration writes before a frame: MODE, WIDTH, HEIGHT, CMD


def frame(dut, stream):
    """`Host.run_frame` on the stand-in, with its output monitor running.

    Returns the host and the frame's bytes, or the AssertionError it raised.
    """
    host = test_top_smoke.Host(dut)
    try:
        return host, run(host.out_monitor(), host.run_frame(1, 2, 2, stream))
    except AssertionError as exc:
        return host, exc


# --- the contract ------------------------------------------------------------

def test_cfg_write_fails_naming_cfg_ready():
    # THE #390 guard: `cfg_write` waited `while True` on cfg_ready, so a
    # design that never raised it hung the case whatever other cap existed.
    dut = Dut(cfg_ready=0)
    fails(cfg_host.cfg_write(dut, 0x040, 0x55), cfg_host.CFG_CAP, "cfg_ready")
    assert dut.cfg_valid.value == 0, "the driver left cfg_valid asserted on a dead port"


def test_cfg_write_returns_the_edges_waited():
    dut = Dut(cfg_ready=rises_at(3))
    assert run(cfg_host.cfg_write(dut, 0x040, 0x55)) == 3
    assert dut.cfg_valid.value == 0 and Sim.edges == 3
    assert run(cfg_host.cfg_write(Dut(cfg_ready=1), 0x040, 0x55)) == 1


def test_wait_idle_fails_naming_status_idle():
    fails(cfg_host.wait_idle(Dut(status_idle=0)), cfg_host.IDLE_CAP, "status_idle")


def test_wait_idle_returns_the_edges_waited():
    assert run(cfg_host.wait_idle(Dut(status_idle=rises_at(4)))) == 4
    assert run(cfg_host.wait_idle(Dut(status_idle=1), cap=7)) == 1


def test_host_waits_use_the_shared_bounds():
    # The top-level driver passes no cap of its own, so `Host` waits no
    # longer than cfg_host does (it used to pass the 4 000 000 cycle CAP).
    fails(test_top_smoke.Host(Dut(status_idle=0)).wait_idle(), cfg_host.IDLE_CAP, "status_idle")
    fails(test_top_smoke.Host(Dut(cfg_ready=0)).cfg_write(0, 0), cfg_host.CFG_CAP, "cfg_ready")


def test_run_frame_fails_naming_out_last():
    # Every pixel accepted, output bytes for ever, no `out_last`: the frame
    # loop stops at frame_cap.
    stream = bytes(range(4))
    cap = test_top_smoke.frame_cap(len(stream))
    dut = Dut(cfg_ready=1, pix_ready=1, out_valid=1, out_data=0xA5)
    _, failure = frame(dut, stream)
    assert isinstance(failure, AssertionError), f"no out_last beat, yet the frame ended: {failure!r}"
    message = str(failure)
    assert "out_last" in message and str(cap) in message, message
    assert "sent 4 of 4 pixel bytes" in message, message
    assert Sim.edges == WRITES + cap, f"the frame loop took {Sim.edges - WRITES} edges, not {cap}"


def test_run_frame_passes_when_out_last_comes():
    # Output from the first frame cycle, `out_last` on the sixth, idle at once.
    dut = Dut(cfg_ready=1, pix_ready=1, out_data=0x5A, status_idle=1,
              out_valid=rises_at(WRITES + 1), out_last=rises_at(WRITES + 6))
    host, got = frame(dut, bytes(range(4)))
    assert not isinstance(got, AssertionError), str(got)
    assert got == bytes([0x5A] * 7), got                  # the beat, then idle one cycle on
    assert host.cycles == 7, host.cycles


def last_beat_on(driver, edge, stream, main_first):
    """A frame of `driver` whose only `out_last` beat is on frame edge `edge`.

    Run the frame driver before or after both observers on each edge.
    Return the host and its bytes or failure.
    """
    at = WRITES + edge
    dut = Dut(cfg_ready=1, pix_ready=1, out_data=0x5A, status_idle=1,
              out_valid=lambda: int(Sim.edges == at), out_last=1)
    host = driver(dut)
    try:
        got = run(host.out_monitor(), host.run_frame(1, 2, 2, stream),
                  main_first=main_first)
    except AssertionError as exc:
        got = exc
    return host, got


def test_out_last_on_the_last_allowed_edge():
    stream = bytes(range(4))
    cap = test_top_smoke.frame_cap(len(stream))
    for driver in (test_top_smoke.Host, test_top_frame_cycles.CycleHost):
        for main_first in (True, False):
            where = (driver.__name__, "driver first" if main_first else "observers first")
            host, got = last_beat_on(driver, cap, stream, main_first)
            assert got == bytes([0x5A]), (where, str(got))
            if driver is test_top_frame_cycles.CycleHost:
                assert host.sampler_last_ps == host.beat_ps, (
                    where, host.sampler_last_ps, host.beat_ps)
                assert host.stage_sample_cycles == host.out_last_cycles == cap, where
                assert host.stage_counts["out"]["transferred"] == len(got), where
            _, late = last_beat_on(driver, cap + 1, stream, main_first)
            assert isinstance(late, AssertionError), (where, late)
            assert "waiting for out_last;" in str(late), (where, str(late))


def test_timeout_names_what_is_outstanding():
    # `out_last` came, but the design stopped taking pixels.
    for driver in (test_top_smoke.Host, test_top_frame_cycles.CycleHost):
        _, got = last_beat_on(driver, 1, bytes(range(4)), main_first=False)
        assert not isinstance(got, AssertionError), str(got)
        dut = Dut(cfg_ready=1, pix_ready=0, out_valid=1, out_last=1)
        host = driver(dut)
        try:
            run(host.out_monitor(), host.run_frame(1, 2, 2, bytes(range(4))))
        except AssertionError as exc:
            assert "waiting for pix_ready;" in str(exc), str(exc)
        else:
            raise AssertionError("a frame with no pixel accepted ended")


def test_stalled_host_gets_a_longer_finite_bound():
    fc = test_top_smoke.frame_cap
    base = fc(128)
    assert fc(128, 0.0, 0.0) == base
    assert base * 19 < fc(128, out_gap=0.95) <= base * 20 + 1
    # Independent input and output beats do not require both ports to open
    # together. The seed-13 grey case with 99% stalls took 33,918 cycles.
    for in_gap, out_gap in ((0.5, 0.5), (0.25, 0.5), (0.5, 0.25)):
        assert fc(128, in_gap, out_gap) == base * 2
    assert 33_918 < fc(128, 0.99, 0.99) <= base * 100
    assert fc(10_000_000, out_gap=0.5) == 2 * test_top_smoke.CAP      # ceiling scales too
    assert fc(128, out_gap=0.95) > 6915     # grey 16 x 8, seed 13: the run that timed out
    for gaps in ((1.0, 0.0), (0.0, 1.0)):
        try:
            fc(128, *gaps)
        except AssertionError:
            continue
        raise AssertionError(f"a port that never opens was given a bound: {gaps}")
    # A design that never answers a stalling host still fails, at that bound.
    stream = bytes(range(4))
    cap = fc(len(stream), 0.3, 0.5)
    dut = Dut(cfg_ready=1, pix_ready=1, out_valid=1)
    host = test_top_smoke.Host(dut, in_gap=0.3, out_gap=0.5)
    try:
        run(host.out_monitor(), host.run_frame(1, 2, 2, stream))
    except AssertionError as exc:
        assert str(cap) in str(exc) and "out_last" in str(exc), str(exc)
    else:
        raise AssertionError("a stalled design passed")
    assert Sim.edges == WRITES + cap, (Sim.edges, cap)


def test_frame_cap_is_proportional_up_to_the_ceiling():
    fc, slack, per_byte = (test_top_smoke.frame_cap, test_top_smoke.FRAME_SLACK,
                           test_top_smoke.FRAME_CYCLES_PER_BYTE)
    assert fc(0) == slack
    assert fc(768) == slack + per_byte * 768                     # one colour MCU
    assert fc(921_600) == test_top_smoke.CAP                     # 640 x 480 colour
    assert fc(921_600) <= slack + per_byte * 921_600
    assert all(fc(n) <= fc(n + 1) for n in range(0, 2000, 7))


def stream_bytes(mode, w, h):
    """Pixel bytes of a host stream, padded as the benches pad (spec section 2)."""
    if mode == "qoi":
        return w * h * 3
    if mode == "colour":
        return -(-w // 16) * 16 * (-(-h // 16) * 16) * 3
    return -(-w // 8) * 8 * (-(-h // 8) * 8)


def test_frame_cap_covers_every_recorded_frame():
    # The bound must not fail a correct run: every frame in the committed
    # records, stalled ports included, stays under frame_cap with at least a
    # 2x margin. `cycles` there is frame start to status_idle, a strict
    # superset of what the frame loop counts, so the margin is a lower bound.
    records = HERE.parent / "records"
    rows = []
    edge = json.loads((records / "20261225T1418Z-golden-edge" / "edge.json").read_text())
    for case in edge["cases"]:
        rows.append((case["mode"], case["width"], case["height"], case["cycles"], "golden-edge"))
    deep = json.loads((records / "20261126T0054Z-frame-cycles-depth13-c04ef09"
                       / "cycles.json").read_text())
    for row in deep["rows"]:
        rows.append(("colour", row["width"], row["height"], row["cycles_to_status_idle"],
                     "frame-cycles"))
    assert len(rows) == 34, len(rows)                       # 31 golden, 3 at 640 x 480
    worst = None
    for mode, w, h, cycles, record in rows:
        cap = test_top_smoke.frame_cap(stream_bytes(mode, w, h))
        assert cycles * 2 <= cap, (
            f"{record} {mode} {w}x{h}: {cycles} cycles against a bound of {cap}, "
            f"less than 2x margin")
        worst = min(worst or cap / cycles, cap / cycles)
    print(f"     least margin over the {len(rows)} recorded frames: {worst:.2f}x")


# ---------------------------------------------------------------------------

def main():
    tests = [
        test_cfg_write_fails_naming_cfg_ready,
        test_cfg_write_returns_the_edges_waited,
        test_wait_idle_fails_naming_status_idle,
        test_wait_idle_returns_the_edges_waited,
        test_host_waits_use_the_shared_bounds,
        test_run_frame_fails_naming_out_last,
        test_run_frame_passes_when_out_last_comes,
        test_out_last_on_the_last_allowed_edge,
        test_timeout_names_what_is_outstanding,
        test_stalled_host_gets_a_longer_finite_bound,
        test_frame_cap_is_proportional_up_to_the_ceiling,
        test_frame_cap_covers_every_recorded_frame,
    ]
    failed = 0
    for test in tests:
        try:
            test()
        except AssertionError as exc:
            print(f"FAIL {test.__name__}: {exc}", file=sys.stderr)
            failed += 1
        except Exception as exc:  # a crash in a check is a failure of the check
            print(f"ERROR {test.__name__}: {type(exc).__name__}: {exc}", file=sys.stderr)
            failed += 1
        else:
            print(f"ok   {test.__name__}")
    total = len(tests)
    if failed:
        print(f"host bounds contract: {total - failed}/{total} checks passed -- {failed} FAILED",
              file=sys.stderr)
        return 1
    print(f"host bounds contract: {total}/{total} checks passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
