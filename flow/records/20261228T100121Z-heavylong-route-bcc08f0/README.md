# Issue #31 — codec route on the 0.10.13 pin, `heavylong`, submitted 2026-12-28 10:02Z

Job `rs-20261228T100121Z-bcc08f0-s00` is the committed route request on
klt **0.10.13** (the pin), 16 OpenROAD threads, on the `heavylong` profile
(28,800 s ceiling). It replaces
[`rs-20261228T095443Z-2052e8f-s00`](../20261228T095443Z-heavylong-route-2052e8f/),
which the pin refused in 41 s on the request as it stood on `main`. This
record is the submission; **nothing has been collected and item 2 stays
`unmet` / `no_evidence`** until the job ends and its output is collected.
It was still `running` / `executing` at 14:12Z, 4 h 10 min in ("Still
running" below), which is as far as a 3 h builder step could watch it.

## What is different from the December 27 run

| | `cf285e4`, 2026-12-27 | `bcc08f0`, this job |
|---|---|---|
| klt | 0.10.0 (the image's) | **0.10.13** (`--pip`, checked by `route-job.sh`) |
| Macro Liberty | `tt_025C_3v30` key only; 0.10.0 loads none after route | `tt_025C_3v30` and `default`, so every swept corner and the post-route STA read the SRAM Liberty (#9341, #9346) |
| Post-route steps | no per-pass timing; SPEF script never written | the merge names each pass on stderr and in `*_post_route_progress.json` (#10927); `min_area_repair` without the per-marker layer cost (`99b576f0`) |
| Job script | copies the working directory every 120 s | the same, plus `timeline.log` (each file's first sight with its mtime) and `process.log` (the six busiest processes per copy) |
| Request SHA-256 | `fd969b44…` | `ef229ad0fe0b17cf9fe02ef2c200b93cc36375084f32c367ce02fe55c07f693b` |

Everything else is the committed input: bound netlist `57dbe8c4…`, the seven
SRAM views at the `6727ff0` pin of `reuse.lock.json`, PDK `open_pdks
f6eeac7d`, `threads: 16`, `target_stage: route`, `post_route_spef` and
`post_route_sdf: true`.

**The sweep's macro timing is nominal in every corner.** With `default` keyed
to the typical view, the 15-corner sweep reads the SRAM at `tt_025C_3v30` at
every corner, including the eight views where setup slack was negative on
December 27. That is neither the §10 pairing (2.97 V in the ss views, 3.63 V
in the ff views) nor the macro's own corner; it is the one view the P&R
request binds, per `flow/README.md` "Macro timing model", and #34 measures
the five STA views with SPEF. The sweep remains a library-limit check of the
standard cells with estimated parasitics.

## Not yet measured

Whether the run completes within 28,800 s, and how long floorplan, placement,
CTS, the 15-corner sweep, the DEF-to-GDS merge, the pin audit, parasitic
extraction and the SDF write each take. On 0.10.0 the route took about 25 min
and the rest of the 8 h is unaccounted ([December 27 record](../20261227T235310Z-heavylong-route-cf285e4/));
this job's stderr, progress record, `timeline.log` and `process.log` are what
answer it. The harness uploads outputs only when the job ends, so there is
nothing to poll.

## Still running at 14:12Z

A builder step on dispatch worker `loom-worker` (the `batch-runner-submit`
profile) polled the group seven times between 12:03Z and 14:12Z with
2am's `infra/aws/repo-script-submit.py --collect rs-20261228T100121Z-bcc08f0
--image-profile heavylong --wait <0..1560>`. Every poll returned exit 3,
`state=running` / `detail=executing`, the last at 14:12Z, 4 h 10 min after
launch. At 12:07Z and 14:12Z `aws ec2 describe-instances` read instance
`i-040c6b54f10d23e14` as `running`, so the Spot instance was not reclaimed.
Under `s3://2am-batch-jobs-221082181346/jobs/rs-20261228T100121Z-bcc08f0-s00/`
the only objects were the three `inputs/` (10:01:25Z), `job.json` (10:01:26Z)
and `status.json` (10:03:04Z, 513 bytes, `elapsed_seconds: 10`); no output
had been synced. The job still ends by 18:02Z at the latest, and the next
step is "Collect" below, unchanged. The 0.10.0 run had written its GDS within
the first 8 h and then stopped; whether the pin's merge, audit and extraction
are shorter is the open question, and nothing here answers it.

## Envelope path, rehearsed on the December 27 stream

So the collection does not have to rediscover it: the item-2 envelope was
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
citation waits for the `--check … --rerun` pass.

## Collect

```sh
flow/route-heavylong.sh --collect rs-20261228T100121Z-bcc08f0        # waits up to 9000 s
flow/check-route.sh <collection>/s00/files/build/pnr                 # exits 0 only on a complete pinned route
```

Keep the collection under this directory (`s00/`, `group.json`, the routed
streams gzip'd) and replace this section with the result. The packaged worker
records process command lines, so exclude the raw `process.log` from the
committed collection. If the job is ended
at the ceiling again, quote the last `post-route:` line of
`place-and-route.stderr`, the `current_pass` of
`jpeg_codec_top_post_route_progress.json`, and the stage times from
`timeline.log`; that is the measurement [klayout-tools#11673](https://github.com/2AMLogic/klayout-tools/issues/11673)
asks for, and a partial increment (`Part of #31`).

## Preflight

Before resubmitting, the pin's pre-stage checks were run on this request from
`loom-crew-10` against the pinned PDK. The preflight captured in
[`job/preflight.txt`](job/preflight.txt) exited 0 on this request and reproduced
the previous job's refusal on the request as it stood on `main`. Future
submissions validate an extraction of the archive before sending it.

## Files

- `job/` — the submission as made: `job.json` (`source_sha256`, cap 28,800 s,
  Spot), `spec.json` (`pip: klayout-tools==0.10.13`), the fleet's launch
  record, the status 10 s after the script started (`running` /
  `executing`), the captured submitter output, the job script as the tarball
  carried it (`2052e8f`'s) and the tarball's SHA-256.
- `job/preflight.txt` — see "Preflight".

## Setup

| Input | Value |
|---|---|
| Group / job | `rs-20261228T100121Z-bcc08f0` / `rs-20261228T100121Z-bcc08f0-s00`, job kind `repo-script`, profile `heavylong`, one shard |
| Source | `git archive bcc08f0` of `flow/place-and-route.json`, `flow/netlist-pnr/`, `flow/macros/`, `flow/pdk.env`, `flow/route-job.sh` (SHA-256 `413170a706e05c201ba681175344dda86517c1c843b9a131e8ea214fe0e17964`) |
| Request | SHA-256 `ef229ad0fe0b17cf9fe02ef2c200b93cc36375084f32c367ce02fe55c07f693b`: `threads: 16`, `target_stage: route`, `post_route_spef` / `post_route_sdf: true`, three `sram_256x32` macros whose `lib` keys `tt_025C_3v30` and `default` to the measured `tt_025C_3v30` view |
| Bound netlist | `flow/netlist-pnr/jpeg_codec_top_pnr.v`, SHA-256 `57dbe8c4c8000de8a41874e22752d6e1b837eb3d3378ba32c93d887d53d78f35` |
| Instance | `i-040c6b54f10d23e14`, `m6i.8xlarge`, Spot, `us-east-1d`; launched 10:02:12Z, executing from 10:02:52Z |
| Image | `ami-0acb2e711dd62cf72`, `eda-batch-runner-heavy`, PinDigest `47c3d107a417…` (the submitter's `stale image` warning, as on every record here) |
| Job cap | 28,800 s; the job ends by 18:02Z at the latest |
| Submitted | 10:01:21Z from `loom-crew-10` (`cloud-profile:batch-runner-submit`) with 2am `infra/aws/repo-script-submit.py` (`--no-wait --wait-for-capacity 600`), from a clean worktree at `bcc08f0` |
