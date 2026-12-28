# Issue #31 — codec route on the fleet's `heavylong` profile, 2026-12-27/28

One `repo-script` job ran the committed route request on the heavy image
under the `heavylong` profile (28,800 s ceiling), after two attempts
exceeded the `heavy` profile's 7,200 s
([December 27 batch record](../20261227T194625Z-batch-route-a86ad08/)).
Submitted 2026-12-27 23:53:10Z from dispatch worker `loom-crew-10`
(`LOOM_WORKER_CAPABILITIES=cloud-profile:batch-runner-submit`) with 2am
`352743387`'s `infra/aws/repo-script-submit.py` (`--no-wait
--wait-for-capacity 600`), from a clean worktree at `cf285e4` (branch
`feature/issue-31`).

## Result: ended at the 28,800 s cap, after routing completed

**The job timed out (`state: timeout`, "job exceeded 28800s"), wall 28,795 s
(`run.json`), exit 143 on `TERM` (`partial: true`, no Spot reclaim,
`retry_count: 0`). It is the first codec route attempt past 7,200 s, and the
first in which the OpenROAD route finished.** The harness ended it while klt
was merging the routed DEF into GDS. No SPEF or SDF was written and the
response is empty. Collected 2026-12-28 07:55:53Z from `loom-crew-11` with
`flow/route-heavylong.sh --collect rs-20261227T235310Z-cf285e4`, into
`flow/.klt/route-heavylong/rs-20261227T235310Z-cf285e4/collection-lY68ma`
(gitignored; this directory holds the record copy). **Item 2 stays `unmet` /
`no_evidence`.**

`flow/check-route.sh` on the record's `s00/files/build/pnr` exits 1
([`check-route.json`](check-route.json)): `response` fails (the file is
empty), so the five artifacts are not named, `klt_pin` fails (the worker ran
klt 0.10.0, not the 0.10.13 pin), `sdf_macro_liberty` fails (no SDF script);
`worker_inputs` passes: the request, bound netlist and SRAM views the worker
hashed are the committed ones.

### What completed

The OpenROAD stages carry no wall-clock timestamps; what follows is from
their own elapsed lines and the files the two-minute snapshot preserved.

| Step | Outcome | Time |
|---|---|---|
| floorplan, place, CTS | committed (`*_floorplan/place/cts.commit.json`); utilisation 32.3 %, die 11.96 mm² (3,458 um square), 11,901 clocked registers, `timing_status: constrained` | not printed |
| global route | 2 extra iterations, 0 overflow, max layer usage 8.6 % | 4 s |
| detailed routing, 16 threads | **0 violations** after 8 iterations (24,854 → 5,814 → 4,696 → 245 → 41 → 1 → 1 → 0), `converged: true` | **19 min 03 s** elapsed, 2 h 57 min CPU |
| antenna repair + second routing pass | 54 antenna violations found, 6 nets left violating (`antenna_violation_count: 6`); 1,721 → 0 DRC | 2 min 44 s |
| route stage STA, `tt_025C_3v30` | worst setup slack **+1.49 ns**, hold +0.67 ns, Fmax 54.0 MHz, estimated 266 mW; the SRAM Liberty was loaded (route Tcl lines 3–5) | — |
| 15-corner sweep (`route_corners.tcl`) | all 15 corner runs exit 0 (`route.commit.json`, 17 engine logs) | not printed |
| routed outputs | `jpeg_codec_top.def` (98,843,877 B, ends `END DESIGN`, `route__drc_errors: 0`, 57,249 signal nets, 0 unrouted) and `jpeg_codec_top.v` (11,961,919 B, ends `endmodule`) | — |

Nominal-corner timing above uses `estimate_parasitics -global_routing`, not
SPEF, and is not evidence for item 5 (#34).

The 15-corner sweep reads each standard-cell view alone (no SRAM view at
those corners), with global-route parasitics. Setup slack in ns, negative at
six views; the two 1.62 V views are far outside the library's 20 ns clock:

| Corner | Setup slack | TNS | Hold slack | Max-transition | Max-capacitance |
|---|---|---|---|---|---|
| ff_125C_1v98 | -10.41 | -3,469 | 1.57 | 71 | 8 |
| ff_125C_3v60 | 3.92 | 0 | 0.81 | 0 | 0 |
| ff_125C_5v50 | 8.07 | 0 | 0.58 | 0 | 1 |
| ff_n40C_1v98 | -2.23 | -55 | 1.15 | 61 | 3 |
| ff_n40C_3v60 | 8.99 | 0 | 0.56 | 0 | 0 |
| ff_n40C_5v50 | 11.65 | 0 | 0.41 | 0 | 0 |
| ss_125C_1v62 | -97.92 | -334,273 | 5.88 | 1,821 | 126 |
| ss_125C_3v00 | -17.03 | -9,342 | 1.91 | 0 | 0 |
| ss_125C_4v50 | -3.73 | -230 | 1.20 | 0 | 0 |
| ss_n40C_1v62 | -89.91 | -311,538 | 5.40 | 3,167 | 222 |
| ss_n40C_3v00 | -5.45 | -824 | 1.31 | 0 | 0 |
| ss_n40C_4v50 | 3.72 | 0 | 0.83 | 0 | 0 |
| tt_025C_1v80 | -28.08 | -36,662 | 2.46 | 78 | 5 |
| tt_025C_3v30 | 1.19 | 0 | 0.97 | 0 | 0 |
| tt_025C_5v00 | 6.90 | 0 | 0.66 | 0 | 1 |

Only the five views of `spec/codec.md` §10 matter for signoff (`ss_125C_3v00`
-17.03 ns here, `ss_n40C_2v97`, `ff_n40C_3v63`, `ff_125C_3v63` and
`tt_025C_3v30`; this sweep has no 2v97 or 3v63 view). #34 measures them with
SPEF.

### What did not

- **The DEF → GDS merge did not finish.** `jpeg_codec_top.gds` in the
  collection is 101,151,748 bytes (SHA-256 `38c6d52d…`) and **truncated**: its
  last 16 bytes are `56 53 53 00 00 04 11 00 00 04 07 00 00 04 04 00`, a
  `BOUNDARY` header with nothing after it, where a complete stream ends with
  `ENDLIB` (`00 04 00 06`). The file is not kept here. The one stderr line,
  `Warning: No mapping for purpose 'BLOCKAGE' - layer is ignored (line=296506,
  cell=, file=jpeg_codec_top.def)`, is KLayout's DEF reader inside that merge.
  The same line is all the two 7,200 s batch jobs returned, so their merge
  had begun reading the DEF by then.
- **No SPEF, no SDF, no response.** No `*spef*.tcl` script was generated, so
  the `spef_sta` stage had not started; `place-and-route.json` is 0 bytes.
- **Wrong tool pin.** klt **0.10.0**, the image's; `post_route_spef` /
  `post_route_sdf` under it would not have loaded the SRAM Liberty
  (klayout-tools#9341). The pin is 0.10.13 (`flow/route-heavylong.sh`).

### Where the 28,800 s went

The job averaged **4.4 % CPU busy on 32 vCPUs** (`status.json`
`cpu_busy_fraction: 0.0440`), about 1.4 vCPUs: roughly 11 vCPU-hours in all,
of which detailed routing used 3. The OpenROAD route, the part every earlier
attempt blamed, needs about **25 minutes with 16 threads**. The remaining
seven-plus hours went to steps that run on one core: the 15-corner sweep and
the KLayout GDS merge. Their logs carry no timestamps, so the split between
the two is not known; the truncated GDS shows the merge was the step running
at the end.

**No pinned rerun was submitted after this collection.** The 0.10.13 pin is
wanted for the post-route STA and SDF; nothing on record says it makes the
sweep or the merge faster, so the same request would be expected to reach the
same cap. The route is not what needs the time. The gap is filed as
[2AMLogic/klayout-tools#11673](https://github.com/2AMLogic/klayout-tools/issues/11673):
a merge that prints no per-pass progress on 0.10.0 and did not finish in
about seven hours on one core.

### Files

- `job/` — the submission as made (unchanged; see "Setup").
- `group.json`, `s00/run.json`, `s00/status.json`, `s00/harness.log` — the
  collection's shard status: `timeout`, exit 143, wall 28,795 s, `partial: true`.
- `s00/files/build/pnr/environment.txt` — klt 0.10.0, OpenROAD
  `26Q4-1310-g98c6045c72`, Yosys 0.68+, PDK `open_pdks f6eeac7d` (the pin),
  `compatibility: match`, and the worker's SHA-256 of the request, bound
  netlist and SRAM views.
- `s00/files/build/pnr/job.log`, `place-and-route.json` (0 bytes),
  `place-and-route.stderr` — as the worker left them.
- `s00/files/build/pnr/klt/` — every stage script, metrics and commit record,
  the 19 `openroad-logs/` directories, the library-limit reports, the two
  empty route DRC reports, and the routed streams gzip'd (`gzip -9 -n`):
  - `jpeg_codec_top.def.gz` → `jpeg_codec_top.def`, 98,843,877 bytes, SHA-256
    `27f62234196e8dfce56ab37ac4ecc0c9a44f70ac7bc865c9c59df4e9c00441e2`
  - `jpeg_codec_top.v.gz` → `jpeg_codec_top.v`, 11,961,919 bytes, SHA-256
    `352bca4234e346d56abbda245ca5b2863cefb0eaee5c387997a6cc2d48a45a9a`
- Not kept: `jpeg_codec_top.gds` (truncated, above) and the intermediate
  `*.place.def` / `*.cts.def` (43 MB each).

The routed DEF is OpenROAD's `write_def` output with its own DRC clean; no
KLayout pass has checked it. It is the stream `klt place-and-route --from-def`
merges, so the merge can be re-attempted from it without routing again.

## Setup

| Input | Value |
|---|---|
| Group / job | `rs-20261227T235310Z-cf285e4` / `rs-20261227T235310Z-cf285e4-s00`, job kind `repo-script`, profile `heavylong`, one shard |
| Source | `git archive cf285e4` of `flow/place-and-route.json`, `flow/netlist-pnr/`, `flow/macros/`, `flow/route-job.sh` (2,361,272 bytes, SHA-256 `23d1e83489e6dbbb8a72523b521bf60abc25cb7e5d8fc8a76817a6a7a36e9104`, recorded as `source_sha256` in `job/job.json`) |
| Request | `flow/place-and-route.json` as committed, SHA-256 `fd969b4457d0489fadb39934e20bf0eee4dd32de82067784eb9ee57c6604a579`: `threads: 16`, `target_stage: route`, `post_route_spef`/`post_route_sdf: true`, three `sram_256x32` macros with `macros[].lib` = the measured `tt_025C_3v30` view, 30 % utilization, 20 ns clock |
| Bound netlist | `flow/netlist-pnr/jpeg_codec_top_pnr.v`, SHA-256 `57dbe8c4c8000de8a41874e22752d6e1b837eb3d3378ba32c93d887d53d78f35` (73,175 instances); `flow/bind-sram.sh --check` exit 0 at `cf285e4` |
| SRAM views | `flow/macros/gf180-sram/`, all seven at the `6727ff0` pin of `reuse.lock.json` (`sram_256x32.gds` `3c76850d…`, `.lef` `c8f7dd1a…`, `tt_025C_3v30.lib` `dc7a9849…`) |
| Instance | `i-056d021a27727578b`, `m6i.8xlarge`, 32 vCPU / 16 physical cores, Spot, `us-east-1d`; launched 23:54:28Z, executing from 23:55:03Z; klt started 23:55:55Z (`job/launch-record.json`, `job/status.submitted.json`, `s00/harness.log`) |
| Image | `ami-0acb2e711dd62cf72`, `eda-batch-runner-heavy`, PinDigest `47c3d107a417…` — the AMI the December 27 batch jobs ran on. The submitter warned that its 2am checkout expects PinDigest `fa32589ec0d4…` (`stale image`); the resolved image is the one the fleet serves, and it is the previous record's |
| Job cap | 28,800 s (`job/job.json` `timeout_seconds`); the klt batch path's `heavy` cap is 7,200 s |
| Command | `flow/route-job.sh` → `klt place-and-route flow/place-and-route.json --pdk gf180mcuD --backend local --format json`, the request's own `threads: 16` governing (the batch harness passes `--threads 16` for the same request) |
