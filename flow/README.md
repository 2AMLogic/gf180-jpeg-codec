# Codec flow

The codec's own place-and-route request, `place-and-route.json`, consuming the
derived netlist `netlist-pnr/jpeg_codec_top_pnr.v` (top `jpeg_codec_top`),
which `bind-sram.sh` derives from the synthesized netlist
`netlist/jpeg_codec_top_synth.v` (see "Name binding" below).
Library `gf180mcu_fd_sc_mcu9t5v0`, corner `tt_025C_3v30` (spec §10), 20 ns clock,
PDN as in `smoke/place-and-route.json`, and the three `gf180-sram` macros of
spec §13 declared in `macros[]` against the views vendored under
`flow/macros/gf180-sram/`. The `smoke/` flow is separate and is not
evidence about the codec. Item 2 is not met; "Status" below says why.

## Watchdog (issue #156)

Every `klt` invocation in the flow scripts runs under a watchdog
(`flow/klt-watchdog.sh`, sourced by each wrapper): `synthesize.sh` (both the
main run and `--check`, which no longer `exec`s for exactly that reason),
`sta-preroute.sh`'s per-module `klt sta`, and all six `smoke/run.sh` stages
via its `stage()` helper.

The bound is `KLT_TIMEOUT` seconds, default **900** — generous against the
measured 27 s full synthesis and 12 s single-module STA, so a healthy run
never reaches it and its output is byte-identical to an unbounded one.
Override the variable for slow hosts.

On expiry the watchdog: writes per-process diagnostics — pid, cmdline,
`wchan` and fd listing for every process still in the run's process group —
to `<...>.watchdog.diag.txt`, then SIGTERMs and SIGKILLs that group (the one
it created with `setsid`, never the wrapper's own), then exits **124**
(`timeout(1)`'s convention) having named the diagnostic file on stderr. 124
distinguishes a timed-out run from an engine failure that also exits
non-zero: `sta-preroute.sh`'s negative control treats a timed-out run as a
failure, never as the expected ORD-2013 non-linkage, and `smoke/run.sh`
records a timed-out stage with rc=124 and carries on with the remaining
stages. Diagnostics from ad-hoc runs land in `flow/klt-watchdog-*.diag.txt`
(gitignored); runs that write into a record directory keep the diag beside
that run's other artifacts.

## klt version guard (issue #405)

`synthesize.sh` runs whatever `klt` is on `PATH` (`KLT` names another
executable), and the host tool moves. On 2026-12-27 a dispatch worker's klt
`0.10.14.dev890` regenerated `netlist/` from unchanged RTL with 13,998 fewer
tie cells (59,129 instances instead of 73,127) than the committed baseline
produced by klt **0.9.2**, the tool of record
([decision record 0009](../spec/decision-records/0009-klt-pin-and-attest-binding.md)).
Only the mapping script differs. The cheap `--check` passes under both builds
because it only re-hashes inputs, so it cannot warn of this; the wrapper
compares versions itself:

- The pin is `provenance.klt_version` in `netlist/report.json`: the baseline
  pins whatever produced it, and nothing is hardcoded in the script. It is
  read from the working tree or, when an earlier run timed out after
  `rm -rf netlist`, from `HEAD`.
- Before touching `netlist/`, the regeneration asks `$KLT --version` (through
  the watchdog, like every other `klt` call). Any other version, or a `$KLT`
  that does not answer, exits **2** with both versions named, before
  `rm -rf netlist`: `flow/netlist/` stays exactly as committed.
- `--check` still runs under any klt and still propagates klt's own exit
  status; a mismatch is a warning on stderr and nothing more.
- `KLT_ALLOW_VERSION_MISMATCH=1` lifts the refusal for a deliberate re-pin and
  says so on stderr. The regenerated report then records the new version,
  which becomes the pin. A re-pin changes the netlist every downstream flow
  sees (`bind-sram.sh` → `netlist-pnr/` → place-and-route) and needs a
  decision record plus a `manifests/` refresh (decision 0009, "Consequences").

Under klt 0.9.2 the regeneration reproduces `flow/netlist/` byte-identically
(`git status --porcelain -- flow/netlist` empty). To run the pinned release
where the host `klt` is newer:

```sh
pip install klayout-tools==0.9.2      # as README.md and manifests/README.md do, or
printf '#!/bin/sh\nexec uvx --from klayout-tools==0.9.2 klt "$@"\n' > /tmp/klt-0.9.2 && chmod +x /tmp/klt-0.9.2
KLT=/tmp/klt-0.9.2 TMPDIR=/tmp bash flow/synthesize.sh   # a shim leaves the host tool alone
```

`sta-preroute.sh` and `smoke/run.sh` also default to the host `klt`; they
write records, never `netlist/`, and are not guarded.

## TMPDIR on dispatch hosts (klayout-tools#6076)

On a dispatch host a session inherits a deep per-session temp directory
(`TMPDIR=/tmp/loom-nt/<uuid>/...`), and under it `klt synthesize` can wedge in
the yosys->abc handshake: a silent ~15-minute stall until the watchdog fires
(`KLT_TIMEOUT`, default 900 s), ending in rc=124 with a `*.watchdog.diag.txt`.
The suspected cause is long abc temp paths; the diagnosis is upstream's
(klayout-tools#6076) and is not verified here. Until that issue is fixed, run
the synthesis wrappers with a short temp directory:

```sh
TMPDIR=/tmp flow/synthesize.sh
```

Remove this section once klayout-tools#6076 is fixed.

## Macro timing model (SRAM Liberty)

Each of the three SRAM instances binds the nominal export corner
`tt_025C_3v30` through `macros[].lib` to
`macros/gf180-sram/sram_256x32__tt_025C_3v30.lib`, relative to the request,
and since `bcc08f0` also keys `default` to that file: klt from 0.10.13 reads the
macro Liberty in every corner of the route stage's sweep and refuses a map
with no entry for a swept corner (klayout-tools#9346), so the sweep times
the SRAM at `tt_025C_3v30` at all 15 corners.
The earlier view lacked Q output transition tables. Six fleet jobs with
that view exited `-11` in `place`, consistent with the resizer failure in
[2AMLogic/klayout-tools#10204](https://github.com/2AMLogic/klayout-tools/issues/10204).
The current pin includes measured `rise_transition` and `fall_transition`
tables on the clock-to-Q arc. The upstream one-SRAM wrapper reached `route`
with `timing_status: constrained` using this view and klt 0.10.9. A full
codec route and the SRAM arcs in its SDF remain to be verified.
[gf180-sram wrapper report](https://github.com/2AMLogic/gf180-sram/blob/6727ff0e4d8e65fc68b8f70c29145aa78ce2c01d/views/route/reports/sram_256x32_wrap.place-and-route.json)

The other four views the codec's STA
corners need (`ss_125C_2v97`, `ss_n40C_2v97`, `ff_n40C_3v63`, `ff_125C_3v63`)
are vendored alongside it and hashed in `reuse.lock.json`; running the
five-view STA is #34's job.

Read the views for what they are. Per their own header notes they come from
reduced-array schematic characterization (rows 0, 15 and 41 populated, a
20 fF stand-in per bit line for the rest, no wire RC, nominal devices), with
limited conditional timing arcs (`CEN`/`GWEN` `when` arcs for the measured
polarities). The output delays and transitions use a single input slew and
two output loads. The views omit pin capacitance, `max_capacitance`,
`min_period` and power. Treat SRAM slack as
indicative until a layout-extracted characterization replaces them.

SPEF is the routed interconnect parasitics. SDF and `spef_sta` use the
Liberty arcs loaded for the nominal corner, including the SRAM timing arcs.

## Cold start

Run from the repository root on a host runtime with the pinned PDK, the AWS
CLI, the `batch-runner-submit` profile and `KLT_BATCH_PROVISION_SCRIPT` set
to the fleet's `infra/aws/batch-fleet-provision.sh`. `flow/route-batch.sh` uses
the client release `flow/route-klt.version` names (0.10.18 since 2027-01-02)
for submission, status and collection. That file
is one line of numeric components separated by dots.
The wrapper checks `flow/pdk.env` and passes `--pdk gf180mcuD` explicitly so the
job selects the codec's metal stack on the worker. The heavy image build
pins runner klt 0.10.9 for the OpenROAD flow and post-route STA. Keep the
compatibility check enabled. It compares major and minor versions, so it
permits this patch version difference.
[Route tool pin](../spec/decision-records/0015-route-tool-pin.md)

For a local run, generate and verify the request's netlist before invoking
`klt place-and-route`.

```bash
set -eo pipefail
flow/bind-sram.sh
flow/bind-sram.sh --check
request=flow/place-and-route.json
```

The `heavy` job requests sixteen OpenROAD threads and 7,200 seconds (the
profile's own ceiling; a larger `job_timeout_s` does not lift it). The
600-second wait covers launch capacity. The bound netlist and vendored macro
views resolve inside the request directory, which klt uploads as a tree.
`flow/` in a checkout is over 1 GB. From the revision to submit, export the
request and the locked SRAM views to a fresh directory. Generate its netlist
with the binder and synthesized source from that same commit. Only these
inputs sit under the request directory that klt uploads.

```bash
set -eo pipefail
revision=$(git rev-parse HEAD)
bundle=$(mktemp -d)
git archive "$revision:flow" place-and-route.json macros | tar -x -C "$bundle"
mkdir "$bundle/netlist-pnr"
flow/export-bound-netlist.sh "$revision" > "$bundle/netlist-pnr/jpeg_codec_top_pnr.v"
request="$bundle/place-and-route.json"
```

```sh
flow/route-batch.sh "$request" --wait-for-capacity 600 --submit-only --format json
manifest="$(dirname "$request")/.klt/place-and-route/par-submit.json"
job_id=$(jq -er '.job_id' "$manifest")
flow/route-batch.sh "$request" --job-status "$job_id" --format json
flow/route-batch.sh "$request" --attach "$manifest" --format json > route-response.json
```

Keep the commit SHA, submission manifest and request tree for collection.
To attach from a later session, set `request` to the same request and
`manifest` to the saved manifest before running the attach command.

On success, preserve the response and the routed GDS, DEF, Verilog, SPEF
and SDF from the request's `.klt/place-and-route/` directory under
`flow/records/`. Record the client and runner versions from
`environment.remote.client_klt_version` and `environment.remote.runner_klt_version`
and the OpenROAD version from `engine_version` alongside the fleet job ID
and wall time. Check `provenance.pdk.name` is `gf180mcuD` and `power.pdn` is
`true`, then inspect the nominal SDF for clock-to-Q arcs on all three SRAMs.

**Measured on the fleet, 2026-12-27**
([record](records/20261227T194625Z-batch-route-a86ad08/)). All six jobs with
the old Liberty ended in `place` with OpenROAD `-11`. The two 16-thread
jobs without Liberty hit the 7,200 s heavy ceiling on bound netlist SHA-256
`29816b82…` (`timeout`, exit 124, 7,208 s and 7,211 s end to end). The only
timeout attach envelope contains a KLayout DEF layer-mapping warning from
the GDS merge reader. It gives neither the active operation at timeout nor
any per-stage duration. The bound netlist that followed, `57dbe8c4…`, with the
measured SRAM Liberty had no fleet runtime measurement at that point; the
heavylong records below supply it.

**The independent `--check … --rerun` pass is still open on #31.** Client
0.10.13 compared `environment.remote.job_id` during
`--check route-response.json --rerun`. Each submission gets a fresh ID, so
even replaying the same worker report returned exit 3 for drift. The 0.10.18
pin's source drops the per-job batch values from both sides of that
comparison (klayout-tools#11718); no codec rerun has exercised it. Use one
release for both the reference run and the independent rerun before recording
a reproduction pass. A route that outlives the `heavy` ceiling is rerun on
`heavylong` instead: `flow/route-heavylong.sh --submit --check <report>`
([below](#long-route-the-heavylong-profile)), a local-backend run on the
worker, so its report carries no `environment.remote` to compare.

The [earlier December 27 submission](records/20261227T181940Z-batch-submit-ed59aaf/)
reached upload and stopped before launch on a Codex container without the
submit profile.

## Long route: the `heavylong` profile

`klt place-and-route --backend batch` accepts one image profile, `heavy`,
whose job ceiling is 7,200 s. Two December 27 attempts reached that limit.
The fleet's `heavylong` profile runs the heavy image on a 32-vCPU, 128 GiB
instance with a 28,800 s ceiling, through 2am's `repo-script` job kind
([`infra/aws/repo-script-batch.md` §OpenROAD](https://github.com/2AMLogic/2am/blob/main/infra/aws/repo-script-batch.md)),
the path 2am#6548 documents for `klt place-and-route`.

The submitter archives one committed revision, extracts that archive for
validation, and sends the same archive after preflight passes. It reads the
klt pin (`0.10.18`) from the packaged `flow/route-klt.version` and uses the
packaged `flow/pdk.env` with the local PDK; the variant it exports goes to
preflight and to the fleet's `--needs pdk:<variant>`. `flow/preflight-route.py` runs the
pin's local place-and-route entry point up to the first OpenROAD invocation.
The worker expects one route using the default `.klt/place-and-route` output
directory. The first pinned job
([record](records/20261228T095443Z-heavylong-route-2052e8f/)) was refused in
41 s on the request as it stood: since #9340/#9346 klt reads `macros[].lib`
in every corner of the route stage's sweep and refuses a `lib` map with no
entry for a swept corner and no `default` key. `flow/route-job.sh` checks
`klt --version` against the packaged pin and sources `flow/pdk.env` against
the worker's deck before running `klt place-and-route --backend local`. This
pin loads the nominal SRAM Liberty in post-route STA before SDF export
([klayout-tools#9341](https://github.com/2AMLogic/klayout-tools/pull/9341)),
and prints each DEF-to-GDS merge pass with its time on stderr and in
`<top>_post_route_progress.json`
([klayout-tools#10927](https://github.com/2AMLogic/klayout-tools/pull/10927)).
From 0.10.18 the same log also names each step after the merge (the
pin-connectivity audit, the well-overlap check, SPEF extraction, SPEF STA and
the SDF write) before it starts, and the audit ends `unchecked` at
`request.pin_audit_timeout_s` (default 3600 s)
([klayout-tools#11787](https://github.com/2AMLogic/klayout-tools/pull/11787)).
The job records versions, deck revision and input hashes in `environment.txt`.
It snapshots the working directory every two minutes, excluding `.odb`
checkpoints, so the harness can preserve stage scripts and logs on interruption.
`timeline.log` records each file's first sight and mtime before the copy.
`process.log` records executable names and numeric counters for up to six
processes sorted by CPU usage. The job joins the snapshot writer before the
final copy. Success requires that copy, a successful route response with
`power.pdn: true` and all five nonempty routed files in the declared output.
`artifacts.sha256` lists those five files' SHA-256 as the worker wrote them. A
job that cannot write the list fails, and `environment.txt` announces it, so a
list lost later is a failed check, not a skipped one.

**A successful response reads `ok` or `ok_partial`.** On the 0.10.18 pin klt
reports `status: ok_partial`, still exit 0, whenever OpenROAD discloses a
technology-LEF rule it does not apply
([klayout-tools#10982](https://github.com/2AMLogic/klayout-tools/issues/10982)),
and its documentation states that every gf180mcu route does: the deck's LEF
states `LEF58_EOLENCLOSURE` on `Via1`–`Via4` and the router does not enforce
it. A smoke-counter route on the pin on this PDK reads exactly that
(2027-01-02, local OpenROAD `26Q3-1510-g6cb3f2b704`, not a codec result; the
fleet image's build differs, and what a codec response names is not known
until one is collected;
[stand-in record](records/20270102T025606Z-route-job-standin-a0849b4/)). The
job script as it stood at `9f2bf23` exited 1 on that response after klt's own
exit 0. The job therefore accepts both
words and logs the rules an `ok_partial` names; it used to require `ok`,
which no gf180mcu route on this pin can report. Which rules are acceptable is
`flow/check-route.sh`'s question, answered from
`flow/route-lef-rule-skips.json`: the four rules above, by layer and
property. An `ok_partial` that names any other rule, or none, fails the
check. Accepting a skip says the route finished; it is not a DRC result. The
cut layers' end-of-line enclosure is checked by the PDK-deck DRC of the
routed GDS (item 3, #32), and whether the 0.9.2 grader reads an `ok_partial`
response for item 11 (#40) is unverified.

```sh
flow/route-heavylong.sh --submit --dry-run   # stage only: checks --needs against the image manifest
flow/route-heavylong.sh --submit             # upload, launch, print the group id (does not wait)
flow/route-heavylong.sh --collect <group>    # wait for the shard and print the fresh download directory
flow/route-heavylong.sh --submit --check <record>/s00/files/build/pnr/place-and-route.json
                                             # the reproduction pass against a committed response
```

**The reproduction pass** (`--submit --check REPORT`) is the fleet form of
`klt place-and-route flow/place-and-route.json --check REPORT --rerun`, which
a dispatch worker cannot run: it routes the request again. REPORT is a
committed response of this request, named by its path in the repository. The
submitter refuses one that is not tracked at `HEAD`, did not reach `route`
with `ok` or `ok_partial`, was routed from another netlist than `HEAD`
binds, or does not name the klt release `HEAD` pins, before preflight and
upload. The release check is the flow's own: klt leaves its version out of the
comparison, so a report from another release could still read `match`. The job
repeats it before klt runs. The report travels in the tarball and the
job passes it to klt. The job writes klt's comparison to
`place-and-route.check.json` and the fresh report inside it to
`place-and-route.json`, so the collection reads like a first run's and
`flow/check-route.sh` applies to it unchanged. It exits 0 on `status: match`,
3 on `drifted`, as klt does, and keeps the regenerated files either way.
Compare the two runs' `artifacts.sha256` before claiming a regenerated hash.
The SDF's digest differs between any two runs on this pin: OpenSTA writes a
wall-clock `DATE` line into its header. Upstream fixed the line in
[klayout-tools#12511](https://github.com/2AMLogic/klayout-tools/pull/12511)
(`8c1e680d`); the `v0.10.18` tag is behind that merge, so the pin does not
have it.
The job script was run both ways
with the pinned klt on a stand-in (the smoke counter under the codec's top
name, no macros, two threads, local, 2027-01-02): the first run exited 0 on
`ok_partial` with the four rules logged, the `--check` run exited 0 with
`status: match` and an empty `drift`, and the two `artifacts.sha256` agreed
on the GDS, DEF, Verilog and SPEF and differed on the SDF, in the `DATE`
line only. That says the mode works.
[Stand-in record](records/20270102T025606Z-route-job-standin-a0849b4/)

The fleet's `heavylong` image is not fixed between two submissions. A dry run
at 2027-01-02 03:01Z resolved `ami-015cfcfe55ee56ef9`; the job launched at
00:09Z runs on `ami-0b9d55da80622d603`. Compare the `openroad:` and
`/etc/eda-batch-image.json` lines of the two `environment.txt` files before
reading a drifted reproduction pass as a property of the design.

The submitter takes the request, SRAM views, PDK and klt pins, pin reader and
worker script from one commit. It binds that commit's synthesized netlist in
a temporary directory and adds the result to the tarball at
`flow/netlist-pnr/jpeg_codec_top_pnr.v`. Preflight runs on an extraction of
the finished tarball. Commit before submitting so the group id ends in the
commit's short SHA and `job.json` records `source_sha256`. Collection requires
fleet access and the submitter. Each attempt creates a fresh directory under
`flow/.klt/route-heavylong/<group>/` (or `$REPO_SCRIPT_OUT/<group>/`).
Use the printed directory for that attempt's `group.json` and `s00/`.
The collected `s00/files/build/pnr/`
holds `place-and-route.json` (the response), `place-and-route.stderr`,
`environment.txt`, `job.log`, `timeline.log`, `process.log` and `klt/`
(stage `.tcl`, `openroad-logs/`, routed DEF, GDS, Verilog, SPEF, SDF,
metrics); `run.json` carries the exit code, wall time, instance type and
image id. The harness uploads outputs only when the job ends. Keep the
collected evidence under `flow/records/`. For jobs whose recorded worker used
`ps ... args`, exclude the raw `process.log` from published records and retain
only executable names and numeric counters if process data is needed. Check
for the nominal SRAM Liberty in the timing script and clock-to-Q arcs for all
three instances in the SDF before citing timing.

`flow/check-route.sh` makes those checks mechanical. Given a
collection's `s00/files/build/pnr` (or a record's copy of it), it exits
0 only when the response reads `status: ok` or an explained `ok_partial`
(above), `stage_reached: route` and `power.pdn: true` on PDK `gf180mcuD`;
the five artifacts the response names are nonempty under `klt/`, at the
sizes `klt-files.txt` lists and with the SHA-256s in `artifacts.sha256`;
every stage script that `write_sdf`s that SDF has `read_liberty`'d the
SRAM Liberty the request declares for its corner first; the SDF is a
complete `DELAYFILE` and carries a `CLK`-to-`Q` `IOPATH` on each of the
three SRAM instances (`u_m0.u_macro` in the SDF's `.`-divided
hierarchy); the response and worker klt versions are the pin; and the
worker hashes match the expected inputs. Run the checker from the revision
that produced the job. It compares the request and SRAM views in that checkout
and derives the netlist hash from `HEAD` for both the response and the worker
log. The checkout's generated netlist can be absent or stale. The JSON summary
carries the artifact SHA-256s and the response's route facts to quote in the
record. Lint exercises these checks on the stub worker's output in
`.github/scripts/test_route_heavylong.sh`. A check whose input is absent
(`worker_inputs` without `environment.txt`, `sdf_sram_arcs` without the
SDF, `worker_digests` for a job from before the worker wrote
`artifacts.sha256`; one that announces the list in `environment.txt`, or left
a `place-and-route.check.json`, fails without it) is listed with status `skip`
and does not by itself fail the run; quote it with the result. The summary's
`facts.skipped_lef_rules` lists the rules an `ok_partial` response names:
quote those with a `pass` too.

**Ran on the fleet, 2026-12-27 23:55Z – 2026-12-28 07:55Z**
([record](records/20261227T235310Z-heavylong-route-cf285e4/)). Job
`rs-20261227T235310Z-cf285e4-s00` on `m6i.8xlarge` (32 vCPU), Spot, image
`ami-0acb2e711dd62cf72`, request as committed (`fd969b44…`, 16 threads,
with the SRAM Liberty) on bound netlist `57dbe8c4…`, klt 0.10.0 (the
image's). It was ended at the 28,800 s cap with `TERM`, with no SPEF, SDF
or response. **The route itself finished:** global route in 4 s, detailed
routing in 19 min 03 s on 16 threads to 0 violations, the 15-corner sweep
committed, and a routed DEF, Verilog and GDS written (gzip'd in the record;
the GDS reads in KLayout but no audit, DRC or LVS result exists for it).
The December 27 record has no timestamp for merge completion, so the time
from merge completion to TERM is unknown. The pinned run below timed both
the sweep and the merge. Its per-pass merge timing came from
[klayout-tools#11673](https://github.com/2AMLogic/klayout-tools/issues/11673).

**On the 0.10.13 pin, 2026-12-28.** The first job with klt 0.10.13 installed
stopped after 41 s because the request's `macros[].lib` named only
`tt_025C_3v30`. The pin requires a macro Liberty for every swept corner
(klayout-tools#9346). [First pinned run](records/20261228T095443Z-heavylong-route-2052e8f/)

Job `rs-20261228T100121Z-bcc08f0-s00` launched at 10:02:12Z with 16 threads
on a Spot `m6i.8xlarge`. Its request (`bcc08f0`, SHA-256 `ef229ad0…`) keyed
`default` to the nominal SRAM Liberty. All 15 corner invocations read that
view with estimated parasitics. Setup slack was negative in nine views,
up from eight on December 27. The nominal view fell to −0.150298 ns.
The request also configures post-route SPEF STA to read the nominal Liberty.
Runtime verification is still open because the collection contains no SPEF
STA script, invocation or SDF. [Pinned run record](records/20261228T100121Z-heavylong-route-bcc08f0/)

The OpenROAD route took 34 min 41 s (30 min 51 s of detailed routing to
0 violations), the 15-corner sweep took 3 min and the DEF→GDS merge took
99.5 s. The GDS existed 42 min 25 s after klt started. **7 h 17 min elapsed
between merge completion at 10:46:00Z and TERM at 18:03:03Z.** During that
interval the process samples show one `klt` thread accumulating about one
CPU-second per wall-second. The pinned code calls the pin-connectivity audit,
well-overlap check and SPEF extraction in that order. The last stage
marker is `gds_write finished`, so the samples cannot divide the interval
among those operations or identify the one active at TERM. The pin audit is
a candidate because it runs first and extracts the flat top-cell netlist.
[Post-merge instrumentation issue](https://github.com/2AMLogic/klayout-tools/issues/11743)

**On the 0.10.18 pin, 2027-01-02: ended at the cap in SPEF extraction.** Job
`rs-20270102T000146Z-9f2bf23-0a96c535bb1ba7b3719acb7658f1e2e9-s00` ran the same
request (`ef229ad0…`) on the current bound netlist (`01774401…`). It had its GDS
40 min after klt started, with 0 routing DRC violations. klt then spent 7 h
17 min in `spef_extraction`, most of it on a single item of the
`vertical_coupling` phase (6 of 177,791 net-levels at the first heartbeat and at
the last). There is no SPEF, SDF or response. **Do not resubmit this request on
this pin:** nothing suggests it would fit the cap. The cost is filed as
[klayout-tools#12653](https://github.com/2AMLogic/klayout-tools/issues/12653).
[Route record](records/20270102T000146Z-heavylong-route-9f2bf23/)

**The same route without the SPEF and SDF steps finishes, and reproduces.** Job
`rs-20270102T081221Z-fe7d174-…-s00` ran the request with `post_route_spef` and
`post_route_sdf` off. klt exited 0 after 44 min 42 s with `ok_partial`,
`power.pdn: true` and no open nets, and the GDS, DEF and Verilog are
byte-identical to the job above, on another machine and image build. A third
run with `--check … --rerun` gave the same bytes again, but klt reported
`drifted` (exit 3): it compares the absolute path of `macros[].lib`, which holds
the job's directory
([klayout-tools#12660](https://github.com/2AMLogic/klayout-tools/issues/12660)).
The committed request is unchanged: switching it is an open decision on #31.
[Probe record](records/20270102T081221Z-route-only-probe-fe7d174/)

**OpenRCX, measured as an alternative SPEF source, 2027-01-02.** On that job's
routed DEF, `klt extract` with `"engine": "openrcx"` and the PDK's nominal rules
wrote a SPEF covering every routed net in 42 s. A plain OpenROAD script then
wrote a complete SDF in 46 s, with all three SRAMs' arcs. The script stands in
for `klt sta`, which does not finish on this design
([klayout-tools#12641](https://github.com/2AMLogic/klayout-tools/issues/12641)).
Nominal setup slack with these wires is **-9.41 ns**, where the route stage's
estimate read +0.97 ns. The committed request does not use OpenRCX, and
`klt place-and-route` cannot select it
([klayout-tools#12654](https://github.com/2AMLogic/klayout-tools/issues/12654)).
[Record on the current route](records/20270102T081621Z-openrcx-sdf-11477db/),
[first probe](records/20270102T051920Z-openrcx-probe-4826b02/)

The December 28 record also carries the item-2 envelope path rehearsed on the December 27
stream (mint with `--attest 2 --input` on 0.10.13; the 0.9.2 grader reads it
`met`), for a collection to apply once a run completes and a rerun supplies
the regeneration hash. The pinned stream's geometry digest differs from the
December 27 stream's; the two ran different requests, so that is not a
reproducibility result either way.

## Option C size estimate (decision 0004, issue #115)

Decision record 0004's **option C** is standard-cell RAM in place of the
`gf180-sram` macros; its options table leaves the 9-track area "not estimated
here (unverified)". The estimate below was recorded on 2026-11-14 from a
synthesis run whose request was `synthesize.json` with two fields changed --
`sram_blackbox.v` replaced by a standard-cell body for `gf180_sram_256x32`, and
`outputs.dir` pointed away from the committed `netlist/` -- so the figures are
like-for-like on library (`gf180mcu_fd_sc_mcu9t5v0`), corner (`ss_125C_3v00`)
and clock (20 ns). Nothing under `rtl/` changed: `jc_sram_wrap.v` instantiates
`gf180_sram_256x32` by module name, so giving that name a synthesizable body is
the whole substitution.

| `report.json` key | baseline (3 black boxes) | option C | delta |
|---|---|---|---|
| `instance_count` | 31,341 | 129,467 | +98,126 (4.13x) |
| `area_um2` | 1,118,900.97 | 4,886,480.39 | +3,767,579.42 (4.37x) |
| `sequential_area_um2` | 394,661.84 | 2,344,420.92 | +1,949,759.08 (5.94x) |

**Option C costs about 3.77 mm² of extra cell area (1.12 -> 4.89 mm²).** The
record is `records/20261114T084338Z-17614fc/`; read its `README.md` before
quoting any number from it.

**Synthesis only** -- no placement, no routing, no STA, so not evidence for any
maturity rung. **It does not invoke decision 0004's fallback gate**: 0004 still
adopts option A, `netlist/` is untouched, `manifests/` is unchanged, and
switching to option C would still need a new decision record.

**The runner is retired (#380).** The estimate was a one-off input to decision
0004's standard-cell fallback, which applied if the macro lacked LEF and
Liberty views; both are now vendored under `flow/macros/gf180-sram/`. The
runner (`synthesize-optc.sh` and `sram_stdcell.v`) is no longer in the tree,
and the record is kept as written, including its instructions for re-running
it. To re-estimate option C against current RTL, restore both files from git
history (`b223047` carries them) and record the result in a new directory.

## History: item 2 before the full-macro abstract (PR #77, 2026-10-28)

The netlist leaves three `gf180_sram_256x32` instances as black boxes
(`netlist/jpeg_codec_top_blackboxes.txt`, pins `CLK CEN GWEN WEN[31:0] A[7:0]
D[31:0] Q[31:0]`). OpenROAD needs a LEF master for each. Until 2026-12-06 the
only physical view `gf180-sram` published (`views/sram_256x32_array.lef`) was
a different macro (`sram_256x32_array`, 322 `WL/BL/BLB` pins, array core
only), so it could not stand in; wrapping or renaming it would be designing a
macro here, which this repo does not do. `place-and-route.json` therefore
declared no `macros[]`, and the run stopped at floorplan:

```
[ERROR ORD-2013] instance u_m0/u_macro LEF master gf180_sram_256x32 not found.
```

Recorded as it ran in `records/20261028T050500Z-a53678d/` (klt wrote the failure
envelope to stderr and nothing to stdout, so `place-and-route.json` there is a
copy of `place-and-route.stderr`). That was the state before the full-macro
abstract existed; the next section is the current one.

## Status: item 2 is NOT met: macro name bound, but no full route and no envelope yet

The [December 27 fleet record](records/20261227T194625Z-batch-route-a86ad08/)
covers eight jobs on the earlier netlist and macro pin. The
[heavylong job](records/20261227T235310Z-heavylong-route-cf285e4/) on the
December 27 bound netlist (`57dbe8c4…`) with the measured SRAM Liberty routed to
0 violations (19 min 03 s of detailed routing on 16 threads), then reached
its 28,800 s ceiling. Its routed DEF, Verilog and GDS are committed; no SPEF,
SDF or response was collected. On December 28 the pin refused that request
in 41 s ([record](records/20261228T095443Z-heavylong-route-2052e8f/)); with
the SRAM Liberty keyed for every swept corner, job
[`rs-20261228T100121Z-bcc08f0-s00`](records/20261228T100121Z-heavylong-route-bcc08f0/)
completed the DEF→GDS merge and reached its 28,800 s ceiling 7 h 17 min
later. The samples show about one core busy in `klt` during that interval.
The operation active at TERM is unknown. The record includes routed DEF,
Verilog and GDS. Item 2 still needs a completed response with `power.pdn: true`,
the SPEF and SDF, the item-2 envelope and the `--check … --rerun` pass.
[Post-merge tracking issue](https://github.com/2AMLogic/klayout-tools/issues/11743)
That issue closed upstream on 2026-12-29; klt 0.10.18 is the first published
release with the change, which names the steps after the merge.
On 2027-01-02 the pin moved to it and job
[`rs-20270102T000146Z-9f2bf23-…-s00`](records/20270102T000146Z-heavylong-route-9f2bf23/)
routed the current bound netlist (`01774401…`). It reached the same ceiling, in
klt's SPEF extraction.

`gf180-sram` published the full-macro abstract on 2026-12-06.
`reuse.lock.json` pins `2AMLogic/gf180-sram` at `6727ff0` and records
the SHA-256 of all seven views vendored under `flow/macros/gf180-sram/`
(decision 0004, "Consequences"). The physical views are
`views/sram_256x32.lef` (`MACRO sram_256x32`, `SIZE 676.53 BY 611.625`,
109 pins) and `layout/macro/sram_256x32.gds`. The five Liberty views are
described under "Macro timing model" above. `place-and-route.json` declares
the three instances against that LEF/GDS (`cell: sram_256x32`), in a row along the
bottom of the core: `u_m0/u_macro` at (20.16, 40.32), `u_m1/u_macro` at
(710.08, 40.32), `u_m2/u_macro` at (1400.0, 40.32), all `R0`, with a 2 um
PDN `halo` and a 5 um placement `keepout` (why two numbers, below). Spec §13
fixes the memory map, not coordinates; the three coordinates are this
flow's own choice.

As committed at `498aefa`, the run stopped in the `floorplan` stage, on a
name rather than a missing view (since resolved by "Name binding" below):

```
[ERROR ORD-2013] instance u_m0/u_macro LEF master gf180_sram_256x32 not found.
```

The synthesized netlist instantiates the macro as `gf180_sram_256x32`
(`rtl/jc_sram_wrap.v`, `flow/sram_blackbox.v`; sha256 `6aa390d0…` in
`netlist/report.json`). The published LEF, GDS top cell and behavioural
model are all named `sram_256x32`, and `gf180-sram`'s `views/README.md` says
a consumer that instantiates the block under another name "maps that name to
this master". klt 0.9.2 has no such mapping: `macros[].cell` must equal the
LEF's own `MACRO` name (`cell 'gf180_sram_256x32' does not match the MACRO
name its own lef declares ('sram_256x32')`), which is also the spelling its
ORD-2013 hint recommends. Filed generically as
[2AMLogic/klayout-tools#9326](https://github.com/2AMLogic/klayout-tools/issues/9326).
Which side gives way -- the consumer-side module name (RTL, black box and
simulation model, then re-synthesis) or a scripted rename between synthesis
and place-and-route -- was asked on #31; option a (scripted rename) was
selected on 2026-12-09 under `--yolo` and is implemented below. No routed
GDS exists yet, and `manifests/gf180-jpeg-codec.json` is unchanged.

Recorded as it ran in `records/20261207T142028Z-498aefa/` (envelope on
stderr only, as before; the record's `README.md` lists the files).

### Name binding (issue #31, decision option a)

`flow/bind-sram.sh` derives `netlist-pnr/jpeg_codec_top_pnr.v` from
`netlist/jpeg_codec_top_synth.v`: one `sed` substitution renames the single
`gf180_sram_256x32` instantiation (inside `jc_sram_wrap`, instantiated three
times) to `sram_256x32`, and the script refuses unless exactly one such line
exists. Git ignores the generated `netlist-pnr/` directory.
`flow/bind-sram.sh --check` compares the local output with a fresh derivation
and exits 1 if the output is missing or stale. Lint step 11 generates the
netlist, checks it and exercises the route and SRAM timing inputs.
`place-and-route.json` reads the generated file. The name binding itself
requires no re-synthesis or attestation refresh.
The decision was auto-selected under `--yolo`, not a human ruling.

Not done here: the full route (multi-hour), the item 2 envelope and the
`--rerun` check. A floorplan-stage run of the new request under klt 0.9.2 was
attempted from an issue worktree and failed before reaching the netlist
(`ORD-0001 .../layout/macros/gf180-sram/sram_256x32.lef does not exist`). The
LEF existed on the host. The OpenROAD container may not have mounted the
directory containing it, but the invocation directory was not recorded, so
the cause is unconfirmed. The [later full-route attempt](#full-route-attempt-2026-12-10-issue-31-not-evidence-item-2-still-unmet)
re-verified the request through CTS from a worktree.

### Measured with the name bound (exploratory, not evidence)

To learn whether anything *else* blocks, the same request was run once
against a scratch copy of the committed netlist with that one instantiation
renamed to the LEF master (`sram_256x32 u_macro (`), a file that is not
committed. Neither that request nor its outputs are committed. Findings:

- **Macro halo versus rows.** `tapcell` cuts the rows around each hard macro
  and leaves about 2 um between the macro edge and the first remaining row
  segment (`The initial 683 rows … were cut with 3 shapes for a total of
  1052 rows`). A macro PDN grid regenerates followpins inside its region, so
  pdngen refuses a halo that reaches a row: with `halo: 5` the floorplan
  stage fails `[ERROR PDN-0008] macro_u_m0/u_macro - u_m0/u_macro halo
  overlaps row ROW_1_1 (and 248 other row(s)); reduce the halo to at most
  "2.0800 5.0000 2.2700 3.4150"`. Hence `halo: 2.0` (what pdngen sees) and a
  separate `keepout: 5.0` (the placement blockage, which pdngen never sees).
  With those two numbers the floorplan stage passes in 22 s and its response
  reads `power.pdn: true` and `power.tapcell_master:
  gf180mcu_fd_sc_mcu9t5v0__filltie`, with the core grid and three macro
  grids inserted.
- **Pin access.** Every macro pin is accessible: TritonRoute's pin-access
  summary reports `#macroGenAp 33834`, `#macroValidViaAp 33476`,
  `#macroNoAp 0` (and `#stdCellPinNoAp 0` over 195,773 standard-cell pins).
  The abstract's signal pins are 0.35 um Metal2 stubs whose x positions are
  not on the 0.56 um Metal2 track grid (17.84 um group pitch), so this was
  not a given.
- **Duration.** Floorplan 22 s, placement about 5 min, CTS about 1 min, pin
  access about 2 min. Detailed routing was stopped by hand at 30 % of its
  first iteration, 25 min in (0 violations at 20 %, 5,666 at 30 %; the 0th
  iteration is the initial pass and the later ones repair), so this probe
  says nothing about whether the design closes: a full route is a run of
  well over an hour, which the 900 s default of `KLT_TIMEOUT` does not
  cover, and the SPEF pass the issue also owes is slower still with a hard
  macro
  ([2AMLogic/klayout-tools#9324](https://github.com/2AMLogic/klayout-tools/issues/9324)).
- **PDN reach to the macro supply pins (geometry only).** Read off the
  CTS-stage DEF (`SPECIALNETS`): each macro's `VDD` and `VSS` ITerm is on its
  supply net, and each macro's Metal3 supply strap carries 15 Metal3-Metal4
  via landings at the 44.8 um strap pitch (`u_m0`: `VDD` at x = 29.68 +
  k x 44.8 um, `VSS` at 24.64 + k x 44.8 um; `u_m1` and `u_m2` the same
  shifted by their x origins), and none on the other supply's strap. The
  straps that land there are the core grid's own Metal4 straps, each one
  segment from y = 9.63 um to 3447.81 um (`VDD`) or 4.59 to 3442.77 um
  (`VSS`), continuous over the macros; the vias are klt's per-macro
  `define_pdn_grid -macro` + `add_pdn_connect -layers {Metal3 Metal4}`. The
  smoke request's two `connects` (Metal1-Metal4, Metal4-Metal5) do not reach
  a Metal3 pin on their own. No Metal1 followpin has a point inside any
  macro footprint. This is a reading of one DEF, not an LVS or ERC verdict:
  #33 and #40 grade the connectivity properly.

### Full-route attempt, 2026-12-10 (issue #31; not evidence, item 2 still unmet)

`klt place-and-route flow/place-and-route.json --resume` (klt 0.9.2, run from
an issue worktree at `26fcaa9`, one local unit) completed floorplan, placement
and CTS. A normal checkout was not required to pass those stages. The earlier
`ORD-0001` did not recur, but this run did not test the container-mount
hypothesis. Detailed routing was killed at the session's 2 h background
limit with no routed output. The live transcript showed iteration 0 ending at
31,272 violations after about 1 h 15 min of routing, and iteration 1 at 60 %
(19,620 violations, 39 min in) when stopped. That transcript was not retained.
The stage does not checkpoint inside TritonRoute, so
`--resume` would restart routing from zero. One core is used throughout
(tracked upstream as 2AMLogic/klayout-tools#6898). The route needs either a
multi-threaded detailed route or an executor with a limit above 2 h; neither
was worked around here. Remaining boxes on #31: the routed GDS/DEF/SPEF
record, the item 2 envelope, and the `--check ... --rerun` pass.

## Pre-route timing (issue #114)

`sta-preroute.json` + `sta-preroute.sh` time the committed netlist with `klt
sta` in `verilog` mode — DEF-free, `geometry_source: "netlist_estimate"` — at
the five `spec/codec.md` §10 Liberty views, 20 ns clock, 2 ns input and output
delay. The newest record is `records/20261114T073850Z-62d88e1/`; read its
`README.md` before quoting any number from it.

```sh
. flow/pdk.env
flow/sta-preroute.sh          # writes a NEW records/<timestamp>-<sha> directory
```

Exit status 1 is expected — four of the sixteen requests fail by design (below).

**What was timed**: the twelve nameable macro-free top-level children of
`jpeg_codec_top`, one request each, all five views per request via
`pdk.corners`. Cell delays only: the resolved library declares no `wire_load`
group, so OpenSTA attached **zero** wire parasitics. Not signoff evidence, and
not T1 item 5 evidence — #34 owns that, post-route with SPEF.
`manifests/gf180-jpeg-codec.json` is unchanged.

**What was not, and why**:

- **`jpeg_codec_top` itself.** `link_design` resolves netlist instances against
  loaded LEF masters, so the macro gap that stops place-and-route stops STA the
  same way:

  ```
  [ERROR ORD-2013] instance u_m0/u_macro LEF master gf180_sram_256x32 not found.
  ```

  Kept as a negative control in the record. `jc_sram_wrap` and everything
  reached through it is therefore **absent** from the numbers, not merely
  untimed. OpenSTA's untimed-black-box behaviour (`STA-0198`) covers a missing
  macro Liberty, not a missing LEF, so black-boxing the macro is not reachable
  here. Filed generically as 2AMLogic/klayout-tools#5707.
- **The three `jc_sram_arb` arbiters.** Verifying the child list against the
  netlist found fifteen macro-free children, not twelve: Yosys emits the
  arbiters as escaped identifiers (`$paramod\jc_sram_arb\N=s32'0…`). `klt`
  interpolates `hdl_toplevel` into its generated Tcl unquoted, so Tcl eats the
  name (`can't read "paramod": no such variable`) and no spelling in the
  request survives. All three were requested and recorded as they ran. Filed
  generically as 2AMLogic/klayout-tools#5708.
- **Inter-module paths.** A submodule-scoped run constrains that module's own
  ports with a fixed I/O delay and does not see the real cross-boundary driver
  or load.

**Finding: the logic misses the 20 ns clock pre-route by 2.6x.** Worst setup
slack over all sixty module/view points is **−31.07 ns, `jc_dct` at
`ss_125C_3v00`** (`u_eng/_14559_/Q` → `u_eng/_14973_/D`, 1,253 setup
violations), implying `fmax_mhz` 19.58 against the 50 MHz signoff clock. Eight
of twelve modules fail setup at `ss_125C_3v00`; `jc_dct`, `jc_downsample` and
`jc_quant` fail even at `tt_025C_3v30`; `jc_cfg_regs`, `jc_mb_ctrl`,
`jc_out_mux` and `jc_zigzag` meet setup at all five views. Hold is met
everywhere, which will not survive CTS. This agrees to ~6% with the
synthesis-time ABC heuristic already in `netlist/report.json`
(`critical_path_ps: 48058.32` at the same corner, `sta: null`). Nothing was
changed to improve or hide it — that decision belongs in a decision record.

`sta-preroute.modules` pins the macro-free child list derived from the
committed netlist; the runner refuses to start if the netlist has drifted from
it, so a re-synthesis cannot silently change what "all macro-free children"
means. Regenerate with `flow/sta-preroute.sh --update-modules`.
