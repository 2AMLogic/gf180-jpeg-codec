# Issue #31 — the pinned heavylong route refused the request in 41 s, 2026-12-28

`rs-20261228T095443Z-2052e8f-s00`, the first codec route job on the **klt
0.10.13 pin** (the December 27 job ran the image's 0.10.0), exited 1 before
any stage: klt refused `flow/place-and-route.json` at request validation.
**Item 2 stays `unmet` / `no_evidence`.** No route time was spent.

## Result: `failed`, "job command exited 1", wall 41 s

The job installed the pin (`environment.txt`: `klt: klt 0.10.13`, KLayout
0.30.14, OpenROAD `26Q4-1310-g98c6045c72`, `open_pdks pin=f6eeac7d…`,
`compatibility` not reached) and `flow/pdk.env` accepted the image's deck
(silently; `pdk.env.txt` is empty). `klt place-and-route` then ran for 5 s
and exited 1 ([`place-and-route.stderr`](s00/files/build/pnr/place-and-route.stderr)):

```
request.macros entry for macro 'sram_256x32' declares a liberty for tt_025C_3v30
but nothing for corner 'ff_125C_1v98' (and no 'default' entry) -- add that
corner's macro liberty, or key one entry 'default' to use it at every corner
```

Since #9340/#9346 klt reads each `macros[].lib` in every corner of the route
stage's library-limit sweep, and refuses at validation a `lib` map that has no
entry for a swept corner and no `default` key. The committed request named the
nominal view only; the 15-corner sweep begins at `ff_125C_1v98`. klt 0.10.0
had no such check and no macro Liberty in its sweep.

`flow/route-job.sh` then reported `final copy failed` (exit 1): klt had
created no working directory to copy. The klt exit code and this message are
both in [`job.log`](s00/files/build/pnr/job.log). The response file is empty
and is kept as `place-and-route.stdout` (an empty `.json` fails the lint).

## What changed

- `flow/place-and-route.json` (`bcc08f0`): each macro's `lib` also keys
  `default` to the nominal view `sram_256x32__tt_025C_3v30.lib`, so the
  sweep reads the SRAM at `tt_025C_3v30` in all 15 corners. The five-view
  pairing of spec §10 stays #34's (`flow/README.md`, "Macro timing model").
- `flow/preflight-route.py`: the pin's pre-stage checks, run locally through
  `uv run --with klayout-tools==<pin>`. On the request as it was on `main`
  it prints the refusal above and exits 1; on `bcc08f0` it exits 0.
  `flow/route-heavylong.sh --submit` runs it before staging anything.
- `flow/route-job.sh` (`2052e8f`, in this job): the periodic copy also
  writes `build/pnr/timeline.log` and `build/pnr/process.log`. After both
  of today's jobs (`275e6c4`) a copy with no working directory to copy is
  no longer reported as `final copy failed`, so a refused request exits
  with klt's own code.

The resubmission is
[`20261228T100121Z-heavylong-route-bcc08f0`](../20261228T100121Z-heavylong-route-bcc08f0/).

## Files

- `job/` — the submission as made: `job.json`, `spec.json`, the launch
  record, the status 9 s after the script started, the captured submitter
  output, the job script and the tarball hash.
- `group.json`, `s00/run.json`, `s00/status.json`, `s00/harness.log` — the
  collection (`flow/route-heavylong.sh --collect rs-20261228T095443Z-2052e8f`):
  `state: failed`, exit 1, wall 16 s for the script, 41 s for the job,
  `cpu_busy_fraction: 0.0140`.
- `s00/files/build/pnr/` — `environment.txt`, `job.log`,
  `place-and-route.stderr`, `pdk.env.txt` (empty), `place-and-route.stdout`
  (the worker's empty `place-and-route.json`).

## Setup

| Input | Value |
|---|---|
| Group / job | `rs-20261228T095443Z-2052e8f` / `rs-20261228T095443Z-2052e8f-s00`, `repo-script`, profile `heavylong`, one shard |
| Source | `git archive 2052e8f` of `flow/place-and-route.json`, `flow/netlist-pnr/`, `flow/macros/`, `flow/pdk.env`, `flow/route-job.sh` (SHA-256 `cb12be13…`, `source_sha256` in `job/job.json`) |
| Request | as committed on `main` at `af05348`, SHA-256 `fd969b4457d0489fadb39934e20bf0eee4dd32de82067784eb9ee57c6604a579` |
| Bound netlist | SHA-256 `57dbe8c4c8000de8a41874e22752d6e1b837eb3d3378ba32c93d887d53d78f35` |
| Instance | `i-0fa5c32d0a7cf4876`, `m6i.8xlarge`, Spot, `us-east-1f`; launched 09:55:31Z, executing 09:56:07Z, klt started 09:56:42Z, done 09:56:47Z |
| Image | `ami-0acb2e711dd62cf72`, `eda-batch-runner-heavy`, PinDigest `47c3d107a417…` (the submitter's `stale image` warning names the 2am checkout's expected `a73cbede0577…`) |
| Submitted | 09:54:43Z from `loom-crew-10` with 2am `infra/aws/repo-script-submit.py` through `flow/route-heavylong.sh --submit` |
