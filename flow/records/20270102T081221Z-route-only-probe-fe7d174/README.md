# Issue #31: the codec route reproduces byte for byte, 2027-01-02

With klt's SPEF and SDF steps switched off, `klt place-and-route` finished the
codec in **44 min 42 s**. Its GDS, DEF and Verilog are **byte-identical** to the
[job that timed out](../20270102T000146Z-heavylong-route-9f2bf23/) earlier the
same day.

**This was a probe.** It ran the committed request with two fields changed,
`post_route_spef` and `post_route_sdf` from `true` to `false`
([request as run](job/place-and-route.request.json)). The committed request
still asks for both. Item 2 stays `unmet` / `no_evidence`.

## The two routes

| | `9f2bf23` | `fe7d174`, this job |
|---|---|---|
| Job | `rs-20270102T000146Z-9f2bf23-…-s00` | `rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00` |
| Instance | `i-0d8ef995e89878698`, `m6i.8xlarge` | `i-05fa0938015af62b7`, `m6i.8xlarge` |
| Image | `ami-0b9d55da80622d603` | `ami-015cfcfe55ee56ef9` |
| OpenROAD | `26Q4-1310-g98c6045c72` | the same |
| klt, threads | 0.10.18, 16 | the same |
| Ended | by the 28,800 s cap | klt exit 0 after 2,682 s |
| GDS SHA-256 | `ffdb4108…` | the same |
| DEF SHA-256 | `8b7f89dc…` | the same |
| Verilog SHA-256 | `1f3e4bb1…` | the same |

Every OpenROAD script is identical too, once the job directory in its paths is
masked. The two flags only affect steps that run after the GDS is written.

## The response

[`place-and-route.json`](s00/files/build/pnr/place-and-route.json) is the first
complete response for the codec.

| Field | Value |
|---|---|
| `status`, `stage_reached` | `ok_partial`, `route` |
| Skipped LEF rules | `LEF58_EOLENCLOSURE` on `Via1` to `Via4`, the four the flow accepts |
| `power.pdn` | `true`; placed PDN `complete`, no unconnected or crossed supplies |
| Pin-connectivity audit | `checked`, 58,251 nets, **0 open** |
| Routing DRC violations | 0 |
| Antenna violations | **12 nets** |
| Worst setup slack | -105.8 ns, over 15 corners including 1.62 V, outside the spec's views |

Three warnings matter downstream:

- The 30 um tap-cell pitch is wider than the 15 um reach that klt's gf180mcu DRC
  deck checks for, so DRC may fail on it (#32).
- Whether wiring reaches the macro supply pins was not measured (#33, #40).
- 71 tap cells and 738 end caps sit inside the macro keep-out bands.

## Why the shard reads `failed`

`flow/route-job.sh` requires a SPEF and an SDF, so it exited 1 after klt's exit
0. `flow/check-route.sh` also exits 1 on this route
([`check-route.json`](check-route.json)). Four checks fail, one is skipped and
the other nine pass:

| Check | Result | Why |
|---|---|---|
| `artifact.spef`, `artifact.sdf` | fail | The probe switched both steps off. |
| `sdf_macro_liberty` | fail | No stage script writes an SDF. |
| `worker_inputs` | fail | The worker ran the probe request (`e3568cd2…`), not the committed one (`ef229ad0…`). |
| `sdf_sram_arcs` | skip | There is no SDF to read. |

The `worker_inputs` failure is expected and correct: this route did not run the
committed request. `e3568cd2…` is the hash of the
[request as run](job/place-and-route.request.json), which differs only in the
two flags. The netlist and all seven SRAM views match the committed files.

## Item 2 envelope, rehearsed on this stream

Minted with klt 0.10.18 (`--attest 2`, with a generator and the matching
regenerated hash) and graded with the pinned 0.9.2. Nothing cites it.

- With the GDS in the checkout, item 2 reads **`met`**.
- With the GDS absent, it reads `unmet` / `unverifiable_provenance`. The `.gz`
  alone is not enough, so the `signoff` workflow needs the uncompressed file,
  either committed (99,992,842 bytes, under GitHub's 100 MiB limit) or unpacked
  before grading.

## The `--check --rerun` pass: same bytes, but klt reports drift

Job `rs-20270102T090231Z-ef5545e-91b88d6c9ba237a502ca38df32954461-s00`
(`i-013f535d96d39d861`, klt 2,705 s) ran the same probe request with
`--check <this response> --rerun`. It produced the **same GDS, DEF and Verilog a
third time** ([`artifacts.sha256`](check-pass/artifacts.sha256)).

klt exited **3, `drifted`**, so the reproduction check on #31 is **not met**. All
six drifted fields are `macros.<n>.lib.<key>`, and each differs only in the job's
own directory: `/var/tmp/eda-job-<id>/…/sram_256x32__tt_025C_3v30.lib`
([comparison](check-pass/place-and-route.check.json)). Nothing else drifted.

On this pin no fleet pass can read `match`, because every job gets a new
directory. Filed as
[klayout-tools#12660](https://github.com/2AMLogic/klayout-tools/issues/12660).
Until that is released, running both routes from one fixed path would avoid it.
That has not been tried.

## Files

- `check-pass/`: the `--check --rerun` job's comparison, logs and digests.
- `job/`: the request as run and the submitter's output.
- `group.json`, `s00/`: the collection, without the routed files (identical to
  the ones in the other record), the OpenROAD logs, the library-limit reports
  and the route guide.
