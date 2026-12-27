# Layout

The [vendored SRAM views](../flow/macros/gf180-sram/) include the LEF used
for placement, the GDS used for stream-out and five Liberty timing views.
They live under `flow/` so the batch route can upload them. The previous
`layout/macros/gf180-sram/` path links to the same files. Their SHA-256
hashes are in [the reuse lock](../reuse.lock.json).

T1 item 2 is unmet. The codec still needs a committed routed GDS.
[Route request and run history](../flow/README.md)
