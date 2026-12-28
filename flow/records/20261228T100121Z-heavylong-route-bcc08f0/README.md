# Issue #31 — codec route on the 0.10.13 pin, `heavylong`, 2026-12-28

Job `rs-20261228T100121Z-bcc08f0-s00` is the committed route request on
klt **0.10.13** (the pin), 16 OpenROAD threads, on the `heavylong` profile
(28,800 s ceiling). It replaces
[`rs-20261228T095443Z-2052e8f-s00`](../20261228T095443Z-heavylong-route-2052e8f/),
which the pin refused in 41 s on the request as it stood on `main`.

## Result: ended at the 28,800 s cap, after the GDS was written

**The job timed out (`state: timeout`, "job exceeded 28800s"), wall 28,789 s
(`run.json`), exit 143 on `TERM` (`partial: true`, no Spot reclaim,
`retry_count: 0`). The DEF→GDS merge finished at 10:46:00Z. Another
7 h 17 min elapsed before TERM at 18:03:03Z.** The process samples show
about one core busy in `klt` during that interval. The log ends at
`gds_write finished`, so the time spent in each subsequent operation is
unknown. No SPEF, SDF or response was collected. **Item 2 stays `unmet` /
`no_evidence`.**

Collected 2026-12-28 18:03Z from dispatch worker `loom-crew-1`
(`LOOM_WORKER_CAPABILITIES=cloud-profile:batch-runner-submit`) with
`BATCH_SUBMIT_PROFILE=batch-runner-submit flow/route-heavylong.sh --collect
rs-20261228T100121Z-bcc08f0 3000`, into
`flow/.klt/route-heavylong/rs-20261228T100121Z-bcc08f0/collection-iK7Zwu`
(gitignored; this directory holds the record copy). The job had been polled
seven times between 12:03Z and 14:12Z while still `running` / `executing`.

`flow/check-route.sh` on the record's `s00/files/build/pnr` exits 1
([`check-route.json`](check-route.json)): `response` fails (the file is
empty), so the five artifacts are not named and `netlist_is_committed` has
no response to read; `sdf_macro_liberty` fails (no SDF script);
`worker_sizes` is skipped (`klt-files.txt` is absent: the job was ended
before the final listing); `sdf_sram_arcs` is skipped (no SDF). `klt_pin`
fails on the response alone (`response: null`); the worker banner reads
`klt 0.10.13`, the pin. `worker_inputs` passes: the request, bound netlist
and SRAM views the worker hashed are the committed ones.

### Where the 28,800 s went

This is the measurement the December 27 record could not make. klt 0.10.13
times the merge's passes, and this job's script added `timeline.log` (each
file's first sight with its own mtime) and `process.log` (per-sample process
counters). Stage boundaries are the mtimes of the stage commit records and
the routed streams in `timeline.log`; klt's start is from `job.log`.

| Step | Start → end (UTC) | Wall | Outcome |
|---|---|---|---|
| klt start | 10:03:31 | — | — |
| floorplan | → 10:03:56 | 25 s | committed |
| place | → 10:06:24 | 2 min 28 s | committed |
| CTS | → 10:06:38 | 14 s | committed |
| route stage (OpenROAD, 16 threads) | 10:06:38 → 10:41:19 | **34 min 41 s** | 0 DRC errors, routed DEF and Verilog written |
| 15-corner sweep (OpenROAD) | 10:41:19 → 10:44:20 | **3 min 00 s** | 15 corner exits 0, `route.commit.json` written |
| DEF→GDS merge | 10:44:21 → 10:46:00 | **99.5 s** | `status: complete`, GDS written |
| **after the merge** | **10:46:00 → 18:03:03** | **7 h 17 min** | PID 1707 sampled with one thread and no later stage marker |

So the GDS existed 42 min 25 s after klt started. The OpenROAD route itself:
global route in 4 s plus one extra congestion iteration (total usage
5.27 %, the busiest layer 8.60 %), pin access 14 s, **detailed routing 30 min 51 s on 16 threads (3 h 12 min
CPU)** to 0 violations over six iterations (25,266 → 5,993 → 4,850 → 349 →
72 → 0), antenna repair inserting 82 diodes for 68 antenna and 82 pin
violations, and the second routing pass 2 min 32 s (2,331 → 337 → 251 → 1 →
0), leaving `antenna_violation_count: 8`. The route stage's own STA at
`tt_025C_3v30`, with the SRAM Liberty read (route Tcl lines 3–5) and
`estimate_parasitics -global_routing`, reports worst setup slack **+0.43
ns**, hold +0.82 ns, Fmax 51.09 MHz, 0.273 W and 0.78 ns skew. That is an
estimate, not evidence for item 5 (#34).

### The merge, pass by pass

`jpeg_codec_top_post_route_progress.json` (`status: complete`,
`elapsed_s: 99.5`) and the `post-route:` lines of `place-and-route.stderr`:

| Pass | Seconds |
|---|---|
| def_read | 8.1 |
| library_merge | 1.1 |
| single_pin_nets | 85.1 |
| merge_checks | 0.2 |
| min_area_repair | 0.0 |
| power_stack_repair | 0.0 |
| m4_grid_repair | 0.0 |
| via_pad_trim | 0.0 |
| dbu_refine | 0.0 |
| gds_write | 4.9 |

**The merge is not what outlives the cap.** On 0.10.0 it was the last step
known to have run; timed here, it is under two minutes. `min_area_repair`,
whose per-marker cost
[klayout-tools#11673](https://github.com/2AMLogic/klayout-tools/issues/11673)
removed in this pin, did nothing on this stream, and `single_pin_nets`, the
pass that issue still names, took 85 s.

### The 7 h 17 min after `gds_write finished`

In all 217 post-merge samples in `process.log`, the `klt` process (PID
1707) has one thread (`NLWP` = 1). Between the first sample at 10:47:36Z
and the last at 18:01:12Z, its cumulative CPU time rose from 00:03:25 to
07:16:58, about one CPU-second per wall-second. The last file to appear in
`timeline.log` is the GDS (mtime 10:45:56Z). The last stage marker in
`place-and-route.stderr` is `gds_write finished in 4.9s (99s total)`.
The job averaged 4.4 % CPU busy on 32 vCPUs (`status.json`), as on
December 27.

What runs after the merge in klt 0.10.13
([`place_and_route.py`, L1306–L1355](https://github.com/2AMLogic/klayout-tools/blob/v0.10.13/src/klayout_tools/place_and_route.py#L1306-L1355)),
in order: `audit_pin_connectivity`, which builds one flat `LayoutToNetlist`
over the whole top cell (`extract_netlist()`) and then `probe_net`s every
terminal of each routed signal net
([`place_and_route_pin_connectivity.py`, L40–L183](https://github.com/2AMLogic/klayout-tools/blob/v0.10.13/src/klayout_tools/place_and_route_pin_connectivity.py#L40-L183));
`merged_gds_well_overlap`; and `_post_route_spef_metrics`, which runs the
extraction before it writes its Tcl script. **None of the three emits a
`started` line**: `post_route_pass` is "a no-op without" the merge's active
log ([`place_and_route_post_route.py`, L243–L256](https://github.com/2AMLogic/klayout-tools/blob/v0.10.13/src/klayout_tools/place_and_route_post_route.py#L243-L256)),
so the samples cannot establish how far through this sequence PID 1707
got, how much time any operation took, or which was active at TERM. The
pin audit is a candidate because its flat extraction comes first.

The 99.5 s merge and the 7 h 17 min from merge completion to TERM are
timed separately on this run. The upstream issue tracks progress reporting
for the operations after the merge and their performance on this 3.46 mm,
600k-polygon stream.
[klayout-tools#11743](https://github.com/2AMLogic/klayout-tools/issues/11743)

### The 15-corner sweep reads the SRAM at `tt_025C_3v30` in every corner

With `default` keyed to the nominal view, the sweep loads the SRAM Liberty at
all 15 corners (corner Tcl line 4), where the December 27 sweep loaded none.
Setup slack is in ns against the 20 ns clock; parasitics are global-route
estimates. The right-hand column is the December 27 reading without a macro
view, for scale, not for comparison: the request changed, so the placement
and the route changed too.

| Corner | Setup slack | TNS | Hold slack | Dec 27, no SRAM view |
|---|---|---|---|---|
| ff_125C_1v98 | -12.65 | -3,558 | 1.41 | -10.41 |
| ff_125C_3v60 | 3.27 | 0 | 0.73 | 3.92 |
| ff_125C_5v50 | 7.94 | 0 | 0.37 | 8.07 |
| ff_n40C_1v98 | -4.71 | -130 | 1.01 | -2.23 |
| ff_n40C_3v60 | 8.25 | 0 | 0.41 | 8.99 |
| ff_n40C_5v50 | 11.27 | 0 | 0.13 | 11.65 |
| ss_125C_1v62 | -111.08 | -360,291 | 4.81 | -97.92 |
| ss_125C_3v00 | -19.63 | -10,148 | 1.70 | -17.03 |
| ss_125C_4v50 | -4.73 | -228 | 1.07 | -3.73 |
| ss_n40C_1v62 | -108.38 | -339,114 | 3.57 | -89.91 |
| ss_n40C_3v00 | -7.77 | -904 | 1.15 | -5.45 |
| ss_n40C_4v50 | 2.82 | 0 | 0.72 | 3.72 |
| tt_025C_1v80 | -33.85 | -40,324 | 2.12 | -28.08 |
| tt_025C_3v30 | **-0.15** | -0.15 | 0.86 | 1.19 |
| tt_025C_5v00 | 6.31 | 0 | 0.55 | 6.90 |

Nine of the 15 views have negative setup slack. All eight negative views
from December 27 are more negative on this route. The ninth is nominal
(`tt_025C_3v30`), which went from +1.19005 ns to −0.150298 ns. This library-limit check
uses the nominal macro Liberty at every corner and estimated global-route
parasitics. The §10 pairing uses the SRAM at 2.97 V in the ss views and
3.63 V in the ff views. #34 measures the five STA views with SPEF.

This check reproduces both counts from the saved per-corner metrics when
run from the repository root.

```sh
check_sweep() {
    jq -se --argjson expected "$2" '
        map(.timing__setup__ws) | length == 15 and all(type == "number")
        and (map(select(. < 0)) | length) == $expected
    ' "$1"/s00/files/build/pnr/klt/*_route_corner_*_metrics.json
}
check_sweep flow/records/20261227T235310Z-heavylong-route-cf285e4 8 &&
check_sweep flow/records/20261228T100121Z-heavylong-route-bcc08f0 9
```

### The routed GDS

`jpeg_codec_top.gds` is 99,306,436 bytes, SHA-256
`7daa7fdf04a6ea7485f7259819f8e640fa2e370dc780bc929dbbfa2751f8bb78`.
`klt stats --geometry-digest` (0.10.13, KLayout 0.30.14) reads the whole
file without error: one top cell, `jpeg_codec_top`; dbu 0.0005 um; bounding
box (-0.69, 0) to (3459.25, 3458.355) um; 607,305 polygons, 10,206,896
flattened; geometry digest
`sha256:b145d1b90bf212fad6476a0cd8392c0ef4460910e0bbd9d81e2b2890eb4d137d`.
It is kept as `jpeg_codec_top.gds.gz` (`gzip -9 -n`).

**That digest differs from the December 27 stream's
(`sha256:388549c3c45c6abd55c5fdc3cc988caa22edb7614c3d3a36d2e744ba28875d79`,
631,238 polygons).** This is not a reproducibility result in either
direction: the two jobs ran different requests (`ef229ad0…` with the SRAM
Liberty keyed for every corner, against `fd969b44…` without), different klt
versions (0.10.13 against 0.10.0) and different merges, and their routed
DEFs differ (98,910,015 bytes here against 98,843,877). Whether one request
reproduces on the pin is what the `--check … --rerun` pass is for, and that
pass has still not run. The rehearsal of the item-2 envelope path on the
December 27 stream stands as a rehearsal only.

Like the December 27 GDS, this one is partial evidence: the job ended before
klt reported on it (no pin-connectivity audit result, merge report or
response), and no DRC or LVS has been run on it.

### What did not finish

- **No SPEF, no SDF, no response.** No `*spef*.tcl` script was collected and
  `place-and-route.stdout` is 0 bytes. Whether extraction had begun is not
  known (above).
- **No `klt-files.txt`**: the listing is written after klt exits.
- The one stderr `Warning` (`No mapping for purpose 'BLOCKAGE'`) is KLayout's
  DEF reader inside the merge, as on every record here.

## Envelope path, rehearsed on the December 27 stream

Kept from the submission record so a later collection does not have to
rediscover it: the item-2 envelope was
minted and graded on a stand-in, the December 27 GDS (`cf285e4`, klt 0.10.0's,
from the [record](../20261227T235310Z-heavylong-route-cf285e4/) copy, SHA-256
`38c6d52d…`, 101,151,748 bytes). `--attest 2 --input` takes a regular file
inside the repository, not the gzipped record copy, so the stream was
decompressed into a gitignored `flow/.klt/` directory first.

```sh
gzip -dc <record>/s00/files/build/pnr/klt/jpeg_codec_top.gds.gz > flow/.klt/jpeg_codec_top.gds
uvx --from klayout-tools==0.10.13 klt signoff --attest 2 --input flow/.klt/jpeg_codec_top.gds --format json
```

Exit 0 in 3.9 s: `kind: generic`, `t1_item: 2`, `status: pass`, 3/3 checks
(`stream_readable`, `top_cell_non_empty` with the one top `jpeg_codec_top`,
`dbu_on_grid` at 0.0005), `provenance.klt_version: 0.10.13`,
`klayout_version: 0.30.14`, and `provenance.input.content_hash` equal to the
stream's SHA-256. A copy of `manifests/gf180-jpeg-codec.json` with a `"2"` row
naming that envelope and that hash, graded with
`uvx --from klayout-tools==0.9.2 klt signoff --manifest … --tiers-doc manifests/design-evidence-tiers.md`,
exited 3 with `t1_met_count: 4` and item 2 `met`, `input_verified: true`, in
4.2 s. Two things to carry over: the manifest row's `content_hash` is the
**stream's** hash (the envelope's `manifest_entry`), not the envelope file's;
and the 0.9.2 grader accepts a 0.10.13-minted envelope on a stream of this
size, which extends decision 0015's one-cell fixture.

What the rehearsal is not: evidence. The stand-in is not the pin's stream,
nothing cites it, and the envelope carries no `regeneration` block. The
acceptance criteria want the generator command, and `--generator` needs a
`--regenerated-hash` from an independent rerun of the request, so the
citation waits for the `--check … --rerun` pass. This job's GDS could be
attested the same way, and still is not: without a response (`power.pdn`,
`stage_reached`) there is nothing that says the flow finished, and the
geometry digest differs from the only other stream there is (above).

## What is different from the December 27 run

| | `cf285e4`, 2026-12-27 | `bcc08f0`, this job |
|---|---|---|
| klt | 0.10.0 (the image's) | **0.10.13** (`--pip`, checked by `route-job.sh`) |
| Macro Liberty in the sweep | The route stage read `tt_025C_3v30`. The 15 swept corners loaded no SRAM Liberty. | All 15 swept corners read the nominal SRAM Liberty (`default` key) with estimated parasitics. |
| Post-route SPEF STA | No SPEF STA script or SDF collected. | Configured to read the nominal SRAM Liberty. Runtime verification is open. The collection has no SPEF STA script, invocation or SDF (`check-route.json` lists `sdf_macro_liberty` as `fail` with `scripts: []`). |
| Post-route steps | no per-pass timing | the merge names each pass on stderr and in `*_post_route_progress.json` (#10927); `min_area_repair` without the per-marker layer cost (`99b576f0`) |
| Job script | copies the working directory every 120 s | the same, plus `timeline.log` and `process.log` |
| Request SHA-256 | `fd969b44…` | `ef229ad0fe0b17cf9fe02ef2c200b93cc36375084f32c367ce02fe55c07f693b` |
| Detailed route | 19 min 03 s | 30 min 51 s |
| Merge | not timed | 99.5 s |
| Merge completion to TERM | Unknown. The GDS was collected, but the sweep and merge were untimed and no merge-completion timestamp was recorded. | 7 h 17 min (10:46:00Z to 18:03:03Z). Individual post-merge operations were untimed. |

Everything else is the committed input: bound netlist `57dbe8c4…`, the seven
SRAM views at the `6727ff0` pin of `reuse.lock.json`, PDK `open_pdks
f6eeac7d`, `threads: 16`, `target_stage: route`, `post_route_spef` and
`post_route_sdf: true`.

## Files

- `job/` — the submission as made: `job.json` (`source_sha256`, cap 28,800 s,
  Spot), `spec.json` (`pip: klayout-tools==0.10.13`), the fleet's launch
  record, the status 10 s after the script started, the captured submitter
  output, the job script as the tarball carried it and the tarball's SHA-256;
  `job/preflight.txt` is the pin's pre-stage check on this request.
- `group.json`, `s00/run.json`, `s00/status.json`, `s00/harness.log` — the
  collection's shard status: `timeout`, exit 143, wall 28,789 s,
  `partial: true`.
- `s00/files/build/pnr/environment.txt` — klt 0.10.13, OpenROAD
  `26Q4-1310-g98c6045c72`, KLayout 0.30.14, Yosys 0.68+, PDK `open_pdks
  f6eeac7d` (the pin), `compatibility: match`, and the worker's SHA-256 of
  the request, bound netlist and SRAM views.
- `s00/files/build/pnr/job.log`, `place-and-route.stderr` — as the worker left
  them. `place-and-route.stdout` (0 bytes) is the worker's
  `place-and-route.json`, renamed: an empty file is not valid JSON and fails
  the repository lint. `pdk.env.txt` (0 bytes) is `flow/pdk.env`'s silent
  success.
- `s00/files/build/pnr/timeline.log` — each working-directory file's first
  sight and its mtime; the stage boundaries above.
- `s00/files/build/pnr/process.log` — the per-sample counters, **reduced**:
  command lines are cut to the executable, the stage script's and the metrics
  file's names, and the job directory is `<job-dir>`. The raw log, with full
  command lines, is not committed.
- `s00/files/build/pnr/klt/` — every stage script, metrics and commit record,
  the 20 `openroad-logs/` directories, the library-limit reports, the two
  empty route DRC reports, the merge's progress record, and the routed
  streams gzip'd (`gzip -9 -n`):
  - `jpeg_codec_top.gds.gz` → `jpeg_codec_top.gds`, 99,306,436 bytes, SHA-256
    `7daa7fdf04a6ea7485f7259819f8e640fa2e370dc780bc929dbbfa2751f8bb78`
  - `jpeg_codec_top.def.gz` → `jpeg_codec_top.def`, 98,910,015 bytes, SHA-256
    `ee389b903ed6e97c9c0af39a8d3b3df0ec0e1e196d031646cc1a2c5073b567cb`
  - `jpeg_codec_top.v.gz` → `jpeg_codec_top.v`, 11,963,297 bytes, SHA-256
    `21ec1eaa7f4fd415f7d20f55b5fe318a32cab9e054b987978786279bae563cac`
- Not kept: the intermediate `*.place.def` / `*.cts.def` (43 MB each) and
  the `.odb` checkpoints (never copied).
- `check-route.json` — `flow/check-route.sh` on the collection (exit 1).

The routed DEF is OpenROAD's `write_def` output with its own DRC clean; no DRC
deck has been run on it or on the GDS.

### Replaying the checker

`flow/check-route.sh` needs the original file name, so restore it in a scratch
copy (from the repository root):

```sh
scratch=$(mktemp -d)
cp -r flow/records/20261228T100121Z-heavylong-route-bcc08f0/s00/files/build/pnr/. "$scratch"
mv "$scratch/place-and-route.stdout" "$scratch/place-and-route.json"
flow/check-route.sh "$scratch"    # exits 1; only "dir" differs from check-route.json
```

## Setup

| Input | Value |
|---|---|
| Group / job | `rs-20261228T100121Z-bcc08f0` / `rs-20261228T100121Z-bcc08f0-s00`, job kind `repo-script`, profile `heavylong`, one shard |
| Source | `git archive bcc08f0` of `flow/place-and-route.json`, `flow/netlist-pnr/`, `flow/macros/`, `flow/pdk.env`, `flow/route-job.sh` (SHA-256 `413170a706e05c201ba681175344dda86517c1c843b9a131e8ea214fe0e17964`) |
| Request | SHA-256 `ef229ad0fe0b17cf9fe02ef2c200b93cc36375084f32c367ce02fe55c07f693b`: `threads: 16`, `target_stage: route`, `post_route_spef` / `post_route_sdf: true`, three `sram_256x32` macros whose `lib` keys `tt_025C_3v30` and `default` to the measured `tt_025C_3v30` view, 30 % utilisation, 20 ns clock |
| Bound netlist | `flow/netlist-pnr/jpeg_codec_top_pnr.v`, SHA-256 `57dbe8c4c8000de8a41874e22752d6e1b837eb3d3378ba32c93d887d53d78f35` |
| Instance | `i-040c6b54f10d23e14`, `m6i.8xlarge`, 32 vCPU / 16 physical cores, 123 GiB, Spot, `us-east-1d`; launched 10:02:12Z, executing from 10:03:03Z, klt started 10:03:31Z, `SIGTERM` 18:03:03Z (`job/launch-record.json`, `job/status.submitted.json`, `s00/harness.log`) |
| Image | `ami-0acb2e711dd62cf72`, `eda-batch-runner-heavy`, PinDigest `47c3d107a417…` (the submitter's `stale image` warning, as on every record here); klt 0.10.13 installed into the job venv by `--pip`, the image's own 0.10.0 untouched |
| Job cap | 28,800 s (`job/job.json` `timeout_seconds`) |
| Command | `flow/route-job.sh` → `klt place-and-route flow/place-and-route.json --pdk gf180mcuD --backend local --format json`, the request's own `threads: 16` governing |
| Submitted | 10:01:21Z from `loom-crew-10` (`cloud-profile:batch-runner-submit`) with 2am `infra/aws/repo-script-submit.py` (`--no-wait --wait-for-capacity 600`), from a clean worktree at `bcc08f0` |

Before resubmitting, the pin's pre-stage checks were run on this request
from `loom-crew-10` against the pinned PDK; the preflight captured in
[`job/preflight.txt`](job/preflight.txt) exited 0 on this request and
reproduced the previous job's refusal on the request as it stood on `main`.
