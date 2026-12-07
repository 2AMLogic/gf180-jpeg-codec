# layout

Physical views and layout evidence, klayout-tools driven.

- `macros/gf180-sram/` - the vendored `gf180-sram` 256 x 32 1RW macro views
  this block places (decision record 0004): `sram_256x32.lef` (the abstract
  `klt place-and-route` reads) and `sram_256x32.gds` (the stream-out merge
  input). Pinned by sha256 in `reuse.lock.json`; never edited here. The
  request that places them is `flow/place-and-route.json` (see
  `flow/README.md`).

No routed GDS of this block is committed yet: T1 item 2 is unmet, and
`flow/README.md` records why.
