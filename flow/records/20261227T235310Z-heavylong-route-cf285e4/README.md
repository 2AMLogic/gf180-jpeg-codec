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

## Result: still running when this record was committed

At 02:10Z on 2026-12-28, 2 h 15 min after the job began executing, its
`status.json` still read `running` / `executing` and no `outputs/` object
existed under the job prefix. The runner copies the declared output to its
local output directory every 60 s, but the harness uploads `outputs/` only
when the job ends (or on a Spot interruption), so nothing can be said yet
about which stage the run is in. This is the first codec route attempt with
a ceiling above 7,200 s. Six earlier jobs crashed in placement and two
timed out in routing. **The full route's wall time and artifacts are pending.
Item 2 stays `unmet` / `no_evidence`.**

Collect the original group:

```sh
flow/route-heavylong.sh --collect rs-20261227T235310Z-cf285e4   # waits up to 9000 s
```

Use the fresh directory printed by the wrapper for this collection attempt.
If the shard was reclaimed (`state: interrupted`) the launcher relaunches it
under the same group; `--collect` reports each shard's `status.json`. If
the shard ended at the 28,800 s cap, `--collect` still returns whatever the
runner's last partial sync holds: `environment.txt`, `job.log` and the
stage scripts and OpenROAD logs under `klt/`, which is the per-stage timing
the 7,200 s batch jobs could not return. Copy the collected
`s00/{files/build/pnr/,run.json,status.json,harness.log}` and `group.json`
into this directory and record the measured result.

### Evidence checks for this submission

The archived script used the image's `klt` on PATH. The fleet
[measured klt 0.10.0 on this AMI](https://github.com/2AMLogic/2am/blob/352743387366b16f0fbda1ea32a3e812b2583aae/infra/aws/repo-script-batch.md#L696-L713).
That build's [post-route timing session](https://github.com/2AMLogic/klayout-tools/blob/9152898a2cde84ba0ec2d95b1053ba3274053108/src/klayout_tools/place_and_route_sta.py#L300-L306)
reads only the standard-cell Liberty. Check the actual klt version and
deck revision in `environment.txt` against the [PDK pin](../../pdk.env).
Inspect the post-route Tcl for a `read_liberty` of
`sram_256x32__tt_025C_3v30.lib` and the SDF for `IOPATH` arcs from `CLK`
to `Q` on each of `u_m0/u_macro`, `u_m1/u_macro` and `u_m2/u_macro`.
If the runner omitted the SRAM Liberty or any instance lacks those arcs,
retain the run and any verified layout outputs as partial evidence.
The SRAM timing requirement of #31 still needs a run with the
[macro Liberty fix](https://github.com/2AMLogic/klayout-tools/pull/9341).

The archived script returned klt's exit code even if the final copy failed.
Check the response for `status: ok`, `stage_reached: route` and
`power.pdn: true`, and verify the five nonempty files under
`s00/files/build/pnr/klt/` against the response. A successful receipt
alone establishes only that the harness found the declared directory.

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
archived (`route-job.sh` at `cf285e4`). The worker's PDK and klt checks
and the final publication checks came later.
