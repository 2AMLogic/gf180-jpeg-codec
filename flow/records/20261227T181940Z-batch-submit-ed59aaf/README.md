# Codec route submission, 2026-12-27

Submission stopped before a job launched. The request passed klt's local
batch input checks. This Codex container lacked the `batch-runner-submit`
profile required for upload.

| Input or measurement | Value |
|---|---|
| Starting revision | `ed59aaf38e1f751e18e6674072c2965f75f5dd2a` plus this change to the request and macro paths |
| Request SHA-256 | `13b2fd097b90d54ce70bc316d2fbf323a20e1c5d3a70c186feefdbef5068ff04` |
| Bound netlist SHA-256 | `29816b8200a4361eac9e0cd65cf607bbf6a473e0d8b76366e63a744a1c89e64d` |
| Client / local PDK | klayout-tools 0.10.13, gf180mcuD from `flow/pdk.env` |
| Requested work | Full route, 2 OpenROAD threads, 7,200 s job limit, 600 s capacity wait |
| Client submission attempt ID | `klt-par-c6935a00be1a` |
| Start / client wall time / exit | 18:19:40 UTC / 9.817 s / 1 |
| Fleet job / route wall time | No launch or submission manifest. No route time measured. |

With the request at `ed59aaf`, the same client rejected the SRAM LEF with
`batch_input_outside_tree`. With the macro files under `flow/macros/`,
the client built the input archive and reached the S3 copy. The following
invocation used the fleet provision script and AWS CLI 1.46.3:

```sh
. flow/pdk.env
uvx --from klayout-tools==0.10.13 klt place-and-route flow/place-and-route.json \
  --backend batch --wait-for-capacity 600 --submit-only --format json
```

klt returned `batch_launch_credentials` because the configured AWS profile
was missing. Run the [cold start](../../README.md#cold-start) on a host
runtime provisioned for batch submission. The routed artifacts, PDN result,
SRAM timing arcs and full rerun remain outstanding on #31. The 0.9.2 grader
reproduced the committed codec signoff record byte-for-byte, with item 2
`unmet` / `no_evidence`.
