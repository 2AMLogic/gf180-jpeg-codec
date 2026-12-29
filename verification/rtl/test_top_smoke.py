"""Top-level smoke bench: jpeg_codec_top with the three macro models (issue #48).

One small colour image, one grey image and one QOI image go through the
top's pixel port with the configuration port driving mode, size and start.
Pass criteria here are the issue's: the JPEG output decodes in Pillow 10.2.0
(no error or warning, right size) and the QOI output decodes with the vendored
qoi.h (verification/rtl/qoi_dec_ref.c) to the input pixels. The byte-exact
comparison with the golden encoder is item 5 (#34); the bytes are also
compared here and reported, and a mismatch is a failure so a near-miss in the
integration cannot hide behind decodability.

Input order is the spec section 3 block order (host side): 16 x 16
macroblocks of R, G, B pixels in raster order inside the macroblock (colour),
8 x 8 blocks (grey), image raster order (QOI). Images whose size is not a
whole MCU are padded by edge replication on the host (spec section 2).
"""

import io
import math
import random
import tempfile
import warnings

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge

import cfg_host
import jpeg_golden
import qoi_golden
import qoi_ref_dec

# Every wait of `Host` on the design is bounded, and a bound that fires
# names the signal it waited for (#390). The frame bound is proportional to
# the pixel stream. Over the 216 frames of the smoke, golden and edge
# suites, only the 128- and 256-byte grey frames take more than 3.44 cycles
# per pixel byte (at most 5.12, a short frame's fixed cost, which the slack
# holds: 655 cycles for the smoke bench's 16 x 8 grey frame), so the least
# margin, the grey `odd_100x60` with output stalls
# (verification/records/20261225T1418Z-golden-edge/edge.json), is 5.0x. The
# absolute ceiling keeps the bound of the 640 x 480 bench where it was, at
# 2.7x its longest frame. A host that stalls a port on purpose stretches the
# frame, so scale the bound, ceiling included, by the slower port. The wait
# maxima come from waits_instrumentation.py and the frame counts from the
# benches' log lines, both in
# verification/records/20261225T232126Z-inject-fault-6aa390d/.
CAP = 4_000_000                 # ceiling on the cycles of one frame, any size
FRAME_SLACK = 4096              # cycles a frame may take beyond its pixel bytes
FRAME_CYCLES_PER_BYTE = 16


def frame_cap(nbytes, in_gap=0.0, out_gap=0.0):
    """Cycles a frame of `nbytes` pixel bytes may take to its `out_last` beat.

    `in_gap` / `out_gap` are the host's stall probabilities. A gap of 1 never
    opens the port, so no finite bound fits it and it is refused.
    """
    assert 0.0 <= in_gap < 1.0 and 0.0 <= out_gap < 1.0, (in_gap, out_gap)
    unstalled = min(CAP, FRAME_SLACK + FRAME_CYCLES_PER_BYTE * nbytes)
    # Input and output transfers can occur on different clocks. Allow every
    # cycle in the budget the wait of the less frequently open port.
    return math.ceil(unstalled / (1.0 - max(in_gap, out_gap)))


# ---------------------------------------------------------------- images --

def img_colour(w, h, seed):
    rng = random.Random(seed)
    out = bytearray()
    for y in range(h):
        for x in range(w):
            out += bytes((
                (x * 255) // max(w - 1, 1),
                (y * 255) // max(h - 1, 1),
                (rng.randrange(64) + 96 * ((x // 4 + y // 4) & 1)) & 255))
    return out


def img_grey(w, h, seed):
    rng = random.Random(seed)
    return bytes(((x * 9 + y * 5) + rng.randrange(40)) & 255
                 for y in range(h) for x in range(w))


def pad_ceil(v, m):
    return (v + m - 1) // m * m


def _block_stream(buf, w, h, mcu, channels):
    """Block-ordered bytes of a packed buffer: `mcu x mcu` blocks, raster inside.

    `buf` holds `h` rows of `w` pixels, `channels` bytes each. A partial
    block repeats the row's last pixel on the right and the last row at the
    bottom (spec section 2), so no padded frame is ever materialised.
    """
    pw, ph = pad_ceil(w, mcu), pad_ceil(h, mcu)
    out = bytearray()
    for my in range(0, ph, mcu):
        for mx in range(0, pw, mcu):
            x1 = min(mx + mcu, w)
            for y in range(mcu):
                row = channels * min(my + y, h - 1) * w
                out += buf[row + channels * mx:row + channels * x1]
                out += buf[row + channels * (w - 1):row + channels * w] * (mx + mcu - x1)
    return out


def colour_stream(rgb, w, h):
    """Block-ordered R, G, B bytes: 16 x 16 macroblocks, raster inside."""
    return _block_stream(rgb, w, h, 16, 3)


def grey_stream(grey, w, h):
    """Block-ordered luma bytes: 8 x 8 blocks, raster inside."""
    return _block_stream(grey, w, h, 8, 1)


# ----------------------------------------------------------------- bench --

class Host:
    """Drives pix_* / cfg_*, collects out_*; optional random stalls."""

    def __init__(self, dut, in_gap=0.0, out_gap=0.0, seed=1):
        self.dut = dut
        self.in_gap, self.out_gap = in_gap, out_gap
        self.rng = random.Random(seed)
        self.out = []
        self.cycles = 0

    async def out_monitor(self):
        d = self.dut
        while True:
            d.out_ready.value = int(self.rng.random() >= self.out_gap)
            await RisingEdge(d.clk)
            if d.out_valid.value == 1 and d.out_ready.value == 1:
                self.out.append(int(d.out_data.value))

    def last_beat(self):
        """Is an `out_last` beat accepted on the edge just waited for?

        Read from the ports, not from a flag `out_monitor` sets: which of two
        coroutines resumes first on an edge is not defined, so a flag can lag
        by a cycle and report a beat on the last allowed edge as missing.
        """
        d = self.dut
        return d.out_valid.value == 1 and d.out_ready.value == 1 and d.out_last.value == 1

    def frame_timeout(self, cap, last, sent, total):
        """The failure of a frame that used its `cap` cycles."""
        waiting = [] if last else ["out_last"]
        if sent < total:
            waiting.append("pix_ready")
        return AssertionError(
            "frame did not finish within %d cycles: still waiting for %s; "
            "sent %d of %d pixel bytes, %d output bytes"
            % (cap, " and ".join(waiting), sent, total, len(self.out)))

    async def reset(self):
        d = self.dut
        cocotb.start_soon(Clock(d.clk, 10, unit="ns").start())
        d.rst_n.value = 0
        d.pix_valid.value = 0
        d.pix_data.value = 0
        d.cfg_valid.value = 0
        d.cfg_addr.value = 0
        d.cfg_wdata.value = 0
        d.out_ready.value = 1
        for _ in range(3):
            await RisingEdge(d.clk)
        d.rst_n.value = 1
        cocotb.start_soon(self.out_monitor())
        await RisingEdge(d.clk)
        await self.wait_idle()

    async def wait_idle(self):
        await cfg_host.wait_idle(self.dut)

    async def cfg_write(self, addr, val):
        await cfg_host.cfg_write(self.dut, addr, val)

    async def configure(self, mode, w, h):
        await cfg_host.configure(self.dut, mode, w, h)

    async def run_frame(self, mode, w, h, stream):
        d = self.dut
        self.out = []
        await self.configure(mode, w, h)
        await self.cfg_write(cfg_host.REG_CMD, 1)
        assert d.status_error.value == 0, "start raised an error: cause %d" % int(d.err_cause.value)
        start_ps = cocotb.utils.get_sim_time()
        i = 0
        last = False
        cap = frame_cap(len(stream), self.in_gap, self.out_gap)
        for _ in range(cap):
            if i < len(stream) and self.rng.random() >= self.in_gap:
                d.pix_valid.value = 1
                d.pix_data.value = stream[i]
            else:
                d.pix_valid.value = 0
            await RisingEdge(d.clk)
            if d.pix_valid.value == 1 and d.pix_ready.value == 1:
                i += 1
            last = last or self.last_beat()
            if last and i == len(stream):
                break
        else:
            raise self.frame_timeout(cap, last, i, len(stream))
        d.pix_valid.value = 0
        await self.wait_idle()
        self.cycles = (cocotb.utils.get_sim_time() - start_ps) // 10_000
        assert d.status_error.value == 0
        return bytes(self.out)


def decode_jpeg(data):
    from PIL import Image
    with warnings.catch_warnings():
        warnings.simplefilter("error")
        im = Image.open(io.BytesIO(data))
        im.load()
    return im


async def jpeg_case(dut, mode_name, w, h, seed, in_gap=0.0, out_gap=0.0):
    host = Host(dut, in_gap, out_gap, seed)
    await host.reset()
    q_luma, q_chroma = jpeg_golden.quality_tables(50)     # Annex K, the reset default
    if mode_name == "colour":
        flat = img_colour(w, h, seed)
        stream = colour_stream(flat, w, h)
        got = await host.run_frame(0, w, h, stream)
    else:
        flat = img_grey(w, h, seed)
        stream = grey_stream(flat, w, h)
        got = await host.run_frame(1, w, h, stream)
    im = decode_jpeg(got)
    assert im.size == (w, h), im.size
    assert im.mode == ("RGB" if mode_name == "colour" else "L"), im.mode
    want = jpeg_golden.encode(flat, w, h, mode_name, q_luma, q_chroma)
    dut._log.info("%s %dx%d: %d bytes, %d cycles (simulated, in_gap=%.2f out_gap=%.2f)",
                  mode_name, w, h, len(got), host.cycles, in_gap, out_gap)
    assert got == want, "bytes differ from the golden encoder at index %d" % next(
        (i for i in range(min(len(got), len(want))) if got[i] != want[i]),
        min(len(got), len(want)))


@cocotb.test()
async def test_colour_decodes(dut):
    await jpeg_case(dut, "colour", 32, 16, seed=11)


@cocotb.test()
async def test_colour_padded_size(dut):
    await jpeg_case(dut, "colour", 20, 18, seed=12)


@cocotb.test()
async def test_grey_decodes(dut):
    await jpeg_case(dut, "grey", 16, 8, seed=13)


@cocotb.test()
async def test_colour_with_stalls(dut):
    await jpeg_case(dut, "colour", 32, 16, seed=14, in_gap=0.3, out_gap=0.5)


@cocotb.test()
async def test_qoi_decodes(dut):
    w, h = 12, 9
    host = Host(dut, seed=15)
    await host.reset()
    rgb = img_colour(w, h, 15)
    got = await host.run_frame(2, w, h, rgb)
    dut._log.info("qoi %dx%d: %d bytes, %d cycles (simulated)", w, h, len(got), host.cycles)
    with tempfile.TemporaryDirectory() as tmp:
        dec = qoi_ref_dec.QoiRefDec(tmp)      # one compile for the whole test
        assert dec.decode(got, bytes(rgb), w, h) == 0, "qoi.h reference rejected the output"
    assert got == qoi_golden.qoi_encode(bytes(rgb), w, h), "bytes differ from the golden QOI encoder"


# ------------------------------------- AC tables without EOB (issue #429) --

E_BAD_HUFF, E_TABLE = 3, 6
# Two length-2 codes, "00" and "01". Without EOB an 8 x 8 flat block has no
# way to end; with it, EOB is "00".
AC_NO_EOB = bytes([0, 2] + [0] * 14 + [0x01, 0x02])
AC_SPARSE_EOB = bytes([0, 2] + [0] * 14 + [0x00, 0x02])
AC_ANNEX_K = tuple(
    bytes(getattr(jpeg_golden, "ANNEX_K_AC_%s_BITS" % n))
    + bytes(getattr(jpeg_golden, "ANNEX_K_AC_%s_VALS" % n))
    for n in ("LUMA", "CHROMA"))
# Entropy scan of the flat 8 x 8 grey block, worked by hand from spec section
# 6 (Annex K DC luma, q = 16): 168 -> DC 20 = "110" "10100"; 144 -> DC 8 =
# "101" "1000"; then EOB ("00" sparse, "1010" Annex K), padded with ones.
FLAT_SCAN = {
    ("sparse", 168): b"\xd4\x3f", ("sparse", 144): b"\xb0\x7f",
    ("annexk", 168): b"\xd4\xaf", ("annexk", 144): b"\xb1\x5f",
}


def flat_grey_file(table, value):
    """The whole expected 8 x 8 grey file for AC0 table `table`."""
    q_luma, q_chroma = jpeg_golden.quality_tables(50)
    ref = jpeg_golden.encode(bytes([value]) * 64, 8, 8, "grey", q_luma, q_chroma)
    sos = b"\xff\xda\x00\x08\x01\x01\x00\x00\x3f\x00"
    head = ref[:ref.index(sos)]
    if table == "sparse":
        def dht(payload):
            return b"\xff\xc4" + (len(payload) + 3).to_bytes(2, "big") + b"\x10" + payload
        assert head.count(dht(AC_ANNEX_K[0])) == 1
        head = head.replace(dht(AC_ANNEX_K[0]), dht(AC_SPARSE_EOB))
    return head + sos + FLAT_SCAN[table, value] + b"\xff\xd9"


async def load_tables(host, **payloads):
    """Write the named tables, commit, and return the error cause."""
    for name, payload in payloads.items():
        await cfg_host.write_table(host.dut, name, payload)
    await cfg_host.commit(host.dut)
    return int(host.dut.err_cause.value)


async def clear_error(host):
    await host.cfg_write(cfg_host.REG_CMD, 4)
    await RisingEdge(host.dut.clk)
    assert host.dut.status_error.value == 0


async def expect_refused(host, mode, w=8, h=8):
    """A start needing an invalid table: TABLE_INVALID, nothing emitted."""
    d = host.dut
    host.out = []
    await host.configure(mode, w, h)
    await host.cfg_write(cfg_host.REG_CMD, 1)
    for _ in range(2000):
        await RisingEdge(d.clk)
        assert d.status_idle.value == 1 and d.pix_ready.value == 0
    assert int(d.err_cause.value) == E_TABLE and not host.out
    await clear_error(host)


async def count_last(dut, beats):
    while True:
        await RisingEdge(dut.clk)
        if dut.out_valid.value == 1 and dut.out_ready.value == 1 and dut.out_last.value == 1:
            beats.append(1)


async def flat_frames(host, table):
    """Consecutive 168 / 144 grey frames: exact bytes, one `out_last`, idle."""
    beats = []
    monitor = cocotb.start_soon(count_last(host.dut, beats))
    for n, value in enumerate((168, 144, 168), 1):
        got = await host.run_frame(1, 8, 8, bytes([value]) * 64)
        for _ in range(50):
            await RisingEdge(host.dut.clk)
        assert bytes(host.out) == got, "bytes after out_last"
        assert got == flat_grey_file(table, value), got.hex()
        assert len(beats) == n and host.dut.status_idle.value == 1
        assert decode_jpeg(got).size == (8, 8)
    monitor.cancel()


@cocotb.test()
async def test_ac0_without_eob_is_refused(dut):
    """Issue #429: commit rejects an AC0 table lacking EOB; a start is then
    refused rather than left hanging; repair works without a reset."""
    host = Host(dut, out_gap=0.5, seed=429)
    await host.reset()
    await flat_frames(host, "annexk")                # Annex K had EOB
    assert await load_tables(host, ac0=AC_NO_EOB) == E_BAD_HUFF
    assert dut.status_error.value == 1 and dut.status_idle.value == 1
    await clear_error(host)
    # the raw region still holds Annex K bytes past the two counted symbols,
    # including a 0x00; they are not part of the table
    await expect_refused(host, 1)
    await expect_refused(host, 0, 16, 16)
    # QOI needs no JPEG table
    await host.run_frame(2, 4, 4, img_colour(4, 4, 1))
    assert await load_tables(host, ac0=AC_SPARSE_EOB) == 0
    await flat_frames(host, "sparse")
    # reload a table that had EOB with one that does not
    assert await load_tables(host, ac0=AC_NO_EOB) == E_BAD_HUFF
    await clear_error(host)
    await expect_refused(host, 1)
    assert await load_tables(host, ac0=AC_ANNEX_K[0]) == 0
    await flat_frames(host, "annexk")


@cocotb.test()
async def test_ac1_without_eob_refuses_colour_only(dut):
    """AC1 is needed by colour, not by grey; repair restores colour."""
    host = Host(dut, out_gap=0.3, seed=430)
    await host.reset()
    assert await load_tables(host, ac1=AC_NO_EOB) == E_BAD_HUFF
    await clear_error(host)
    await expect_refused(host, 0, 16, 16)
    await flat_frames(host, "annexk")                # grey needs AC0 only
    assert await load_tables(host, ac1=AC_ANNEX_K[1]) == 0
    w, h = 16, 16
    rgb = img_colour(w, h, 430)
    got = await host.run_frame(0, w, h, colour_stream(rgb, w, h))
    q_luma, q_chroma = jpeg_golden.quality_tables(50)
    assert got == jpeg_golden.encode(rgb, w, h, "colour", q_luma, q_chroma)


@cocotb.test()
async def test_qoi_continuous_input(dut):
    """A ready/valid source can offer the next image while this one drains."""
    w, h = 4, 3
    frames = [img_colour(w, h, seed) for seed in (16, 17)]
    stream = b"".join(frames) + b"\xa5"  # keep valid high past the second frame too
    host = Host(dut)
    await host.reset()
    await host.configure(2, w, h)
    sent = 0

    async def drive_pixels():
        nonlocal sent
        dut.pix_valid.value = 1
        while sent < len(stream):
            dut.pix_data.value = stream[sent]
            await RisingEdge(dut.clk)
            if dut.pix_ready.value == 1:
                sent += 1
        dut.pix_valid.value = 0

    cocotb.start_soon(drive_pixels())
    for frame, rgb in enumerate(frames, start=1):
        host.out.clear()
        await host.cfg_write(cfg_host.REG_CMD, 1)
        for _ in range(frame_cap(len(rgb))):
            await RisingEdge(dut.clk)
            if host.last_beat():
                break
        else:
            raise AssertionError(f"timeout waiting for out_last on QOI frame {frame}")
        await host.wait_idle()
        assert sent == frame * 3 * w * h, f"accepted {sent} pixel bytes through frame {frame}"
        assert dut.status_busy.value == 0
        assert dut.status_error.value == 0
        assert bytes(host.out) == qoi_golden.qoi_encode(bytes(rgb), w, h)


@cocotb.test()
async def test_reset_reaches_known_idle(dut):
    """Reset-only: the Annex K default load completes and status stays known.

    The same stimulus as Host.reset but bounded to the 80 us diagnostic
    window of issue #277 (8000 cycles) instead of cfg_host.IDLE_CAP, and with
    every status pin required to be known on every cycle, so a gate-level run
    that goes unknown before the first configuration write fails here fast
    and named instead of as a wait_idle timeout.
    """
    d = dut
    cocotb.start_soon(Clock(d.clk, 10, unit="ns").start())
    d.rst_n.value = 0
    d.pix_valid.value = 0
    d.pix_data.value = 0
    d.cfg_valid.value = 0
    d.cfg_addr.value = 0
    d.cfg_wdata.value = 0
    d.out_ready.value = 1
    for _ in range(3):
        await RisingEdge(d.clk)
    d.rst_n.value = 1
    for cyc in range(8000):
        await RisingEdge(d.clk)
        for name in ("status_idle", "status_busy", "status_error", "err_cause"):
            v = str(getattr(d, name).value).lower()
            assert "x" not in v and "z" not in v, "%s unknown (%s) at cycle %d after reset" % (name, v, cyc)
        if d.status_idle.value == 1:
            assert d.status_busy.value == 0, "idle and busy both high at cycle %d" % cyc
            assert d.status_error.value == 0, "error set at cycle %d" % cyc
            return
    raise AssertionError("no idle within 8000 cycles (80 us) of reset release")
