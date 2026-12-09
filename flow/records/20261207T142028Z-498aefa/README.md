# Place-and-route record: the committed request stops at `link_design`

`flow/place-and-route.json` as committed at `498aefa`, run from the
repository root the way `flow/README.md`'s cold start says (`uvx --from
klayout-tools==0.9.2 klt place-and-route flow/place-and-route.json --format
json`). Exit status 1 in the `floorplan` stage. klt wrote its failure
envelope to stderr and nothing to stdout, so `place-and-route.json` here is a
copy of `place-and-route.stderr`.

| File | What it is |
|---|---|
| `place-and-route.json`, `place-and-route.stderr` | klt's error envelope |
| `floorplan-stage.stdout.log` | OpenROAD's own output for the stage |
| `pnr_jpeg_codec_top_floorplan.tcl` | the stage script klt generated |
| `versions.txt` | tool, PDK, commit and netlist hashes |

## What the stage did

The pinned macro abstract loads (`created 1 library cells`), the committed
netlist is read, and `link_design` fails:

```
[ERROR ORD-2013] instance u_m0/u_macro LEF master gf180_sram_256x32 not found.
```

The netlist instantiates the macro as `gf180_sram_256x32`; the LEF declared
for that instance is `MACRO sram_256x32`, and klt 0.9.2 binds a netlist module
to a LEF master by name only. The envelope's own advice (`"cell":
"gf180_sram_256x32"`) is rejected by the same request validation. Detail and
the decision this needs: `flow/README.md`, "Status: item 2 is NOT met".

Not item-2 evidence: no DEF, routed netlist or GDS was produced.
