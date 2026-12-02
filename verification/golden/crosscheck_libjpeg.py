#!/usr/bin/env python3
"""Spec section 11 cross-checks of the golden JPEG model against libjpeg-turbo.

For every image, quality and mode:
  1. decodability: the golden file decodes in Pillow without error or warning;
  2. arithmetic: its entropy-coded segment equals the one Pillow/libjpeg-turbo
     writes for the same pixels (Annex K tables scaled to the quality).

Sizes that are not a multiple of the MCU (16 colour, 8 grey) follow decision
record 0006 (option A, spec section 2): libjpeg is fed the image the host would
send, edge-replicated to a whole MCU, because libjpeg's own edge handling on
the true-size image (dummy luma blocks, chroma-edge rows) is not the contract.
The golden model still encodes the true-size image and pads it itself.

Exit status: 0 every case passed, 1 a case failed (also what --negative-control
must produce), 2 the check did not run (Pillow missing or not 10.2.0).

Images are the small colour and grey fixtures of the spec section 12
reference set, generated directly with the image functions of
verification/images/gen_images.py (no PNM file is parsed; the serialized
corpus stays covered by gen_images.py --check).  One new timestamped JSON
record is written per normal run under verification/records/ (append-only);
the negative control writes none.
"""
import argparse
import datetime
import hashlib
import io
import json
import os
import sys
import warnings

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "images"))
import gen_images  # noqa: E402
import jpeg_golden as g  # noqa: E402

PILLOW_REQUIRED = "10.2.0"
QUALITIES = (10, 50, 75, 95)
SIZES = ((16, 16), (64, 48))
# Not multiples of 16 (decision record 0006): top-left crops of scene_fbm.
# scene_fbm hashes pixel coordinates (gen_images.py), so a crop of the
# ODD_SIZES bounding box equals the same crop of the full 640x480 image.
ODD_SIZES = ((100, 60), (104, 48), (100, 48), (64, 50), (64, 56), (64, 60),
             (80, 56))


def reference_images():
    """Yield (name, w, h, rgb, grey) for the small spec section 12 reference set.

    RGB comes straight from the gen_images.py image functions and grey from
    the luma of the same pixels.  640x480 is left out on purpose: the
    pure-Python golden encoder is too slow for a per-quality sweep there.
    """
    for name, fn in sorted(gen_images.IMAGES):
        for w, h in SIZES:
            rgb = fn(w, h)
            assert len(rgb) == 3 * w * h
            yield (name, w, h, rgb, gen_images.luma(rgb))
    max_w = max(w for w, _ in ODD_SIZES)
    max_h = max(h for _, h in ODD_SIZES)
    base = gen_images.scene_fbm(max_w, max_h)
    for w, h in ODD_SIZES:
        rgb = gen_images.crop(base, max_w, w, h)
        yield ("scene_fbm_crop", w, h, rgb, gen_images.luma(rgb))


def host_pad(pixels, w, h, channels, mcu):
    """Edge-replicate to a whole MCU, as the host does (spec section 2)."""
    pw, ph = -(-w // mcu) * mcu, -(-h // mcu) * mcu
    out = bytearray()
    for y in range(ph):
        row = pixels[min(y, h - 1) * w * channels:(min(y, h - 1) + 1) * w * channels]
        out += row + row[-channels:] * (pw - w)
    return bytes(out), pw, ph


def run_case(Image, pixels, w, h, mode, quality, round_delta):
    """Return (verdict dict, ac_clamps)."""
    lq, cq = g.quality_tables(quality)
    stats = {}
    pil_mode = "RGB" if mode == "colour" else "L"
    golden = g.encode(pixels, w, h, mode, lq, cq, stats, round_delta)

    ref = io.BytesIO()
    kw = {"subsampling": 2} if mode == "colour" else {}
    ref_px, rw, rh = host_pad(pixels, w, h, 3 if mode == "colour" else 1,
                              16 if mode == "colour" else 8)
    Image.frombytes(pil_mode, (rw, rh), ref_px).save(
        ref, "JPEG", quality=quality, optimize=False, **kw)

    decodable, why = True, ""
    try:
        with warnings.catch_warnings():
            warnings.simplefilter("error")
            im = Image.open(io.BytesIO(golden))
            im.load()
            if im.size != (w, h) or im.mode != ("RGB" if mode == "colour" else "L"):
                decodable, why = False, "decoded size/mode %r %s" % (im.size, im.mode)
    except Exception as exc:  # noqa: BLE001 - any decoder complaint is a failure
        decodable, why = False, "%s: %s" % (type(exc).__name__, exc)

    same = g.scan_bytes(golden) == g.scan_bytes(ref.getvalue())
    return {"decodable": decodable, "scan_identical": same,
            "scan_bytes": len(g.scan_bytes(golden)),
            "detail": why, "pass": decodable and same}, stats.get("ac_clamps", 0)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--negative-control", action="store_true",
                    help="perturb the section 5 rounding constant; must exit 1")
    ap.add_argument("--record-dir", default=os.path.join(HERE, "..", "records"))
    ap.add_argument("--no-record", action="store_true")
    args = ap.parse_args(argv)

    try:
        import PIL
        from PIL import Image, features
    except ImportError:
        print("Pillow is not importable; cross-check did not run", file=sys.stderr)
        return 2
    if PIL.__version__ != PILLOW_REQUIRED:
        print("Pillow %s found, %s required; cross-check did not run"
              % (PIL.__version__, PILLOW_REQUIRED), file=sys.stderr)
        return 2
    turbo = features.version("libjpeg_turbo")
    round_delta = 1 if args.negative_control else 0

    cases, clamps = [], 0
    for name, w, h, rgb, grey in reference_images():
        for mode, pixels in (("colour", rgb), ("grey", grey)):
            for q in QUALITIES:
                verdict, c = run_case(Image, pixels, w, h, mode, q, round_delta)
                clamps += c
                cases.append(dict(image=name, size="%dx%d" % (w, h),
                                  mode=mode, quality=q, **verdict))
    failed = [c for c in cases if not c["pass"]]
    for c in failed:
        print("FAIL %(image)s %(size)s %(mode)s q=%(quality)d decodable=%(decodable)s "
              "scan_identical=%(scan_identical)s %(detail)s" % c)
    print("%d cases, %d failed (Pillow %s, libjpeg-turbo %s%s)"
          % (len(cases), len(failed), PIL.__version__, turbo,
             ", NEGATIVE CONTROL" if args.negative_control else ""))

    if not args.negative_control and not args.no_record:
        now = datetime.datetime.now(datetime.timezone.utc)
        with open(os.path.join(HERE, "jpeg_golden.py"), "rb") as f:
            model_sha = hashlib.sha256(f.read()).hexdigest()
        record = {
            "kind": "golden-vs-libjpeg-turbo crosscheck (spec/codec.md section 11)",
            "timestamp_utc": now.strftime("%Y-%m-%dT%H:%M:%SZ"),
            "pillow": PIL.__version__,
            "libjpeg_turbo": turbo,
            "python": sys.version.split()[0],
            "golden_model_sha256": model_sha,
            "image_source": "verification/images/gen_images.py image "
                            "functions, generated directly "
                            "(spec section 12 reference set)",
            "qualities": list(QUALITIES),
            "sizes": sorted({c["size"] for c in cases}),
            "ac_clamps_total": clamps,
            "cases_total": len(cases),
            "cases_failed": len(failed),
            "cases": cases,
        }
        os.makedirs(args.record_dir, exist_ok=True)
        path = os.path.join(args.record_dir, "crosscheck-%s.json"
                            % now.strftime("%Y%m%dT%H%M%SZ"))
        with open(path, "x") as f:  # "x": never overwrite an earlier record
            json.dump(record, f, indent=1)
            f.write("\n")
        print("record:", os.path.relpath(path))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
