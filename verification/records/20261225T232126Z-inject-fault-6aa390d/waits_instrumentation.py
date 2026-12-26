"""Waits instrumentation used for one run in the record of issue #390.

Not a bench. `rtl-config_header.txt` in this record was produced with this
file on `PYTHONPATH` as `sitecustomize.py`, so that it is imported at
interpreter start in the simulator's child process too. It wraps the two
waits of `verification/rtl/cfg_host.py`, keeps their longest length and
count, changes nothing else, and prints both at exit.
"""
import atexit
import sys

try:
    import cfg_host
except Exception:                                   # not a bench process
    pass
else:
    longest = {"cfg_ready": 0, "status_idle": 0}
    counts = {"cfg_ready": 0, "status_idle": 0}
    _write, _idle = cfg_host.cfg_write, cfg_host.wait_idle

    async def cfg_write(dut, addr, val, cap=cfg_host.CFG_CAP):
        n = await _write(dut, addr, val, cap)
        longest["cfg_ready"] = max(longest["cfg_ready"], n)
        counts["cfg_ready"] += 1
        return n

    async def wait_idle(dut, cap=cfg_host.IDLE_CAP):
        n = await _idle(dut, cap)
        longest["status_idle"] = max(longest["status_idle"], n)
        counts["status_idle"] += 1
        return n

    cfg_host.cfg_write, cfg_host.wait_idle = cfg_write, wait_idle

    @atexit.register
    def report():
        print("cfg_host waits: longest %s, counts %s" % (longest, counts),
              file=sys.stderr, flush=True)
