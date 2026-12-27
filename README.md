# gf180-jpeg-codec

An image codec on the [gf180mcu](https://github.com/google/gf180mcu-pdk)
open PDK — a baseline JPEG encoder plus a QOI-class lossless path — designed
by AI agents driving
[klayout-tools](https://github.com/2AMLogic/klayout-tools) and the
open-source cocotb + Icarus, Yosys and OpenROAD flow.

**Status: specification ratified.** The repository includes the software golden
encoders (`verification/golden/`), encoder RTL (`rtl/jpeg_codec_top.v`) and
synthesized netlist (`flow/netlist/jpeg_codec_top_synth.v`). On December 27,
all 180 RTL cases passed after the QOI index reset (#408). The 20 QOI cases
and two JPEG controls also passed at zero delay on the generic gate mapping
and the regenerated GF180 netlist (`cb65e6fc…`, SHA-256).
[QOI reset verification](verification/records/20261227T2048Z-generic-gl-666b440a/README.md).
On December 25, the full suite passed on RTL (`da3871d`) and on the
GF180 netlist of that revision (`6aa390d0…`) at zero delay.
[Gate-level suite](verification/records/20261225T195029Z-golden-gl-6aa390d/README.md) ·
[RTL suite](verification/records/20261225T203443Z-golden-rtl-da3871d/README.md). Earlier records:
[RTL suite, November 5](verification/records/top-golden-20261105T050638Z.json) ·
[gate-level suite on `e32b0e8b…`, November 6](verification/records/20261106T1803Z-golden-gl-e32b0e8/README.md) ·
[reset and case 47, November 26](verification/records/20261126T0320Z-reset-gl-6aa390d/README.md).

With the 13-cycle DCT (`c04ef09`), three simulated 640 × 480 colour frames
on `scene_fbm` and `noise_max_entropy` took 1,498,496 to 1,498,550 cycles
from frame start through `out_last`. All three matched the golden encoder
byte for byte. The slowest case (`noise_max_entropy`, quality 95) used
89.9% of the 1,666,667-cycle frame period, equivalent to a simulated
33.37 frames/s at the 50 MHz signoff clock.
[Frame-cycle results](verification/records/20261126T0054Z-frame-cycles-depth13-c04ef09/README.md).

In pre-route timing, `jc_dct` meets setup at all five §10 views, with
+0.63 ns of slack at `ss_125C_3v00`.
[DCT timing](flow/records/20261126T000252Z-49ecc4e/summary.md).
The earlier all-module run found negative setup slack at that view for
`jc_bitpack` (−1.57 ns), `jc_header_gen` (−1.80 ns), `jc_huff` (−2.71 ns),
`jc_qoi` (−2.36 ns) and `jc_table_load` (−4.87 ns). Both runs estimate cell
delays only and exclude wire parasitics, SRAM paths and inter-module paths.
[All-module timing](flow/records/20261118T170201Z-55a500a/summary.md).

For place-and-route, `flow/bind-sram.sh` renames the SRAM macro type
`gf180_sram_256x32` to the LEF master `sram_256x32` in a derived netlist.
[SRAM binding script](flow/bind-sram.sh) · [PR #351](https://github.com/2AMLogic/gf180-jpeg-codec/pull/351).
On December 10, 2026, floorplanning, placement and clock-tree synthesis
completed before the two-hour session limit stopped detailed routing. The
transcript was not retained. Routed layout and post-route timing are pending.
[Full-route attempt notes](flow/README.md#full-route-attempt-2026-12-10-issue-31-not-evidence-item-2-still-unmet).

**Built agent-native.** Every specification, decision record, testbench, and
line of documentation here is produced by AI agents working from a ratified
spec and an append-only evidence trail — not human-authored work that agents
merely assisted with. Verification is the product: every claim traces to a
recorded result. Where the agents hit friction with the open-source tooling —
most often [klayout-tools](https://github.com/2AMLogic/klayout-tools) — that
friction is filed as a public issue against the tool itself, so the fix
benefits everyone using gf180mcu, not just this repo.

## Why this block, on this node

Open RTL for JPEG and for simple lossless image formats exists, but to our
knowledge no open image codec has been carried through to a tape-out on an
open PDK. A codec is a good digital canary because its correctness is
unusually crisp — the output bitstream either matches a reference encoder
byte for byte or it does not — and because it mixes datapath styles the
fleet has not combined in one block: a fixed-point 2-D DCT, quantization,
zig-zag reordering, Huffman entropy coding with bit-level packing, and
line or block buffering in on-chip memory.

## Standing on public prior art

- **Baseline JPEG** is ITU-T T.81 / ISO/IEC 10918-1: sequential DCT-based
  coding, 8-bit samples, Huffman entropy coding. Conformance is checked by
  decoding with a reference decoder and by byte-exact comparison against a
  software golden encoder using identical tables.
- **QOI** ("Quite OK Image" format) is a small, fully specified lossless
  format whose encoder is a few hundred lines of software — a cheap second
  path that exercises byte-stream packing without a transform.

## Scope

- **In scope**: the encoder datapath (colour conversion, chroma subsampling,
  DCT, quantization, entropy coding, JFIF framing), the QOI encoder, the
  input buffering, and the physical design and timing closure of the whole.
- **Not in scope**: progressive or arithmetic-coded JPEG, a processor (the
  host is external), a camera or display interface, and designing an SRAM
  macro — on-chip buffers either use the fleet's
  [gf180-sram](https://github.com/2AMLogic/gf180-sram) macro or are
  standard-cell RAM, decided by adopt-or-record in `spec/`.

## Target specification (ratified 2026-10-17 — [spec/codec.md](spec/codec.md), issue #3)

| Parameter | Target | Fallback | Stretch |
|---|---|---|---|
| JPEG mode | baseline encoder, YCbCr 4:2:0, 8-bit, RGB in, full JFIF file out | baseline encoder, greyscale | + baseline decoder (deferred) |
| Lossless path | QOI encoder, RGB, raster input | — | + QOI decoder (deferred) |
| Resolution / rate | 640 x 480 at 30 frames/s: 3.617 cycles/sample at 50 MHz | 320 x 240 at 15 frames/s: 21.70 cycles/sample at 25 MHz | 1280 x 720 at 30 frames/s: 2.411 cycles/sample at 100 MHz |
| Input order | block-ordered: 16 x 16 macroblocks, one double-buffered (768 B) | 8 x 8 blocks | — |
| Tables | runtime-loadable quantization and Huffman tables (DQT/DHT payloads) | fixed standard (Annex K) tables | — |
| Arithmetic | libjpeg "islow" DCT, 13-bit constants; integer colour conversion; bit for bit in `spec/codec.md` | same | — |
| Library, supply | `gf180mcu_fd_sc_mcu9t5v0`, 3.3 V | same | same |
| Signoff clock (post-route STA, slow corner `ss_125C_3v00`) | 50 MHz | 25 MHz | 100 MHz |
| Memory | 3 x `gf180-sram` 256 x 32 macros (740 words) | same | — |
| Correctness | byte-exact against the committed software golden encoder | — | — |
| Signoff | DRC + LVS clean, STA closed at the five library views of `spec/codec.md` §10 | — | — |

Every row is ratified or deferred, with owner, in [spec/codec.md](spec/codec.md);
the decisions are in [spec/decision-records](spec/decision-records).

Maturity ladder: spec ratified → golden model committed → RTL byte-exact on
the reference image set → synthesized with timing met → placed and routed,
DRC/LVS-clean → post-route multi-corner STA closed → shuttle seat →
measured silicon. **Current position: RTL byte-exact on the reference image
set**. Pre-route setup violations still prevent advancement to "synthesized
with timing met." For the dated position snapshot and the plan of work, see
[`ROADMAP.md`](ROADMAP.md) — it carries its own `Status as of <date>,
main @ <sha>` stamp and describes that commit, not the current tree.

## Repo layout

```
spec/          ratified spec + decision records
rtl/           encoder datapath, entropy coder, QOI path, buffers
verification/  golden encoder, reference image set, cocotb testbenches
flow/          synthesis, place-and-route and STA requests, the committed netlist, run records
layout/        GDS + DRC/LVS reports + STA reports (klayout-tools driven)
manifests/     block manifest, attestation envelopes, the tier-verdict record
measurements/  silicon characterization (empty until tape-out)
```

## Reproducing results

Progress toward the first maturity tier is tracked in
[#4](https://github.com/2AMLogic/gf180-jpeg-codec/issues/4), and graded
mechanically by `manifests/` (see [manifests/README.md](manifests/README.md)).

```console
bash .github/scripts/lint.sh            # PDK-free lint, same as CI
python3 -m unittest discover -s verification/golden -p 'test_*.py'
                                        # item 9 cold start (stdlib only, no simulator)
pip install klayout-tools==0.9.2        # then regenerate the item-9 and item-10 attestations:
klt signoff --attest 9 --inventory manifests/attest/item9.inventory.json \
            -o manifests/attest/item9.json
klt signoff --attest 10 --inventory manifests/attest/item10.inventory.json \
            -o manifests/attest/item10.json
# ...and the tier verdict:
klt signoff --manifest manifests/gf180-jpeg-codec.json \
            --tiers-doc manifests/design-evidence-tiers.md \
            --format json > manifests/gf180-jpeg-codec.signoff.json
```

Each evidence directory adds its own cold-start command here as it lands.

## License

Apache License 2.0 — see [LICENSE](LICENSE).
