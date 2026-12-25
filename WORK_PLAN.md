# Work Plan

Backlog snapshot from current GitHub label state, maintained by the Guide role.
Direction lives in the hand-written roadmap: `ROADMAP.md`.

The body below is a snapshot of GitHub label state as of the last merged docs-maintenance PR — it may lag live labels until the next one merges. The `_Generated:` stamp at the top of the generated region dates the snapshot; `git log -1 -- WORK_PLAN.md` finds the merge that wrote it.

<!-- Maintained automatically by the Guide triage agent. Manual edits are fine but may be overwritten. -->

<!-- guide:plan-body:start -->
_Generated: 2026-12-25T04:15:48Z (snapshot; compare against live labels)_
## Operator Attention: Merge-Risk-Hold Pileup

Judge-approved PRs under a hold (`loom:blocked` or `loom:operator`) — a human merge decision, or the prerequisite shown, is missing.

_None._

## Very Important

`loom:very-important` (one counts per workspace); every stage takes these first.

- **#31**: T1 item 2 (layout): place-and-route the encoder with the three SRAM macros to a committed routed GDS

## Important

`loom:important`; taken before unlabelled work.

- **#4**: Track the gap to T1 (klayout-tools design-evidence-tiers.md)
- **#382**: Re-run the 180-case golden suite on the current synthesized netlist before it is routed

## Ready

Human-approved issues (`loom:issue`) ready for implementation — excluding held (`loom:blocked`/`loom:operator`/`loom:frozen`), `loom:building`, and issues with an open linked PR (native admission `OPEN_PR`; listed under Issues with Open PRs).

- **#382**: Re-run the 180-case golden suite on the current synthesized netlist before it is routed
- **#383**: Add byte-exact golden cases for odd_100x60 and for stalled input and output ports

## Issues with Open PRs (Not Dispatchable)

`loom:issue` issues an open linked PR already holds — native admission would refuse them (`OPEN_PR`); listed with the PR and its stage, not counted above.

_None._

## In Progress

Issues currently being built (`loom:building`).

- **#380**: Retire the one-off option-C SRAM size-estimate runner (synthesize-optc.sh, sram_stdcell.v); keep its record

## PRs Awaiting Review

PRs waiting on Judge (`loom:review-requested`).

_None._

## Approved (Awaiting Merge)

PRs that passed review (`loom:pr`); unmarked PRs are queued for Champion auto-merge, PRs marked `*(held …)*` are not (the hold decides).

- **#384**: chore(flow): retire the option-C SRAM size-estimate runner — closes #380

## Proposed

Issues carrying `loom:curated`.

- **#4**: Track the gap to T1 (klayout-tools design-evidence-tiers.md) *(curated)*
- **#31**: T1 item 2 (layout): place-and-route the encoder with the three SRAM macros to a committed routed GDS *(curated)*
- **#165**: Verify full synthesis reproduces the committed netlist on a provisioned worker *(curated)* *(held)*
- **#354**: Vendor the gf180-sram Liberty and declare macros[].lib: the post-route SPEF/SDF currently time nothing through the three memories *(curated)* *(held)*
- **#382**: Re-run the 180-case golden suite on the current synthesized netlist before it is routed *(curated)*
- **#383**: Add byte-exact golden cases for odd_100x60 and for stalled input and output ports *(curated)*

## Proposed (Architect / Hermit)

- **#377**: Stop committing the 8.5 MB derived P&R netlist; generate it with bind-sram.sh before place-and-route *(hermit)* *(held)*

## Epics

_None._

## Backlog Balance

| Bucket | Count |
|------|-------|
| Operator merge-risk holds | 0 |
| Very important | 1 |
| Important | 2 |
| Ready (`loom:issue`, net of holds/building/open-linked-PRs) | 2 |
| In Progress (`loom:building`) | 1 |
| Held, no other bucket | 8 |
| PRs awaiting review | 0 |
| Approved PRs awaiting merge | 1 |
| Curated | 6 |
| Architect / Hermit proposals | 1 |
| Active epics | 0 |
<!-- guide:plan-body:end -->
