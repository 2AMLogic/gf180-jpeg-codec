# Issue #165 — full synthesis reproduces the committed netlist (klt 0.9.2); host klt 0.10.14 does not

Run 2026-12-27 16:28–16:38Z on host `loom-crew-11` (16 vCPU, load average
49 → 25 over the runs), in a clean disposable worktree at
`e78c61278824f063ebfd1545e3d116b8bd590612` (= `origin/main` at run time,
branch `feature/issue-165`). Every command below ran with `TMPDIR=/tmp`
(the ambient `TMPDIR` was `/tmp/loom-nt/3f84648090c7445c`, see `flow/README.md`)
and with `flow/pdk.env` and `flow/klt-watchdog.sh` sourced. The watchdog
(`klt_bounded`, `KLT_TIMEOUT=900`) bounded every engine run; no run reached
the bound and no `*.diag.txt` was written.

## Verdict

| Acceptance criterion | Result |
|---|---|
| Bounded `klt synthesize … --check … --rerun` exits 0, `status: "match"` | **met** with klt **0.9.2** (the tool of record): exit 0, `match`, 55 s |
| `bash flow/synthesize.sh` exits 0; pre-cleanup `git status --porcelain -- flow/netlist` empty; netlist SHA-256 = committed report | **met** with `KLT=` klt **0.9.2**: exit 0, status empty, diff empty, sha `6aa390d0…` |
| `bash flow/synthesize.sh --check` exits 0 | **met**: exit 0, `status: match` (both klt builds) |
| Fresh append-only record + issue comment | this directory |

The committed netlist is intact and reproducible byte for byte by the tool
that produced it. **The host's default `klt` (`0.10.14.dev890+g7f510ae0cc2a`)
does not reproduce it**: it emits a different Yosys script and a netlist with
13,998 fewer tie cells. That is a tool-version effect, not RTL drift — both
klt builds' cheap `--check` confirm the RTL and deck hashes still match the
committed report. Details in "Host klt 0.10.14" below.

## Worker qualification

`provision.sh check --section eda` (2AMLogic/2am @ `f900f37ae`), exit **0**,
0 drift items: yosys resolves through the #7445 `COLUMNS=1000` wrapper, both
ABC handshake smoke rows pass, the EDA manifest matches disk. Full output in
`versions.txt`.

## Tool versions

- **klt, tool of record**: `0.9.2` (`klt_reinstall_spec klayout-tools==0.9.2`,
  git `046ba74652fc096bd97071fc3237f7159dd40183`), KLayout `0.30.14` — from
  the PyPI package in a throwaway venv (`uv venv` + `uv pip install
  klayout-tools==0.9.2` under `/tmp`), not a host tool. Both values equal the
  committed report's provenance. `flow/synthesize.sh` runs `"$KLT"` as one
  word, so the wrapper was invoked with `KLT=<venv>/bin/klt`.
- **klt, host default** (`klt` on `PATH`): `0.10.14.dev890+g7f510ae0cc2a`,
  KLayout `0.30.14`.
- **yosys**: `0.67+post (git sha1 b8e7da6f40ae8f552c116bf6c359b07c6533e159)`
  via the #7445 wrapper — equals the committed `engine_version`.
- **PDK**: `open_pdks f6eeac7dad085ffcc829ccfd721f7b4ce39edcf7` (= `flow/pdk.env`
  pin); deck `gf180mcu_fd_sc_mcu9t5v0__ss_125C_3v00`.

## Baseline at `e78c612`

`git show HEAD:flow/netlist/report.json | jq '{netlist_sha256, instance_count,
area_um2, provenance}'`:

- `netlist_sha256` `6aa390d0340fb57f977a7a89c1d8508e0e3d087ccd9664c252f6ac4108acb69c`
  — `sha256sum flow/netlist/jpeg_codec_top_synth.v` agrees.
- `instance_count` 73127, `area_um2` 2337195.5712, `sequential_area_um2` 940265.6256.
- provenance klt `0.9.2` / klayout `0.30.14`.
- Initial `git status --porcelain -- flow/netlist`: empty. Initial
  `git diff --stat -- flow/netlist`: empty. (`baseline.txt`)

## Step 1 — bounded `--rerun` (test plan step 2)

From `flow/`:

```sh
KLT_TIMEOUT=900 klt_bounded <stdout.json> - <diag.txt> \
  klt synthesize synthesize.json --check netlist/report.json --rerun --format json
```

| klt | exit | verdict | wall | file |
|---|---|---|---|---|
| **0.9.2** | **0** | **`status: "match"`**, no `drift` | 55 s (16:31:50→16:32:45) | `step1-rerun-klt092.stdout.json` |
| 0.10.14 | 3 | `status: "drifted"`, 7 fields | 75 s (16:29:19→16:30:34) | `step1-rerun-hostklt.stdout.json` |

The 0.9.2 rerun's fresh report: 73127 instances, 2337195.5712 µm²,
`netlist_sha256 6aa390d0…` — identical to the committed one. Error output on
stderr: **empty** for both runs. Diag file: not written (no expiry).
`--rerun` wrote into `flow/.klt/synthesize/run-<uuid>/` (gitignored, removed
at cleanup); `git status --porcelain -- flow/netlist` after each run: **empty**;
netlist sha after each run: `6aa390d0…`.

**Live process reading** (requested by the Judge on PR #174), from
`step1-rerun-klt092.monitor.txt` (15 s samples): this run's `yosys -s
…/issue-165/flow/.klt/synthesize/run-…` at etime 00:13 in state `R` at
96.6 % CPU; at etime 00:29 in `S` / `anon_pipe_read` at 65.1 % cumulative
CPU **with its child `yosys-abc -s` in state `R` at 100 % CPU**; by the next
sample yosys had finished and klt's next yosys invocation was running at
97.8 %. That is the healthy yosys→abc handshake (abc consuming CPU while
yosys waits on its pipe), not the #155 wedge (both at ~0 % CPU forever).

## Step 2 — full wrapper (test plan step 3), klt 0.9.2

From the repository root:

```sh
TMPDIR=/tmp KLT=/tmp/klt-092-venv-issue165/bin/klt bash flow/synthesize.sh
```

- Exit **0**, 61 s (16:33:11→16:34:12), `netlist in flow/netlist/jpeg_codec_top_synth.v`.
- **Pre-cleanup** (captured immediately after regeneration, before any
  restore — `step2-wrapper-klt092.log`, `*.precleanup.{status,diff,sha256}.txt`):
  - `sha256sum flow/netlist/jpeg_codec_top_synth.v`:
    `6aa390d0340fb57f977a7a89c1d8508e0e3d087ccd9664c252f6ac4108acb69c`
    = the committed report's `netlist_sha256` at `e78c612`.
  - `git status --porcelain -- flow/netlist`: **empty**.
  - `git diff --stat -- flow/netlist`: **empty**.
  - `cmp` against `HEAD` of `report.json`, `synth_jpeg_codec_top.ys`,
    `jpeg_codec_top_stats.json`: identical; `git diff --name-only HEAD --
    flow/netlist`: empty. The regenerated report's provenance is klt `0.9.2`
    / `klayout-tools==0.9.2` / klayout `0.30.14`.
- `bash flow/synthesize.sh --check` on the regenerated output, same `KLT`:
  exit **0**, `status: match` — `[OK]` input hash, deck hash, parameters,
  defines, netlist_sha256. (`step2-check.log`)

## Host klt 0.10.14 — what the default `bash flow/synthesize.sh` does here

Run for completeness, since `KLT` defaults to `klt` on `PATH`:

```sh
TMPDIR=/tmp KLT=/home/ubuntu/.local/bin/klt bash flow/synthesize.sh
```

Exit 0 (58 s), but the **pre-cleanup status is dirty** — this is a netlist
change, not a version-only provenance change:

```
 M flow/netlist/jpeg_codec_top_stats.json
 M flow/netlist/jpeg_codec_top_synth.v
 M flow/netlist/report.json
 M flow/netlist/synth_jpeg_codec_top.ys
?? flow/netlist/jpeg_codec_top_pre_map_stats.json

 flow/netlist/jpeg_codec_top_stats.json |    280 +-
 flow/netlist/jpeg_codec_top_synth.v    | 591566 ++++++++++++++----------------
 flow/netlist/report.json               |    309 +-
 flow/netlist/synth_jpeg_codec_top.ys   |      4 +
 4 files changed, 266881 insertions(+), 325278 deletions(-)
```

Regenerated netlist sha `3159ac71a1db17d4589a640aac2b3ad6353501fb424bc3db6f52acff8621627f`.
Field-level diff in `hostklt-0.10.14-fullwrapper/report.json.field-diff.txt`
(unified diffs of `report.json`, the `.ys` and `stats.json` beside it):

- **Netlist / result changes**: `netlist_sha256`, `instance_count`
  73127 → 59129, `area_um2` 2337195.5712 → 2179163.7504,
  `instance_counts_by_type` — exactly two cell types differ and they account
  for the whole delta: `…__tiel` 15589 → 1827 (−13762), `…__tieh` 253 → 17
  (−236); sum −13998 = 59129 − 73127. New keys `modules`,
  `netlist_sha256_banner_normalised`, `sources_unused`.
- **Version-only changes** (`provenance`): `klt_version`, `klt_git_commit`,
  `klt_reinstall_spec` (→ a git+https spec naming the host's build),
  `input.content_hash` (hash scheme changed between builds) and the new
  `input.ordered_content_hash`. `klayout_version` (`0.30.14`),
  `deck.content_hash` and `pdk.version` are unchanged. `timing` differs only
  by the new sub-fields `scope`, `scope_note`, `wire_load_reported`.
- **Unchanged**: `sequential_area_um2` 940265.6256, `timing.critical_path_ps`
  19985.14 and all 36 `timing.regions`, `structural`, `warnings` (3), `sta`,
  `engine_version`, `status`.
- **Mechanism** (`hostklt-0.10.14-fullwrapper/synth_ys.diff.txt`): 0.10.14
  generates a different Yosys script — it adds `proc` and
  `setattr -set keep 1 w:* a:keep %i %ci1:+[Q] c:* %i` before `synth`, a
  `tee -o …pre_map_stats.json stat` after `synth`, and a second `clean`
  after `hilomap`.
- `bash flow/synthesize.sh --check` with the host klt: exit **0**,
  `status: match` (6 `[OK]`, 1 `[SKIPPED] provenance.input.ordered_content_hash`
  — the committed report predates klayout-tools #10945). So the cheap check
  passing under 0.10.14 says nothing about byte-identity on regeneration,
  consistent with the Curator's earlier note.

The rerun's 7-field drift list (0.10.14) is the same finding from the
non-destructive path: `area_um2`, `instance_count`,
`instance_counts_by_type.…tieh`, `instance_counts_by_type.…tiel`, `modules`
(committed `null`), `netlist_sha256`, `netlist_sha256_banner_normalised`.
Its scratch artifacts (script, stats, `.ys` diff) are in
`hostklt-0.10.14-scratch/`.

## Restore and cleanup

Never committed: `git checkout -- flow/netlist; git clean -fx -- flow/netlist`
restored the tracked files and removed the untracked/ignored run outputs
(`restore.log`). After restore: status empty, netlist sha `6aa390d0…`, `cmp`
of `report.json` and the netlist against `HEAD` identical. The gitignored
`flow/.klt/` scratch (23 MB) was removed. Final `git status --porcelain`:
`?? flow/records/20261227T162817Z-e78c612/` only.

## Consequence

Issue #156's watchdog leaves a healthy `flow/synthesize.sh` unchanged: under
`klt_bounded` the run completes, its output is byte-identical to the
committed baseline and no diagnostic is written. The baseline itself is
current for the RTL at `e78c612` under the tool of record.

Two things for the project to decide, both out of this issue's scope:
(a) `flow/synthesize.sh` does not pin klt, so on a worker whose `klt` is
newer than the tool of record a bare regeneration silently produces a
different netlist (−13,998 tie cells on 0.10.14); (b) whether to re-pin the
tool of record to a 0.10.x klt and regenerate — a deliberate change, not a
refresh to make a comparison pass.

## Files

- `baseline.txt` — initial status/diff, committed sha, baseline report fields.
- `versions.txt` — EDA provision check, tool versions, PDK, host load.
- `step1-rerun-klt092.{log,stdout.json,stderr.txt,monitor.txt}` — the
  `match` verdict (tool of record).
- `step1-rerun-hostklt.{log,stdout.json,stderr.txt,monitor.txt}` — the
  `drifted` verdict (host klt).
- `step2-wrapper-klt092.{log,precleanup.status.txt,precleanup.diff.txt,precleanup.sha256.txt,monitor.txt}`,
  `step2-check.log` — full wrapper, pre-cleanup status (empty), `--check`.
- `step2-wrapper-hostklt.{log,precleanup.numstat.txt,precleanup.status.txt,precleanup.sha256.txt,monitor.txt}`
  — full wrapper under the host klt, pre-cleanup status and diff stat.
- `hostklt-0.10.14-fullwrapper/` — unified diffs of `report.json`, the `.ys`
  and `stats.json`, and the field-level summary.
- `hostklt-0.10.14-scratch/` — the rerun's generated script, stats and `.ys` diff.
- `restore.log` — restore and final state.
