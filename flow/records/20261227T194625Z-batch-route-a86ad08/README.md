# Issue #31 — codec route on the batch fleet: the SRAM Liberty ends `place` in SIGSEGV (klayout-tools#10204); without it the 16-thread route outlives the 7,200 s cap

Run 2026-12-27 19:46–22:11Z from dispatch worker `loom-crew-3`
(`LOOM_WORKER_CAPABILITIES=cloud-profile:batch-runner-submit`, the profile the
[December 27 attempt](../20261227T181940Z-batch-submit-ed59aaf/) lacked), in a
clean worktree at `a86ad08d` (= `origin/main`, branch `feature/issue-31`).
Every command ran with `TMPDIR=/tmp` through `flow/route-batch.sh` (klt
**0.10.13** via `uvx`, `--backend batch --pdk gf180mcuD`,
`--wait-for-capacity 600 --submit-only`), then `--job-status` and `--attach`.

## Setup

| Input | Value |
|---|---|
| Request tree | `git archive HEAD:flow place-and-route.json netlist-pnr macros pdk.env` into a scratch directory: 17 MB, where the checkout's `flow/` is 1.1 GB (klt uploads the request's directory, limit 256 MiB). `flow/.klt/` and `flow/records/` are not uploaded. |
| Bound netlist | `netlist-pnr/jpeg_codec_top_pnr.v`, SHA-256 `29816b8200a4361eac9e0cd65cf607bbf6a473e0d8b76366e63a744a1c89e64d`; `flow/bind-sram.sh --check` exit 0 before export. |
| SRAM views | all seven files under `flow/macros/gf180-sram/` re-hashed equal to `reuse.lock.json` (`gds 6f676f00…`, `lef 795ec4d4…`, `tt_025C_3v30.lib 383050a2…`). |
| Client | klayout-tools 0.10.13 (PyPI), KLayout 0.30.14 — submission, status and collection. |
| Runner | fleet `heavy` image: klt 0.10.9, OpenROAD `26Q4-1310-g98c6045c72` (`2AMLogic/2am infra/aws/batch-image-pins-heavy.env`), `m6i.4xlarge` spot, 16 vCPU, `us-east-1`. |
| Job ceiling | `BATCH_HEAVY_MAX_JOB_SECONDS="7200"`; klt refuses every profile but `heavy` (`batch_image_profile_invalid`). |

## The eight jobs

`request_sha256` is klt's digest of the flow-defining request (thread count,
capacity wait and timeouts excluded). `t` is the request's `threads`.

| # | Request | t | Target | Fleet job | Launched | Ran | Exit | Outcome |
|---|---|---|---|---|---|---|---|---|
| 1 | with `macros[].lib` (`95774021…`) | 2 | route | `klt-par-0c305f7577f2` | 19:47:25Z | 199 s | 1 | `place`: OpenROAD `-11` |
| 2 | with `macros[].lib` | 2 | route | `klt-par-51fbb30b16db` | 19:49:48Z | 199 s | 1 | `place`: OpenROAD `-11` |
| 3 | with `macros[].lib` | 4 | route | `klt-par-15551a13ffbe` | 19:55:16Z | 194 s | 1 | `place`: OpenROAD `-11` |
| 4 | with `macros[].lib` | 16 | route | `klt-par-1f423c1bbbea` | 19:57:45Z | 203 s | 1 | `place`: OpenROAD `-11` |
| 5 | with `macros[].lib` | 1 | place | `klt-par-82bac5d35bf8` | 20:01:34Z | 228 s | 1 | `place`: OpenROAD `-11` |
| 6 | with `macros[].lib` | 1 | route | `klt-par-98151e4fc7f7` | 20:04:10Z | 219 s | 1 | `place`: OpenROAD `-11` |
| 7 | no `macros[].lib` (`4a8ec978…`) | 16 | route | `klt-par-8f6d1e51125e` | 20:08:49Z | 7,208 s | 124 | `timeout`: exceeded 7,200 s |
| 8 | no `macros[].lib` | 16 | route | `klt-par-66c7173be8fe` | 20:10:34Z | 7,211 s | 124 | `timeout`: exceeded 7,200 s |

Jobs 1 and 2 were the reference and the independent rerun PR #353's request
needed; 3–6 were launched while the cause was still being isolated. Every
payload is in `submissions/`: the `--submit-only` reply (`*.submit.json`),
the manifest `--attach` consumed (`par-submit-*.json`), the terminal
`--job-status` read (`status-*.json`) and the `--attach` error envelope
(`attach-*.error.json`). The requests are `request-*.json`.

## Diagnosis: the Liberty, not the thread count

Jobs 1–6 are one failure. Each error envelope reads

```
openroad 'place' stage exited with code -11: 20# 0x000000000002A1CA in
/lib/x86_64-linux-gnu/libc.so.6 21# __libc_start_main in
/lib/x86_64-linux-gnu/libc.so.6 22# 0x0000000001FE9A3A in openroad
```

for `pnr_jpeg_codec_top_place.tcl`, and nothing else: the runner keeps no
stage stdout or stderr for a crashed stage (`stdout_path`/`stderr_path` are
`null`), so the frames above `__libc_start_main` — the ones that name the
function — are not in the envelope. Because the first two runs differed from
the 2026-12-10 local run (which passed `place`) in thread count, 3–6 varied
it; 1 and 16 threads crash identically, so threads are not the variable.

The variable is `macros[].lib`, which PR #353 added on 2026-12-11 and which
no run had reached `place` with. The vendored
`sram_256x32__tt_025C_3v30.lib` has one output arc, `bus (Q)`, with
`cell_rise`/`cell_fall` and no `rise_transition`/`fall_transition` — its own
header says the Q transition times "were not measured". That is the trigger
in [2AMLogic/klayout-tools#10204](https://github.com/2AMLogic/klayout-tools/issues/10204)
(2026-12-21, OpenROAD `26Q3-1510`, klt 0.10.9): the resizer under
timing-driven global placement (`global_placement -timing_driven`, fixed by
klt, issue #745) asks that arc for a drive resistance and
`sta::GateTableModel::driveResistance` dereferences a null slew table. The
fix that closed #10204 (PR #10250) is a pre-flight that names the file,
cell, pin and missing table before OpenROAD starts; it does not make the arc
usable. The heavy image pins runner klt 0.10.9 and client 0.10.13 predates
the PR, so neither side refused the request and six fleet jobs were spent
finding this.

No local A/B was run: the host's OpenROAD wrapper pins `26Q3-1510` in a
docker image the worker does not have, so it would not be the runner's build.
The evidence is the six crashes above and the two runs below, which differ
from job 1 only in `macros[].lib`.

## Jobs 7 and 8: the request without `macros[].lib`

`flow/place-and-route.json` on this branch is job 7's request byte for byte
(SHA-256 `d84e4c304ca3e682b7ee0c0ceb3bd218cb68078486adf051b451202853289c26`):
`macros[].lib` removed from the three instances, `threads: 16`, everything
else as PR #353 left it. klt documents `lib` as optional ("omitted leaves
every stage script and the sweep script byte-identical to before this field
existed; the instance is still placed and merged into the GDS exactly as it
was"), so the macros are placed and merged from their LEF/GDS as before and
the standard cells keep their clock-constrained, timing-driven flow. Job 8
is the same request, submitted separately, for the independent rerun.

RESULT: neither finished. Both ran to the profile's ceiling and were ended
by the fleet: job 7 `timeout`, exit 124, 7,208 s (20:09:10–22:09:18Z);
job 8 the same at 7,211 s. `--attach` reports `batch_job_timeout` with
"collected report.json is not valid JSON ... stderr.log holds no klt error
envelope", and installs no stage record, so the per-stage wall times are
not known. The one line it does carry is the last of the runner's stderr:

```
Warning: No mapping for purpose 'BLOCKAGE' - layer is ignored
(line=297513, cell=, file=jpeg_codec_top.def)
```

— an OpenROAD `read_def` of a ~300k-line DEF, i.e. a stage *after* detailed
routing had started reading the routed DEF when the job was ended. That is
a reading of one warning line, not a stage record: it does not say which
stage, how long the route took, or whether the SPEF pass had begun.

So the 16-thread route of this request needs more than 7,200 s on the
heavy image, and no klt 0.10.13 profile may run it longer. No routed GDS,
DEF, Verilog, SPEF or SDF exists from this run, `manifests/` is unchanged,
and item 2 stays `unmet` / `no_evidence`. This is the partial increment
#31 asks for when the route outlives the cap; it does not close the issue.

## Tool gaps

- **A crashed batch stage leaves no log.** The `--attach` envelope carries
  three stack frames and no `stdout_path`/`stderr_path`; the runner's stage
  logs are not collected when the job fails. Six jobs were needed to find
  what one retained `place` log would have shown. Filed as
  [2AMLogic/klayout-tools#11572](https://github.com/2AMLogic/klayout-tools/issues/11572)
  together with the ceiling case below.
- **The 0.10.13 client has no #10204 pre-flight.** It uploads a request the
  heavy image's 0.10.9 runner will crash on.
- **No per-stage thread control** (2AMLogic/klayout-tools#6898 is closed for
  the route stage only): `threads` is one global `openroad -threads N`.
- **A job ended at the profile ceiling installs nothing.** `--attach` on a
  `timeout` job recovers a `report.json` that is not JSON and no stage
  record, so "how far did it get" is answered by one warning line.
- **7,200 s is the ceiling for every profile klt accepts**, and the codec's
  route at 16 threads needs longer. A longer route needs a fleet-side
  change (an accepted long profile) or a faster route, not a larger
  `job_timeout_s`.
