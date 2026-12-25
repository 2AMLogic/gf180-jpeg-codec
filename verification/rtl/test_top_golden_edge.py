"""Edge cases of the top-level golden comparison (issue #383).

Two conditions test_top_golden.py leaves to the smoke bench, compared byte for
byte with the golden models on `jpeg_codec_top`:

* `odd_100x60` (spec section 12), a size that is not a whole number of MCUs.
  Colour and grey host streams are padded by edge replication (spec section
  2); SOF0 must carry the true size. QOI is raster order with no padding.
* Stalled ports. `noise_max_entropy` 64 x 48 and `odd_100x60`, in all three
  modes, run with no stalls, with input gaps, with output stalls and with
  both, at fixed seeds. Every run must equal the same golden bytes, so a
  stalled output equals the unstalled one.

Stalls are counted from what happened at the ports, not from the configured
probability: `in_gap_cycles` is `pix_ready && !pix_valid` with pixel bytes
still to send, `out_stall_cycles` is `out_valid && !out_ready`. Each run
asserts the count is non-zero where that port was stalled and zero where it
was not.

The `test_wrong_padding_*` cases are negative controls: the same comparison
with a zero-padded host stream must mismatch.

A separate module so that the 180-case record shape of test_top_golden.py is
unchanged. Set GOLDEN_EDGE_JSON to a path to get the per-case figures.
"""

import hashlib
import json
import os
import sys

import cocotb
from cocotb.triggers import RisingEdge

HERE = os.path.dirname(os.path.abspath(__file__))
for sub in (".", "../golden", "../images"):
    p = os.path.normpath(os.path.join(HERE, sub))
    if p not in sys.path:
        sys.path.insert(0, p)

import gen_images  # noqa: E402
import jpeg_golden  # noqa: E402
import qoi_golden  # noqa: E402
# Import names, never the module: its 180 tests must not be collected here.
from test_top_golden import _sums, first_diff, load_image, load_quant  # noqa: E402
from test_top_smoke import Host, colour_stream, grey_stream, pad_ceil  # noqa: E402

ODD = ("odd_100x60", 100, 60)
NOISE = ("noise_max_entropy", 64, 48)
QUALITIES = (10, 50, 95)
STALL_QUALITY = 95                      # the longest JPEG output of the three
# kind -> (in_gap, out_gap) probabilities per cycle
STALLS = {"none": (0.0, 0.0), "in": (0.3, 0.0), "out": (0.0, 0.5), "both": (0.3, 0.5)}
MODES = {"colour": 0, "grey": 1, "qoi": 2}

_ODD = None
_ROWS = []


def load_odd():
    """(rgb, grey) of odd_100x60, built as gen_images does and hash-checked."""
    global _ODD
    if _ODD is None:
        _, w, h = ODD
        rgb = gen_images.crop(gen_images.scene_fbm(640, 480), 640, w, h)
        grey = gen_images.luma(rgb)
        for fname, blob in (("odd_100x60.ppm", gen_images.ppm(w, h, rgb)),
                            ("odd_100x60_grey.pgm", gen_images.pgm(w, h, grey))):
            got = hashlib.sha256(blob).hexdigest()
            assert got == _sums()[fname], "%s does not match SHA256SUMS" % fname
        _ODD = (rgb, grey)
    return _ODD


def load(image):
    name, w, h = image
    return load_odd() if name == ODD[0] else load_image(name, w, h)


def zero_padded_stream(buf, w, h, mcu, channels):
    """The host stream with the wrong padding: zeros instead of replication."""
    pw, ph = pad_ceil(w, mcu), pad_ceil(h, mcu)
    padded = bytearray(channels * pw * ph)
    for y in range(h):
        padded[channels * pw * y:channels * (pw * y + w)] = \
            buf[channels * w * y:channels * w * (y + 1)]
    stream = (colour_stream if mcu == 16 else grey_stream)
    return stream(bytes(padded), pw, ph)


def sof0_size(jpeg):
    """(width, height) from the SOF0 segment, walking the marker segments."""
    assert jpeg[:2] == b"\xff\xd8", "no SOI"
    i = 2
    while i + 4 <= len(jpeg):
        assert jpeg[i] == 0xFF, "marker expected at %d" % i
        if jpeg[i + 1] == 0xC0:
            return (int.from_bytes(jpeg[i + 7:i + 9], "big"),
                    int.from_bytes(jpeg[i + 5:i + 7], "big"))
        assert jpeg[i + 1] != 0xDA, "scan reached without SOF0"
        i += 2 + int.from_bytes(jpeg[i + 2:i + 4], "big")
    raise AssertionError("no SOF0")


async def count_stalls(dut, total, counts):
    """Observe both ports on every edge until killed."""
    sent = 0
    while True:
        await RisingEdge(dut.clk)
        ready, valid = dut.pix_ready.value == 1, dut.pix_valid.value == 1
        if ready and valid:
            sent += 1
        elif ready and sent < total:
            counts["in_gap_cycles"] += 1
        if dut.out_valid.value == 1 and dut.out_ready.value != 1:
            counts["out_stall_cycles"] += 1


async def run_case(dut, mode, image, quality=None, stall="none", seed=383,
                   zero_pad=False):
    """Run one frame; return (got, golden, port counts, cycles)."""
    name, w, h = image
    rgb, grey = load(image)
    host = Host(dut, *STALLS[stall], seed=seed)
    await host.reset()
    if mode == "qoi":
        stream = rgb
        want = qoi_golden.qoi_encode(bytes(rgb), w, h)
    else:
        q_luma, q_chroma = jpeg_golden.quality_tables(quality)
        await load_quant(host, q_luma, q_chroma)
        flat, block, mcu, ch = ((rgb, colour_stream, 16, 3) if mode == "colour"
                                else (grey, grey_stream, 8, 1))
        stream = (zero_padded_stream(flat, w, h, mcu, ch) if zero_pad
                  else block(flat, w, h))
        want = jpeg_golden.encode(flat, w, h, mode, q_luma, q_chroma)
    counts = {"in_gap_cycles": 0, "out_stall_cycles": 0}
    counter = cocotb.start_soon(count_stalls(dut, len(stream), counts))
    got = await host.run_frame(MODES[mode], w, h, stream)
    counter.cancel()
    return got, want, counts, host.cycles


def record(dut, row):
    dut._log.info("%s", " ".join("%s=%s" % kv for kv in row.items()))
    _ROWS.append(row)
    path = os.environ.get("GOLDEN_EDGE_JSON")
    if path:
        with open(path, "w") as f:
            json.dump({"kind": "golden-edge", "cycles_are": "simulated",
                       "cases": _ROWS}, f, indent=2)
            f.write("\n")


async def golden_case(dut, mode, image, quality=None, stall="none", seed=383):
    got, want, counts, cycles = await run_case(dut, mode, image, quality, stall, seed)
    name, w, h = image
    record(dut, {"mode": mode, "image": name, "width": w, "height": h,
                 "quality": quality, "stall": stall, "seed": seed,
                 "bytes": len(got), "golden_bytes": len(want),
                 "sha256": hashlib.sha256(got).hexdigest(), "cycles": cycles,
                 **counts, "match": got == want})
    assert got == want, "%d bytes vs golden %d, first difference at index %d" % (
        len(got), len(want), first_diff(got, want))
    if mode != "qoi":
        assert sof0_size(got) == (w, h), "SOF0 says %dx%d" % sof0_size(got)
    in_gap, out_gap = STALLS[stall]
    for key, gap in (("in_gap_cycles", in_gap), ("out_stall_cycles", out_gap)):
        assert (counts[key] > 0) == (gap > 0), "%s = %d with stall=%s" % (key, counts[key], stall)


@cocotb.parametrize(quality=QUALITIES)
async def test_odd_colour_golden(dut, quality):
    await golden_case(dut, "colour", ODD, quality)


@cocotb.parametrize(quality=QUALITIES)
async def test_odd_grey_golden(dut, quality):
    await golden_case(dut, "grey", ODD, quality)


@cocotb.test()
async def test_odd_qoi_golden(dut):
    await golden_case(dut, "qoi", ODD)


@cocotb.parametrize(mode=tuple(MODES), image=(NOISE, ODD), stall=tuple(STALLS))
async def test_stalled_golden(dut, mode, image, stall):
    await golden_case(dut, mode, image, None if mode == "qoi" else STALL_QUALITY, stall)


@cocotb.parametrize(mode=("colour", "grey"))
async def test_wrong_padding_is_detected(dut, mode):
    got, want, _, _ = await run_case(dut, mode, ODD, 50, zero_pad=True)
    assert sof0_size(got) == ODD[1:]
    assert got != want, "zero padding produced the golden bytes"
    dut._log.info("negative control %s: zero padding differs at index %d (%d vs %d bytes)",
                  mode, first_diff(got, want), len(got), len(want))
