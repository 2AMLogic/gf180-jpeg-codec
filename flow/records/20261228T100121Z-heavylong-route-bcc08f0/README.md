# Issue #31 — codec route on the 0.10.13 pin, `heavylong`, submitted 2026-12-28 10:02Z

Job `rs-20261228T100121Z-bcc08f0-s00` is the committed route request on
klt **0.10.13** (the pin), 16 OpenROAD threads, on the `heavylong` profile
(28,800 s ceiling). It replaces
[`rs-20261228T095443Z-2052e8f-s00`](../20261228T095443Z-heavylong-route-2052e8f/),
which the pin refused in 41 s on the request as it stood on `main`. This
record is the submission; **nothing has been collected and item 2 stays
`unmet` / `no_evidence`** until the job ends and its output is collected.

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

## Collect

```sh
flow/route-heavylong.sh --collect rs-20261228T100121Z-bcc08f0        # waits up to 9000 s
flow/check-route.sh <collection>/s00/files/build/pnr                 # exits 0 only on a complete pinned route
```

Keep the collection under this directory (`s00/`, `group.json`, the routed
streams gzip'd) and replace this section with the result. If the job is ended
at the ceiling again, quote the last `post-route:` line of
`place-and-route.stderr`, the `current_pass` of
`jpeg_codec_top_post_route_progress.json`, and the stage times from
`timeline.log`; that is the measurement [klayout-tools#11673](https://github.com/2AMLogic/klayout-tools/issues/11673)
asks for, and a partial increment (`Part of #31`).

## Preflight

Before resubmitting, the pin's pre-stage checks were run on this request from
`loom-crew-10` against the pinned PDK, in the ad-hoc form that
`flow/preflight-route.py` now commits; the same script's output on the same
request, pin and PDK revision is [`job/preflight.txt`](job/preflight.txt)
(exit 0; on the request as it stood on `main` it prints the refusal the
previous job met and exits 1). `flow/route-heavylong.sh --submit` runs it
before staging, so a request the pin refuses costs no fleet slot.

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
