# 0016: a loaded AC Huffman table must contain EOB

- **Status**: proposed
- **Date**: 2026-12-29
- **Decided by**: builder agent, from issue #429 (pending human ratification)

## Context

Spec §6 requires EOB (`0x00`) whenever a block ends in zero coefficients, but
its loader rules (and record 0005 §3, "Table acceptance") did not require a
loaded AC table to contain it. Such a table passed commit. With it,
`jc_huff` emits a zero-length symbol where EOB belongs: the scan is invalid,
and when that transfer is the frame's last one and the packer happens to be
byte-aligned, `jc_bitpack` can produce neither a byte nor the scan-last
flag, so the frame never ends. There is no abort command (record 0005 §3);
only reset recovers.

## Decision

This adds one rule to the loader rules of spec §6 and record 0005 §3:

- An AC table (AC0 or AC1) is rejected at commit unless `0x00` is among the
  symbols counted by its `BITS[1..16]`. Bytes of the `HUFFVAL` window past
  that count are not part of the table. A table with no symbols is therefore
  rejected too.
- Rejection follows the existing protocol: `BAD_HUFFMAN` (3), the table stays
  invalid, other tables keep their state, no rollback. A start in a mode that
  needs the table (grey: AC0; colour: AC0 and AC1) raises `TABLE_INVALID` (6)
  and emits nothing. QOI is unaffected.

No port, address or error code changes. Nothing else about the accepted
alphabet changes: a sparse table with EOB is still accepted, and coverage of
other symbols an image may need is still not checked.

## Alternatives considered

- **Refuse at start instead of at commit.** Needs a per-table flag carried to
  `jc_cfg_regs` and a second meaning for an error code; the loader already
  sees every counted symbol.
- **Terminate the frame in `jc_bitpack`.** Flagging end-of-file, or adding a
  byte, cannot supply the missing code: the file would look complete and be
  wrong.

## Consequences

- An AC table that omits EOB was previously accepted, and could encode an
  image whose every block has a non-zero position 63. It is now refused.
- `jc_table_load` gains one register. The item-1 netlist and attestation are
  regenerated with this change (record 0009).
- Test fixtures in `test_config_header.py` that used AC tables without EOB
  now include it; `test_top_smoke.py` carries the issue #429 regression.
