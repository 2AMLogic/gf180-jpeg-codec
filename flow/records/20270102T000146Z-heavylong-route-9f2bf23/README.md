# Issue #31 — codec route on the 0.10.18 pin, `heavylong`, 2027-01-02

Job `rs-20270102T000146Z-9f2bf23-0a96c535bb1ba7b3719acb7658f1e2e9-s00` is the
committed route request on klt **0.10.18**, 16 OpenROAD threads, on the
`heavylong` profile (28,800 s ceiling). It is the first codec route on a
release that names the steps after the DEF→GDS merge and limits the
pin-connectivity audit
([klayout-tools#11787](https://github.com/2AMLogic/klayout-tools/pull/11787)).
The [December 28 job](../20261228T100121Z-heavylong-route-bcc08f0/) on
0.10.13 wrote its GDS 42 min 25 s in and was ended at the cap 7 h 17 min
later, in a step the tool did not name.

## Result: submitted and running; nothing collected yet

**This record holds the submission only.** The job was `running` /
`executing` at every read from 00:09:45Z to 01:59:58Z, 1 h 50 min after it
started. Its status object was byte-identical to
[`job/status.submitted.json`](job/status.submitted.json) at the last read,
and its prefix in the bucket held only the inputs, `job.json` and that
status: the harness uploads outputs when the job ends. So which step the job
was in at 01:59:58Z is not known from here. It had not been refused or
failed by then; the December 28 refusal came 41 s in. No output, wall time
or response exists in this directory, and none of it is evidence for
item 2, which stays `unmet` / `no_evidence`.

**Collect, do not resubmit.** The job ends by 2027-01-02T08:09:36Z at the
latest (28,800 s after `started_at`). From a host with the
`batch-runner-submit` profile, at the submitting commit or a descendant that
leaves `flow/place-and-route.json`, `flow/route-klt.version`, the synthesized
netlist and the SRAM views unchanged:

```sh
BATCH_SUBMIT_PROFILE=batch-runner-submit flow/route-heavylong.sh --collect \
  rs-20270102T000146Z-9f2bf23-0a96c535bb1ba7b3719acb7658f1e2e9
flow/check-route.sh <collection>/s00/files/build/pnr
```

## What this job can and cannot show

- **Which step holds the time after the merge.** `place-and-route.stderr`
  and `jpeg_codec_top_post_route_progress.json` now carry a `started` line
  and elapsed seconds for `pin_connectivity_audit`, `well_overlap_check`,
  `spef_extraction`, `spef_sta` and `sdf_write`, and the extraction prints
  its own stages. Read the last `started` line and the extraction heartbeat
  (`parasitics_compute` phase, completed of total) before anything else.
- **Whether the audit fits its limit.** The request leaves
  `pin_audit_timeout_s` at the default 3600 s. Past it the audit reads
  `unchecked` with `time_limit_exceeded: true`; quote that with the result
  if it happens. The upstream pull request measured this audit on the
  December 28 stream at about 170 s, and once at 578 s on a contended host,
  each time `checked` with 0 open.
- **Not known in advance: whether SPEF extraction finishes under the cap.**
  The upstream change makes that step visible; it does not bound it or make
  it faster. On the December 28 stream the upstream author's direct
  extraction reached `parasitics_compute` at 1,220 s and was still in it
  1,071 s later when stopped. 0.10.18 also searches coupling candidates
  through a box index (klayout-tools#12187), unmeasured on this design.
- **Not a reproducibility result against either earlier stream.** The bound
  netlist, the klt release and the image all differ from December 28 (next
  section).

## What is different from the December 28 run

| | `bcc08f0`, 2026-12-28 | `9f2bf23`, this job |
|---|---|---|
| klt | 0.10.13 | **0.10.18** (`--pip`, checked by `route-job.sh`) |
| Steps after the merge | unnamed, audit unbounded | named before they start; audit limited to 3600 s |
| Bound netlist SHA-256 | `57dbe8c4…` | `017744012a147729cd38b94facf1f123b7be2446a19cbc9c250bfc82cdbfe4b8` |
| Synthesized netlist | `cb65e6fc…`, 73,175 instances | `29a69192…`, 73,183 instances, after the RTL fixes `7cffcd0` and `c215116` (2026-12-29) |
| Request SHA-256 | `ef229ad0…` | the same, `ef229ad0fe0b17cf9fe02ef2c200b93cc36375084f32c367ce02fe55c07f693b` |
| Image | `ami-0acb2e711dd62cf72`, template `eda-batch-runner@v19` | `ami-0b9d55da80622d603` (created 2026-12-29), template `eda-batch-runner@v22` |
| Source tarball | request, netlist, SRAM views, `pdk.env`, job script | the same plus `flow/route-klt.version` and `flow/read-route-klt.sh` (the worker reads the pin from the tarball) |

Unchanged: the seven SRAM views at the `6727ff0` pin of `reuse.lock.json`
(hashes in [`job/preflight.txt`](job/preflight.txt)), PDK `open_pdks
f6eeac7d`, `threads: 16`, `target_stage: route`, `post_route_spef` and
`post_route_sdf: true`.

Two changes in 0.10.18 move bytes even for an unchanged design: unrouted
single-pin net markers are drawn on the manufacturing grid
(klayout-tools#12379), and the floorplan script's `define_pdn_grid
-instances` selectors are anchored (klayout-tools#12384). Decision
[0015](../../../spec/decision-records/0015-route-tool-pin.md) carries the pin
move.

## Setup

| Input | Value |
|---|---|
| Group / job | `rs-20270102T000146Z-9f2bf23-0a96c535bb1ba7b3719acb7658f1e2e9` / `…-s00`, job kind `repo-script`, profile `heavylong`, one shard |
| Source | `git archive 9f2bf23` of `flow/place-and-route.json`, `flow/macros/`, `flow/pdk.env`, `flow/route-job.sh`, `flow/route-klt.version`, `flow/read-route-klt.sh`, plus that commit's bound netlist at `flow/netlist-pnr/jpeg_codec_top_pnr.v` (SHA-256 `d38fba5411fa408c4a4211e508358971f901b40a8e0642cc0d90158cd18311a8`) |
| Request | SHA-256 `ef229ad0…`: `threads: 16`, `target_stage: route`, `post_route_spef` / `post_route_sdf: true`, three `sram_256x32` macros whose `lib` keys `tt_025C_3v30` and `default` to the measured `tt_025C_3v30` view, 30 % utilisation, 20 ns clock |
| Instance | `i-0d8ef995e89878698`, `m6i.8xlarge`, 32 vCPU / 16 physical cores, Spot, `us-east-1d`; launched 00:09:00Z, executing from 00:09:36Z (`job/start-2027-01-02T00:09:00Z.json`, `job/status.submitted.json`) |
| Job cap | 28,800 s (`job/job.json` `timeout_seconds`) |
| Command | `flow/route-job.sh` → `klt place-and-route flow/place-and-route.json --pdk gf180mcuD --backend local --format json` |
| Submitted | 00:01:33Z from `loom-crew-10` (`cloud-profile:batch-runner-submit`) with `BATCH_SUBMIT_PROFILE=batch-runner-submit flow/route-heavylong.sh --submit` (2am `infra/aws/repo-script-submit.py`, `--no-wait --wait-for-capacity 600`), from a clean worktree at `9f2bf23`; the launch waited about seven minutes for the shared vCPU budget (`job/submit.log`) |

The pin's pre-stage checks passed on the packaged request before upload:
`preflight ok: flow/place-and-route.json on klt 0.10.18`, in both the dry run
([`job/preflight.txt`](job/preflight.txt)) and the submission
(`job/submit.log`). The submitter's `stale image` warning is in the log, as
on every record here.

## Files

- `job/job.json`, `job/spec.json` — the submission as the fleet holds it
  (`source_sha256`, cap 28,800 s, Spot, `pip: klayout-tools==0.10.18`).
- `job/start-2027-01-02T00:09:00Z.json` — the fleet's launch record.
- `job/status.submitted.json` — the job's status 7 s after the script started.
- `job/submit.log` — the submitter's output, stderr then stdout.
- `job/preflight.txt` — the dry run that preceded the submission, and the
  SHA-256 of every file in the tarball.
- `job/route-job.sh`, `job/source.tar.gz.sha256` — the job script as the
  tarball carried it, and the tarball's digest.

## Later polls, 2027-01-02 02:30Z – 04:26Z: still running

Added by the next builder step; everything above is as it was written at
02:00Z.

From dispatch worker `loom-crew-8`
(`LOOM_WORKER_CAPABILITIES=cloud-profile:batch-runner-submit`), with
`BATCH_SUBMIT_PROFILE=batch-runner-submit flow/route-heavylong.sh --collect
rs-20270102T000146Z-9f2bf23-0a96c535bb1ba7b3719acb7658f1e2e9 <secs>`:

| Read | Collector | Since `started_at` |
|---|---|---|
| 02:30:17Z (`0`) | exit 3, `still running after 0s` | 2 h 20 min 41 s |
| 04:26:00Z (`6900`, started 02:30Z) | exit 3, `still running after 6900s` | 4 h 16 min 24 s |

Neither read downloaded a file, so this record still holds no output, wall
time or response, and the step the job is in is still not known. Item 2
stays `unmet` / `no_evidence`. The job ends by 08:09:36Z. The collection
command above stands.

### The job's own script will fail a route that finishes

`job/route-job.sh` ends with a gate that requires `.status == "ok"`. On klt
0.10.18 a finished gf180mcu route reads `status: ok_partial`, exit 0: OpenROAD
discloses that it skips `LEF58_EOLENCLOSURE` on `Via1`–`Via4`
(klayout-tools#10982). That script, byte for byte, was run with the pinned
klt on a stand-in design and exited 1 after `klt exit 0`, logging `missing
successful route response with power.pdn true`.
[Stand-in record](../20270102T025606Z-route-job-standin-a0849b4/)

What the codec response will name is not known: the fleet image's OpenROAD
is another build than the stand-in's. If it is `ok_partial`, then on
collection:

- the shard reads `failed`, exit 1, and `check-route.sh` at `9f2bf23` fails
  `response`. Neither says the route failed. Read the `klt exit` line of
  `job.log`: the gate runs after klt's exit 0, the final copy and
  `klt-files.txt`, so the files are all collected.
- grade the collection with `flow/check-route.sh` from a revision that has
  `flow/route-lef-rule-skips.json` (`a0849b4` or later, which leave the
  request, the klt pin, the synthesized netlist and the SRAM views
  unchanged). It passes `ok_partial` only for the four rules above and lists
  them in `facts.skipped_lef_rules`. `worker_digests` will read `skip`: this
  job wrote no `artifacts.sha256`.

### The image has moved under the reproduction pass

A `flow/route-heavylong.sh --submit --dry-run` at 03:01Z resolved
`ami-015cfcfe55ee56ef9` for `heavylong`; this job runs on
`ami-0b9d55da80622d603`. A reproduction pass
(`--submit --check <this record>/s00/files/build/pnr/place-and-route.json`,
new at `a0849b4`) submitted now would route on the newer image. Compare the
`openroad:` and `/etc/eda-batch-image.json` lines of the two
`environment.txt` files before reading a drift as the design's.

## Collected 2027-01-02 08:10Z: ended at the cap, in klt's SPEF extraction

Added by the builder step that collected the job; everything above is as
earlier steps wrote it.

**The job timed out (`state: timeout`, "job exceeded 28800s", exit 143, wall
28,785 s).** The route and the GDS were finished 40 min after klt started. klt
then spent the remaining 7 h 17 min in `spef_extraction` and never returned, so
there is no SPEF, SDF or response. **Item 2 stays `unmet` / `no_evidence`.**

| Step | Start → end (UTC) | Wall |
|---|---|---|
| klt start | 00:10:15 | |
| floorplan, placement, CTS | → 00:13:25 | 3 min 10 s |
| route (16 threads) | → 00:46:41 | 33 min 16 s |
| 15-corner sweep | → 00:49:49 | 3 min 8 s |
| DEF→GDS merge | 00:49:50 → 00:50:34 | 44 s |
| pin-connectivity audit | | 109.8 s |
| well-overlap check | | 2.2 s |
| **SPEF extraction** | **00:52:26 → 08:09:44, ended by the cap** | **7 h 17 min** |

Boundaries are file times in `timeline.log` and the `post-route:` lines of
`place-and-route.stderr`.

### Where the extraction stopped

`klt extract` reached `parasitics_compute` 704 s in. Its `ground_rc` phase
covered 73,061 nets in about 20 min. Then `vertical_coupling` read **6 of
177,791 net-levels** at its first heartbeat and the same at its last, 24,254 s
later. One `klt` thread was busy throughout. A resubmission on this pin would not
help: one item took at least 6.7 h and 177,785 remained.

This answers the open question of the December 28 run for this pin: the audit
is not what held it. The cost of the phase is filed as
[klayout-tools#12653](https://github.com/2AMLogic/klayout-tools/issues/12653),
with [timings of the calls involved](../20270102T081621Z-openrcx-sdf-11477db/).

### What the route itself shows

- Detailed routing: 0 DRC violations after seven repair iterations, and 0 after
  antenna repair. Repair inserted 108 diodes. **12 nets (14 pins) still violate
  the antenna rule** (`klt/jpeg_codec_top_route_antenna.rpt`).
- The pin-connectivity audit ran over 58,251 routed nets and finished inside its
  limit. Its verdict would be in the response, which does not exist.
- Setup slack at `tt_025C_3v30` was +0.97 ns in the route stage and +0.77 ns in
  the corner sweep. Both use estimated wires. With
  [OpenRCX parasitics](../20270102T081621Z-openrcx-sdf-11477db/) the same DEF
  reads -9.41 ns.

| Routed file | Bytes | SHA-256 |
|---|---:|---|
| `jpeg_codec_top.gds` | 99,992,842 | `ffdb41083dc0ddbb8c65bc4f1c65a3085b1c613077ef0e85ce398c812cc53751` |
| `jpeg_codec_top.def` | 99,591,366 | `8b7f89dcab26e096a54d4bd022b2357b20161d18576e4ac330e4058aa1ea14f3` |
| `jpeg_codec_top.v` | 11,965,257 | `1f3e4bb1f1a7f8baa3b98b1b2f9a39c309c436611501c3e094a787ca7dc19097` |

No DRC deck or LVS has been run on this GDS.

`flow/check-route.sh` exits 1 on the collection
([`check-route.json`](check-route.json)): the response is empty, so the checks
that read it fail. `worker_inputs` passes: the worker hashed the committed
request, netlist and SRAM views.

### Files added

- `group.json`, `s00/`: the collection. The three routed files are gzip'd
  (`gzip -9 -n`). `place-and-route.stdout` is the worker's empty
  `place-and-route.json`, renamed because an empty file is not valid JSON.
- Not kept: the placement and CTS DEFs and the route guide.
