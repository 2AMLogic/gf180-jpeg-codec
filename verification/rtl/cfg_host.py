"""Shared configuration-port address map and host driver for the RTL benches.

One copy of the decision 0005 configuration address map
(spec/decision-records/0005-rtl-microarchitecture.md, "Configuration address
map") and the driver for the cfg_*/status_* port set that
rtl/jpeg_codec_top.v and verification/rtl/tb_config_top.v share. The benches
that drive that port (test_config_header.py, test_top_smoke.py,
test_top_golden.py) import from here instead of carrying their own
transcriptions.

This module holds the address map and the port driver only, never an
expected-bytes oracle: the framing and code-construction oracles stay in the
bench that asserts them (test_config_header.py) and in the golden encoder,
written independently of each other and of this file.
"""

from cocotb.triggers import RisingEdge

# Decision 0005 map rows: 0x000 MODE; 0x001/0x002 WIDTH low/high;
# 0x003/0x004 HEIGHT low/high; 0x005 CMD (1 start frame, 2 commit tables,
# 4 clear error).
REG_MODE, REG_W, REG_H, REG_CMD = 0x000, 0x001, 0x003, 0x005

# Decision 0005 table windows, spec sections 5/6 payload bytes in segment
# order: 0x040-0x07F DQT 0 (luma, 64 B zig-zag); 0x080-0x0BF DQT 1 (chroma,
# 64 B); 0x100-0x11B DHT DC 0 (up to 28 B); 0x140-0x1F1 DHT AC 0 (up to
# 178 B); 0x200-0x21B DHT DC 1 (up to 28 B); 0x240-0x2F1 DHT AC 1 (up to
# 178 B).
WIN = {"q0": 0x040, "q1": 0x080, "dc0": 0x100, "ac0": 0x140,
       "dc1": 0x200, "ac1": 0x240}
WIN_LEN = {"q0": 64, "q1": 64, "dc0": 28, "ac0": 178, "dc1": 28, "ac1": 178}


# Bounds, in clock cycles, on the two waits of this driver. Each is well
# above the longest legitimate wait of the benches (cfg_ready 4 cycles, over
# the 4 917 writes of test_config_header.py with its memory stalls;
# status_idle 2 681 cycles, the Annex K reset load) and small enough that a
# design which never answers fails in about the time a legitimate case takes
# (#390).
IDLE_CAP = 16384   # status_idle: the six-table Annex K reset load is about 2700 cycles
CFG_CAP = 256      # cfg_ready: low only for one table-word read-modify-write


async def wait_idle(dut, cap=IDLE_CAP):
    """Wait for `status_idle`; return the clock edges waited.

    Fails, naming `status_idle`, when it is still low after `cap` edges.
    """
    for n in range(cap):
        await RisingEdge(dut.clk)
        if dut.status_idle.value == 1:
            return n + 1
    raise AssertionError("timeout: status_idle did not rise within %d cycles" % cap)


async def cfg_write(dut, addr, val, cap=CFG_CAP):
    """One configuration-port write; return the clock edges `cfg_ready` took.

    Fails, naming `cfg_ready`, when the write is still unaccepted after `cap`
    edges.
    """
    dut.cfg_valid.value = 1
    dut.cfg_addr.value = addr
    dut.cfg_wdata.value = val
    for n in range(cap):
        await RisingEdge(dut.clk)
        if dut.cfg_ready.value == 1:
            dut.cfg_valid.value = 0
            return n + 1
    dut.cfg_valid.value = 0
    raise AssertionError("timeout: cfg_ready did not rise within %d cycles "
                         "(write of 0x%02X to 0x%03X)" % (cap, val, addr))


async def write_reg16(dut, addr, v):
    await cfg_write(dut, addr, v & 0xFF)
    await cfg_write(dut, addr + 1, v >> 8)


async def write_table(dut, name, payload):
    assert len(payload) <= WIN_LEN[name]
    for i, b in enumerate(payload):
        await cfg_write(dut, WIN[name] + i, b)


async def configure(dut, mode, w, h):
    await cfg_write(dut, REG_MODE, mode)
    await write_reg16(dut, REG_W, w)
    await write_reg16(dut, REG_H, h)


async def commit(dut):
    await cfg_write(dut, REG_CMD, 2)
    await RisingEdge(dut.clk)
    await wait_idle(dut)
