# Work Log Archive — 2026-10

Sections moved byte-for-byte from [WORK_LOG.md](../WORK_LOG.md) by `loom-daemon work-docs archive`.

### 2026-10-24

- **PR #28**: fix: point run_tb.py golden-model path at verification/golden
- **Issue #27** (closed): Fix stale golden-model path in run_tb.py: REFERENCE points at a directory that does not exist
- **PR #9**: ci: add lint and klt signoff workflows with a committed T1 manifest
- **Issue #7** (closed): Repo hygiene: CI plus a graded klt signoff manifest (T1 item 10)

### 2026-10-23

- **PR #24**: chore: remove no-op package.json scripts that always exit 0
- **Issue #21** (closed): Remove no-op package.json check scripts that always exit 0
- **PR #20**: feat: add integer golden JPEG encoder with libjpeg-turbo cross-check
- **Issue #18** (closed): Commit the integer JPEG golden model with scripted libjpeg-turbo cross-checks (spec §11)

### 2026-10-21

- **PR #15**: Bump Repo Skills 0.24.3 -> 0.24.7

### 2026-10-18

- **PR #13**: fix(flow): make smoke-flow DRC clean via PDN cut and tapcell changes
- **Issue #5** (closed): Pin the gf180mcu PDK and commit a smoke RTL-to-GDS flow run
### 2026-10-17

- **PR #11**: docs(spec): ratify the codec target spec and decision records
- **PR #10**: feat(flow): pin gf180mcuD PDK and add smoke synth-to-STA flow
- **PR #8**: feat(verification): vendor polysynth cocotb runner with smoke bench and reuse lock
- **PR #2**: chore(loom): commit the Loom merge-driver .gitattributes
- **PR #1**: chore(loom): Install Loom 0.19.1180
- **Issue #6** (closed): Port of gf180-polysynth's cocotb runner and pinned-simulator harness (adopt-or-record)
- **Issue #3** (closed): Draft and ratify the target spec
