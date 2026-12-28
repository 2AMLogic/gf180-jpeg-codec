# Issue #31 — codec route on the fleet's `heavylong` profile, 2026-12-27/28

One `repo-script` job ran the committed route request on the heavy image
under the `heavylong` profile (28,800 s ceiling), because the codec route
outlives the `heavy` profile's 7,200 s
([December 27 batch record](../20261227T194625Z-batch-route-a86ad08/)).
Submitted 2026-12-27 23:53:10Z from dispatch worker `loom-crew-10`
(`LOOM_WORKER_CAPABILITIES=cloud-profile:batch-runner-submit`) with 2am
`352743387`'s `infra/aws/repo-script-submit.py` (`--no-wait
--wait-for-capacity 600`), from a clean worktree at `cf285e4` (branch
`feature/issue-31`).

## Result: still running when this record was committed

At 02:10Z on 2026-12-28, 2 h 15 min after the job began executing, its
`status.json` still read `running` / `executing` and no `outputs/` object
existed under the job prefix. The runner copies the declared output to its
local output directory every 60 s, but the harness uploads `outputs/` only
when the job ends (or on a Spot interruption), so nothing can be said yet
about which stage the run is in. This is the first codec route attempt with
a ceiling above 7,200 s: every earlier job was ended by that ceiling, so
the route's true wall time has never been measured. **No routed artifact
and no wall time are recorded here; item 2 stays `unmet` / `no_evidence`.**

The job keeps running after this commit. Collect it, do not resubmit:

```sh
flow/route-heavylong.sh --collect rs-20261227T235310Z-cf285e4   # waits up to 9000 s
```

If the shard was reclaimed (`state: interrupted`) the launcher relaunches it
under the same group; `--collect` reports each shard's `status.json`. If
the shard ended at the 28,800 s cap, `--collect` still returns whatever the
runner's last partial sync holds: `environment.txt`, `job.log` and the
stage scripts and OpenROAD logs under `klt/`, which is the per-stage timing
the 7,200 s batch jobs could not return. Copy the collected
`s00/{files/build/pnr/,run.json,status.json,harness.log}` and `group.json`
into this directory and replace this section with the measured result.

## Setup

| Input | Value |
|---|---|
| Group / job | `rs-20261227T235310Z-cf285e4` / `rs-20261227T235310Z-cf285e4-s00`, job kind `repo-script`, profile `heavylong`, one shard |
| Source | `git archive cf285e4` of `flow/place-and-route.json`, `flow/netlist-pnr/`, `flow/macros/`, `flow/route-job.sh` (2,361,272 bytes, SHA-256 `23d1e83489e6dbbb8a72523b521bf60abc25cb7e5d8fc8a76817a6a7a36e9104`, recorded as `source_sha256` in `job/job.json`) |
| Request | `flow/place-and-route.json` as committed, SHA-256 `fd969b4457d0489fadb39934e20bf0eee4dd32de82067784eb9ee57c6604a579`: `threads: 16`, `target_stage: route`, `post_route_spef`/`post_route_sdf: true`, three `sram_256x32` macros with `macros[].lib` = the measured `tt_025C_3v30` view, 30 % utilization, 20 ns clock |
| Bound netlist | `flow/netlist-pnr/jpeg_codec_top_pnr.v`, SHA-256 `57dbe8c4c8000de8a41874e22752d6e1b837eb3d3378ba32c93d887d53d78f35` (73,175 instances); `flow/bind-sram.sh --check` exit 0 at `cf285e4` |
| SRAM views | `flow/macros/gf180-sram/`, all seven at the `6727ff0` pin of `reuse.lock.json` (`sram_256x32.gds` `3c76850d…`, `.lef` `c8f7dd1a…`, `tt_025C_3v30.lib` `dc7a9849…`) |
| Instance | `i-056d021a27727578b`, `m6i.8xlarge`, 32 vCPU / 16 physical cores, Spot, `us-east-1d`; launched 23:54:28Z, executing from 23:55:03Z (`job/launch-record.json`, `job/status.submitted.json`) |
| Image | `ami-0acb2e711dd62cf72`, `eda-batch-runner-heavy`, PinDigest `47c3d107a417…` — the AMI the December 27 batch jobs ran on. The submitter warned that its 2am checkout expects PinDigest `fa32589ec0d4…` (`stale image`); the resolved image is the one the fleet serves, and it is the previous record's |
| Job cap | 28,800 s (`job/job.json` `timeout_seconds`); the klt batch path's `heavy` cap is 7,200 s |
| Command | `flow/route-job.sh` → `klt place-and-route flow/place-and-route.json --pdk gf180mcuD --backend local --format json`, the request's own `threads: 16` governing (the batch harness passes `--threads 16` for the same request) |

`job/` keeps the submission as it was made: `job.json`, `spec.json`, the
launcher's start record, the first `status.json`, the submitter's output
(`submit.log`), the source tarball's SHA-256 and the job script exactly as
archived (`route-job.sh` at `cf285e4`; the committed script later gained the
`flow/pdk.env` pre-check, which this job did not run — the deck revision it
used is read from `environment.txt` below instead).
