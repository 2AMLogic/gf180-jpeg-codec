# Issue #31 — the route job script on the pinned klt, stand-in design, 2027-01-02

`flow/route-job.sh` was run three times with klt **0.10.18** on a stand-in
design, locally on dispatch worker `loom-crew-8`: once as the in-flight codec
job carries it (`9f2bf23`), and twice as `a0849b4` leaves it (a first route,
then the reproduction pass against that route's report).

**Nothing here is evidence about the codec.** The stand-in is the smoke
counter synthesized under the codec's top name (`standin/`, 2,983-byte
netlist, no SRAM macro, two threads, corner `tt_025C_5v00`), on the local
OpenROAD `26Q3-1510-g6cb3f2b704`, not the fleet image's. It shows what the
job script does with a real response from the pin. Item 2 stays `unmet` /
`no_evidence`.

## Result

| Run | Script | klt | Job exit | `job.log` |
|---|---|---|---|---|
| `old-9f2bf23/` | `9f2bf23`, byte-identical to the in-flight job's `job/route-job.sh` | exit 0 after 31 s, `status: ok_partial` | **1** | `missing successful route response with power.pdn true` |
| `new-first/` | `a0849b4` | exit 0 after 74 s, `status: ok_partial` | **0** | names the four rules |
| `new-rerun/` | `a0849b4`, `--check records/report.json` | exit 0 after 26 s, `status: match`, `drift: []` | **0** | `check: status match, 0 drifted field(s)` |

The three responses read `status: ok_partial`, `stage_reached: route`,
`power.pdn: true`, and list the same four skipped rules in
`lef_rule_coverage.skipped_rules`: `LEF58_EOLENCLOSURE` on `Via1`, `Via2`,
`Via3` and `Via4`, each `kind: unsupported`, `code: ODB-0388`.

**The old script turns a finished route into a failed job.** It requires
`.status == "ok"`. klt 0.10.18 does not report `ok` for a gf180mcu route
(klayout-tools#10982). The in-flight codec job
([submission record](../20270102T000146Z-heavylong-route-9f2bf23/)) carries
that script, so if its klt finishes, the shard will end `failed`, exit 1,
after klt's own exit 0 and the final copy.

### The two `a0849b4` runs compared

`new-first/artifacts.sha256` and `new-rerun/artifacts.sha256` agree on four
of the five files and differ on the SDF:

| File | Same bytes in both runs |
|---|---|
| `jpeg_codec_top.gds` | yes, `eb363e0d…` |
| `jpeg_codec_top.def` | yes, `79f3ac24…` |
| `jpeg_codec_top.v` | yes, `0967e2bb…` |
| `jpeg_codec_top_route.spef` | yes, `b631fbd0…` |
| `jpeg_codec_top_route.sdf` | no: one line differs, OpenSTA's `(DATE "…")` header |

So an SDF byte digest cannot be compared across runs on this pin, on any
design. Upstream gave the line a fixed value in
[klayout-tools#12511](https://github.com/2AMLogic/klayout-tools/pull/12511)
(merge `8c1e680d`, 2027-01-01 16:46Z). The `v0.10.18` tag compares `behind`
that merge by 149 commits, so the release published 55 minutes later does not
contain it.

### `flow/check-route.sh` on the two outputs

Both exit 1, as they should on a design that is not the codec
(`new-first/check-route.json`, `new-rerun/check-route.json`):

- pass: `response`, `lef_rule_skips` (the four rules, none `not_accepted`),
  the five `artifact.*`, `worker_sizes`, `worker_digests`, `klt_pin`;
- fail: `sdf_macro_liberty` and `sdf_sram_arcs` (no SRAM in the stand-in),
  `netlist_is_committed` and `worker_inputs` (not the codec's netlist or
  request).

## How it was run

From a scratch directory per script revision, laid out as the job's source
root (`flow/place-and-route.json`, `flow/netlist-pnr/jpeg_codec_top_pnr.v`,
`flow/macros/`, `flow/pdk.env`, `flow/route-klt.version`,
`flow/read-route-klt.sh`, `flow/route-job.sh`), with `PDK_ROOT=~/.ciel` and a
`klt` on `PATH` that is `uvx --from klayout-tools==0.10.18 klt`:

```sh
bash flow/route-job.sh                               # old-9f2bf23/, then new-first/
bash flow/route-job.sh --check records/report.json   # new-rerun/, in a fresh build/ and flow/.klt/
```

`records/report.json` is a copy of the `new-first` run's
`build/pnr/place-and-route.json`. The stand-in request is
`flow/smoke/place-and-route.json` with `hdl_toplevel` and `netlist` renamed
and `threads: 2`, `post_route_spef: true`, `post_route_sdf: true` added. Its
netlist is `klt synthesize flow/smoke/synthesize.json` on the same pin with
the module renamed.

## Files

- `standin/` — the request and netlist all three runs used.
- `*/job.log`, `*/environment.txt` — the job's own log and the versions and
  input hashes it recorded.
- `old-9f2bf23/place-and-route.json`, `new-first/place-and-route.json` — the
  responses. `new-rerun/place-and-route.check.json` — klt's comparison, with
  the fresh report under `fresh`.
- `new-*/artifacts.sha256`, `new-*/check-route.json` — as above.

Host paths were rewritten after the runs (`<standin>` for the scratch source
root, `~` for the home directory), so the SHA-256 that
`new-rerun/environment.txt` records for `records/report.json` is of the file
before rewriting. The routed files themselves are not kept.
