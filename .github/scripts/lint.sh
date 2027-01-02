#!/usr/bin/env bash
# The lint the CI `lint` job runs. Runnable locally, identically:
#
#   bash .github/scripts/lint.sh
#
# Needs python3 and a host C compiler ($CC, default cc) for the QOI check.
# The RTL leg uses verilator (skipped with a message when absent).
# Needs no PDK and no klt: step 9 drives the flow wrappers with a
# stub KLT (plus jq; skipped with a message when absent) and fabricates the
# one SOURCES file flow/pdk.env insists on, in a scratch PDK_ROOT, running
# the wrappers in a scratch copy of flow/ so they write nothing into this
# checkout.
#
# The PDK-free legs of 2AMLogic/gf180-polysynth's .github/scripts/lint.sh
# (read at 010efac); its block-specific legs are not carried over.
set -uo pipefail
cd "$(dirname "$0")/../.."

fail=0
step() { echo; echo "=== $*"; }
bad()  { echo "FAIL: $*" >&2; fail=1; }

step "1. Python sources compile"
py_n=0
while IFS= read -r -d '' f; do
  py_n=$((py_n + 1))
  python3 -m py_compile "$f" || bad "python compile: $f"
done < <(git ls-files -z '*.py')
[ "$py_n" -eq 0 ] && echo "skipped: no tracked *.py"

step "2. Every JSON document is well-formed"
while IFS= read -r -d '' f; do
  python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$f" \
    || bad "malformed JSON: $f"
done < <(git ls-files -z '*.json')

step "3. Shell scripts parse"
while IFS= read -r -d '' f; do
  bash -n "$f" || bad "shell syntax: $f"
done < <(git ls-files -z '*.sh')

step "4. RTL is Verilator -Wall lint-clean"
rtl=()
while IFS= read -r -d '' f; do rtl+=("$f"); done < <(git ls-files -z 'rtl/*.v' 'rtl/*.sv')
if [ "${#rtl[@]}" -eq 0 ]; then
  echo "skipped: no RTL under rtl/ yet"
elif ! command -v verilator > /dev/null; then
  echo "skipped: no verilator on PATH"
else
  verilator --lint-only -Wall -Wno-MULTITOP -Irtl "${rtl[@]}" || bad "verilator lint"
fi

step "5. Reference images regenerate to the committed SHA256SUMS"
python3 verification/images/gen_images.py --check || bad "reference image hashes"

step "6. No absolute host paths leaked into committed sources"
# The prototype this repo came from had host-bound absolute paths in three
# scripts; this is the check that stops them coming back.
#
# The pattern deliberately requires a character class after the prefix rather
# than matching the bare prefix: a bare-prefix pattern matches THIS FILE,
# since the pattern and the failure message both contain the prefix
# literally. A real leak is always a prefix followed by a user name.
#
# `.loom/`, `.claude/` and `.agents/` are vendored third-party agent tooling, not sources
# of this block: their docs and example configs legitimately show host paths,
# and we do not edit them. Excluding them keeps this check pointed at what it
# is for. If the exclusion ever hides a real leak, it will be in a file we did
# not write, and `git ls-files` still lists it.
if git ls-files \
   | grep -vE '^\.(loom|claude|agents)/' \
   | xargs grep -lIE '/Users/[a-z]|/home/[a-z]+/dev' 2>/dev/null | grep . ; then
  bad "the files above contain an absolute host path"
fi

step "7. spec/README.md indexes every tracked decision record"
# Filename-keyed, both directions: two records share 0001 and two share
# 0005, so record numbers cannot key the match, and the `codec.md` row
# (which links `(codec.md)`, not into decision-records/) is excluded by the
# `decision-records/` anchor. The reverse loop strips a trailing `#anchor`
# and then any link title (anchor first: a title may itself contain `#`)
# before the tracked-file check, so an anchored or titled prose link is not
# a false "not tracked" — while index rows must still be bare paths. A row
# whose path strips to empty (an anchor-only link, a bare-directory row, or
# leading whitespace) names no file at all, and the empty path is itself a
# failure rather than a pass: `git ls-files --error-unmatch` would otherwise
# be satisfied by the bare-directory pathspec. Both
# loops are fed by process substitution,
# never a pipe: `bad()` sets `fail` in the parent shell, and under
# `set -uo pipefail` without `lastpipe` a piped `while` loop would print
# FAIL lines from a subshell and still exit 0.
idx=spec/README.md
rec_n=0
while IFS= read -r -d '' f; do
  rec_n=$((rec_n + 1))
  grep -qF "(decision-records/$(basename "$f"))" "$idx" \
    || bad "no index row in $idx for record: $f"
done < <(git ls-files -z 'spec/decision-records/*.md')
[ "$rec_n" -eq 0 ] && echo "skipped: no tracked records under spec/decision-records/"
while IFS= read -r target; do
  if [ -z "$target" ]; then
    bad "index row names no decision-record file (empty path after anchor/title/whitespace strips)"
    continue
  fi
  git ls-files --error-unmatch -- "spec/decision-records/$target" > /dev/null 2>&1 \
    || bad "index row links a file that is not tracked: spec/decision-records/$target"
done < <(grep -oE '\(decision-records/[^)]*\)' "$idx" \
         | sed -e 's#^(decision-records/##' -e 's#)$##' \
              -e 's/#.*$//' -e 's/[[:space:]].*$//')

step "8. run_tb.py contract test (no cocotb or simulator needed)"
# The runner is the verdict gate for every cocotb bench; this pins its
# exit-code contract and executed-test counting without cocotb installed.
python3 verification/common/test_run_tb.py || bad "run_tb.py contract test"

echo "Checking post-route STA evidence validation"
python3 flow/test_sta_postroute_estimate.py || bad "post-route STA evidence checks"

step "9. Flow watchdog and tool pins (stub-driven, PDK-free; issues #31, #156, #405, #403)"
# Every "$KLT" call in the flow wrappers is bounded by flow/klt-watchdog.sh.
# Driven here with a stub klt that records its pids and hangs (or exits) on
# command, so no engine, no PDK and no klt install is involved. pdk.env
# still refuses to source without a SOURCES file under PDK_ROOT, so the
# harness fabricates one carrying the pin read from flow/pdk.env (never a
# hardcoded revision). Each wrapper run is capped by an outer `timeout 60`
# and its rc plus a caller-survived sentinel land in the run's .out file:
# if the watchdog ever signalled its caller's own process group, the
# sentinel subshell would die before echoing, and if the watchdog failed to
# bound a hang the outer timeout fires (60 s, distinguishable by the missing
# "klt-watchdog: timed out" line the real expiry prints). The wrappers all
# run from a disposable copy of flow/ (issue #403), so nothing they write --
# the netlist synthesize.sh clears, watchdog diagnostics, smoke records, the
# STA scratch request -- can land in this checkout.
if ! command -v jq > /dev/null 2>&1; then
  echo "skipped: no jq on PATH (needed to drive flow/sta-preroute.sh)"
else
  # The disposable copy: every tracked file under flow/ as its working-tree
  # version (so a local wrapper edit is what gets tested), minus
  # flow/records/, which the STA replays below read from this checkout. Each
  # wrapper cds to itself, so everything it keeps relative stays in the copy
  # and goes out with the scratch directory. The copy is committed in a
  # throwaway repository of its own because the wrappers ask git for their
  # HEAD fallback, their version banners and the root they strip from paths.
  #
  # Prints the scratch directory, or fails without printing one: nothing may
  # run without it, since `git -C ""` means the caller's own repository. Only
  # the file listing runs in the caller's Git context; a hook's GIT_INDEX_FILE
  # or GIT_DIR would otherwise redirect the writes back into the checkout.
  # Nor may the developer's own Git setup reach a disposable repository: a
  # global hook can reject its commit, a global ignore can drop a file.
  scratch_git_isolate() {
    unset $(git rev-parse --local-env-vars)
    export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  }
  scratch_git_init() {  # no template and no hooks, whatever Git's version
    git init -q --template= "$1" && git -C "$1" config core.hooksPath /dev/null
  }
  scratch_flow_copy() (  # run from the root of the source checkout
    d=$(mktemp -d "${TMPDIR:-/tmp}/lint-flow.XXXXXX") && [ -n "$d" ] || exit 1
    trap 'rm -rf "$d"' EXIT
    git ls-files -z -- flow ':!:flow/records' > "$d/files" || exit 1
    scratch_git_isolate
    scratch_git_init "$d" || exit 1
    while IFS= read -r -d '' f; do
      mkdir -p "$d/$(dirname "$f")" && cp "$f" "$d/$f" || exit 1
    done < "$d/files"
    git -C "$d" add -f -- flow \
      && git -C "$d" -c user.name=lint -c user.email=lint@localhost \
        -c commit.gpgsign=false commit -q -m "flow copy" \
      || exit 1
    trap - EXIT
    printf '%s\n' "$d"
  )

  # A subshell, so the Git environment dropped below is back for later steps.
  (
  wd=$(scratch_flow_copy) && [ -n "$wd" ] \
    || { bad "flow copy: could not set it up; step 9 not run"; exit 1; }
  wd_cleanup() {
    if [ -f "$wd/all-pids" ]; then
      while read -r p; do kill -KILL "$p" 2> /dev/null; done < "$wd/all-pids"
    fi
    rm -rf "$wd"
  }
  trap wd_cleanup EXIT
  # Every git call and wrapper run from here on is aimed at the copy.
  scratch_git_isolate
  mkdir -p "$wd/bin" "$wd/pdk/gf180mcuD" "$wd/rec"
  fl="$wd/flow"

  # Setup must leave the caller's HEAD and index alone, both when the scratch
  # directory cannot be allocated and under a hook's Git environment. Checked
  # against a stand-in caller with staged and unstaged edits. The second setup
  # also faces a global config whose hook rejects every commit message.
  mkdir -p "$wd/hooks" && printf '#!/bin/sh\nexit 1\n' > "$wd/hooks/commit-msg" \
    && chmod +x "$wd/hooks/commit-msg" \
    && git config -f "$wd/hostile.gitconfig" core.hooksPath "$wd/hooks" \
    || bad "flow copy isolation: could not build the rejecting hook"
  src="$wd/caller"
  scratch_git_init "$src" && mkdir -p "$src/flow/records" \
    && echo committed > "$src/flow/wrapper" \
    && echo committed > "$src/flow/records/evidence" \
    && echo committed > "$src/other" \
    && git -C "$src" add -A \
    && git -C "$src" -c user.name=lint -c user.email=lint@localhost \
      -c commit.gpgsign=false commit -q -m caller \
    && echo staged > "$src/other" && git -C "$src" add other \
    && echo unstaged > "$src/flow/wrapper" \
    || bad "flow copy isolation: could not build the stand-in caller"
  src_state() { git -C "$src" rev-parse HEAD; git -C "$src" ls-files -s; }
  src_before=$(src_state)
  (cd "$src" && TMPDIR="$wd/absent" scratch_flow_copy) > /dev/null 2>&1 \
    && bad "flow copy isolation: succeeded without a scratch directory"
  [ "$(src_state)" = "$src_before" ] \
    || bad "flow copy isolation: a failed allocation changed the caller's HEAD or index"
  copy=$(cd "$src" && TMPDIR="$wd" GIT_DIR="$src/.git" \
      GIT_INDEX_FILE="$src/.git/index" \
      GIT_CONFIG_GLOBAL="$wd/hostile.gitconfig" scratch_flow_copy) \
    || bad "flow copy isolation: setup failed under a hook's Git environment or config"
  [ "$(src_state)" = "$src_before" ] \
    || bad "flow copy isolation: a hook's Git environment changed the caller's HEAD or index"
  [ "$(cat "$copy/flow/wrapper" 2> /dev/null)" = unstaged ] \
    || bad "flow copy isolation: the copy is missing the working-tree wrapper"

  printf 'open_pdks %s\n' "$(sed -n 's/^export OPEN_PDKS_REV=//p' flow/pdk.env)" \
    > "$wd/pdk/gf180mcuD/SOURCES"

  # The batch job only forwards the CLI's --pdk to the worker. The parent's
  # PDK environment alone cannot pin the worker's GF180 variant.
  cat > "$wd/bin/uvx" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$@"
STUB
  chmod +x "$wd/bin/uvx"
  PATH="$wd/bin:$PATH" PDK_ROOT="$wd/pdk" PDK=gf180mcuA \
    "$fl/route-batch.sh" "route inputs/place-and-route.json" \
    --submit-only --format json > "$wd/route-args" || bad "batch route invocation"
  diff -u <(printf '%s\n' --from klayout-tools==0.10.18 klt place-and-route \
      "route inputs/place-and-route.json" --submit-only --format json \
      --backend batch --pdk gf180mcuD) "$wd/route-args" \
    || bad "batch route must pass the pinned client and explicit GF180 variant"

  for pin in 'pin="0.10.18"' 0.10..18 '' absent; do
    if [ "$pin" = absent ]; then rm -f "$fl/route-klt.version"
    else printf '%s\n' "$pin" > "$fl/route-klt.version"; fi
    rm -f "$wd/route-args"
    rc=0
    PATH="$wd/bin:$PATH" PDK_ROOT="$wd/pdk" "$fl/route-batch.sh" route inputs/place-and-route.json \
      --submit-only --format json > "$wd/route-args" 2> "$wd/route-err" || rc=$?
    { [ "$rc" = 2 ] && [ ! -s "$wd/route-args" ] \
        && grep -qF "missing or invalid klt pin in $fl/route-klt.version" "$wd/route-err"; } \
      || bad "batch route must refuse pin '$pin' before the client runs"
  done
  printf '0.99.0\n' > "$fl/route-klt.version"
  rm -f "$wd/route-args"
  PATH="$wd/bin:$PATH" PDK_ROOT="$wd/pdk" "$fl/route-batch.sh" route inputs/place-and-route.json \
    --submit-only --format json > "$wd/route-args" 2> "$wd/route-err" \
    || bad "batch route invocation"
  grep -A1 -x -- '--from' "$wd/route-args" | grep -qx 'klayout-tools==0.99.0' \
    || bad "batch route must run the client flow/route-klt.version names"
  cp flow/route-klt.version "$fl/route-klt.version"

  cat > "$wd/bin/stub" <<'STUB'
#!/usr/bin/env bash
# Test double for klt (lint step 9, issue #156). Mode via STUB_MODE:
#   hang       always hang (default): spawn a sleeping child and wait on it
#   synthesize hang only when $1 is synthesize (smoke's later stages run on)
#   smoke-pass, smoke-fail
#              write a smoke netlist or exit 7; P&R reads the requested input
#   negctl     hang only when the request's hdl_toplevel is jpeg_codec_top
#              (sta-preroute's negative control)
#   negctl-fail
#              write $STUB_NEGCTL_ENVELOPE to stderr and exit 1, only when
#              the request's hdl_toplevel is jpeg_codec_top; every other
#              child exits 0 (issue #274's engine-failure envelope replays)
#   sta-replay print the saved response for the requested module
#   pass       exit 0 immediately, creating the request's outputs.dir with a
#              report.json and a .ys so synthesize.sh's post-processing runs
#   fail       exit 7 immediately (the watchdog must not mask a real status)
# `--version` answers like the real tool, `klt <STUB_KLT_VERSION>`: the harness
# defaults it to the pin the committed report records, so a stub run passes
# synthesize.sh's klt version guard exactly as a pinned klt would (issue #405);
# STUB_KLT_VERSION_FAIL=1 makes the probe fail instead.
# Leader and child pids are appended to KLT_STUB_PIDFILE for the
# no-surviving-descendant assertions.
set -u
case "${1:-}" in --version)
  if [ "${STUB_KLT_VERSION_FAIL:-}" = 1 ]; then
    echo "stub version failure" >&2
    exit 1
  fi
  echo "klt ${STUB_KLT_VERSION:?}"
  exit 0 ;;
esac
mode="${STUB_MODE:-hang}"
if [[ "$mode" == smoke-* ]]; then
  set -e
  case "$1" in
    synthesize)
      [ "$mode" = smoke-pass ] || exit 7
      dir=$(jq -er '.outputs.dir // ".klt/synthesize/run-stub"' "$2")
      dir="$(dirname "$2")/$dir"
      mkdir -p "$dir"
      echo '// current smoke netlist' > "$dir/smoke_counter_synth.v"
      ;;
    place-and-route)
      netlist=$(jq -er '.netlist' "$2")
      netlist="$(dirname "$2")/$netlist"
      if [ ! -f "$netlist" ]; then
        echo 'missing smoke netlist' >&2
        exit 1
      fi
      cat "$netlist" >&2
      ;;
  esac
  echo '{}'
  exit 0
fi
if [ "$mode" = pass ]; then
  d=$(jq -r '.outputs.dir // empty' "${2:-}" 2> /dev/null)
  if [ -n "$d" ]; then
    mkdir -p "$d"
    printf '{}\n' > "$d/report.json"
    : > "$d/stub.ys"
  fi
  exit 0
fi
if [ "$mode" = fail ]; then
  echo "stub deliberate failure"
  echo "stub deliberate failure" >&2
  exit 7
fi
if [ "$mode" = synthesize ] && [ "${1:-}" != synthesize ]; then exit 0; fi
if [ "$mode" = sta-replay ]; then
  top=$(jq -er '.hdl_toplevel' "$2") || exit 1
  exec cat "${STUB_STA_RESPONSES:?}/$top.json"
fi
if [ "$mode" = negctl-fail ]; then
  f="${2:-}"
  if [ -f "$f" ] && grep -q '"hdl_toplevel": "jpeg_codec_top"' "$f"; then
    cat "${STUB_NEGCTL_ENVELOPE:?}" >&2
    exit 1
  fi
  exit 0
fi
if [ "$mode" = negctl ]; then
  f="${2:-}"
  if [ ! -f "$f" ] || ! grep -q '"hdl_toplevel": "jpeg_codec_top"' "$f"; then
    exit 0
  fi
fi
sleep 3000 &
printf '%s %s\n' "$$" "$!" >> "${KLT_STUB_PIDFILE:?}"
wait "$!"
STUB
  chmod +x "$wd/bin/stub"

  wd_run() {  # wd_run <mode> <out-base> <wrapper...>  (outer cap 60 s)
    local mode="$1" base="$2"
    shift 2
    : > "$wd/last-pids"
    (
      env PDK_ROOT="$wd/pdk" KLT_TIMEOUT=2 KLT="$wd/bin/stub" \
          STUB_MODE="$mode" KLT_STUB_PIDFILE="$wd/last-pids" \
          timeout 60 "$@"
      echo "caller-survived rc=$?"
    ) > "$base.out" 2> "$base.err"
    cat "$wd/last-pids" >> "$wd/all-pids" 2> /dev/null
  }

  wd_no_survivors() {  # wd_no_survivors <label>
    local label="$1" child i
    child=$(tail -n 1 "$wd/last-pids" 2> /dev/null | awk '{print $2}')
    if [ -z "$child" ]; then
      bad "$label: stub recorded no child pid to check"
      return
    fi
    for i in 1 2 3 4 5 6; do
      kill -0 "$child" 2> /dev/null || break
      sleep 0.5
    done
    if kill -0 "$child" 2> /dev/null; then
      bad "$label: stub child $child survived the watchdog kill"
      kill -KILL "$child" 2> /dev/null
    fi
  }

  # synthesize.sh does `rm -rf netlist` before its klt call, so the cases
  # that must find netlist/ in place compare it against this snapshot of the
  # copy. They all run before the regeneration cases at the end of this step.
  cp -r "$fl/netlist" "$wd/netlist-backup"

  # klt version guard (issue #405): synthesize.sh regenerates netlist/ only
  # under the klt that produced the committed report. These cases run while
  # the baseline is still in place, so "intact" is checked against the
  # snapshot and against the copy's git. The stub's version defaults to the
  # pin read from the report (never hardcoded here either), so every stub run
  # below that does not override it is the matching-version case.
  STUB_KLT_VERSION=$(jq -er '.provenance.klt_version' "$fl/netlist/report.json") \
    || bad "version guard: flow/netlist/report.json records no provenance.klt_version"
  export STUB_KLT_VERSION
  other_klt=0.10.14.dev890+g7f510ae0cc2a
  wd_intact() {  # wd_intact <label>: netlist/ still equals its snapshot, and git agrees
    diff -r "$wd/netlist-backup" "$fl/netlist" > "$wd/intact.diff" 2>&1 \
      || bad "$1: flow/netlist/ was modified or deleted: $(head -n 3 "$wd/intact.diff")"
    [ -z "$(git -C "$wd" status --porcelain -- flow/netlist)" ] \
      || bad "$1: git sees flow/netlist/ changed: $(git -C "$wd" status --porcelain -- flow/netlist | head -n 3)"
  }

  # Mismatched version: refused with rc=2, both versions and the way to the
  # pinned release named, and nothing under netlist/ touched (the stub is in
  # pass mode, so had it been reached it would have rewritten netlist/).
  STUB_KLT_VERSION=$other_klt wd_run pass "$wd/verbad" bash "$fl/synthesize.sh"
  grep -qx 'caller-survived rc=2' "$wd/verbad.out" \
    || bad "version mismatch: expected refusal rc=2 (tail: $(tail -n 1 "$wd/verbad.out"))"
  grep -qF "klt '$other_klt'" "$wd/verbad.err" \
    || bad "version mismatch: refusal does not name the klt on hand"
  grep -qF "klt '$STUB_KLT_VERSION'" "$wd/verbad.err" \
    || bad "version mismatch: refusal does not name the pinned klt"
  grep -qF "klayout-tools==$STUB_KLT_VERSION" "$wd/verbad.err" \
    || bad "version mismatch: refusal does not say how to get the pinned klt"
  grep -q 'KLT_ALLOW_VERSION_MISMATCH=1' "$wd/verbad.err" \
    || bad "version mismatch: refusal does not name the override"
  wd_intact "version mismatch"

  # The pin is read from the report, not hardcoded in the wrapper: with the
  # report claiming another klt, the really-pinned stub is the one refused.
  jq --arg v "$other_klt" '.provenance.klt_version = $v' \
    "$wd/netlist-backup/report.json" > "$fl/netlist/report.json"
  wd_run pass "$wd/verpin" bash "$fl/synthesize.sh"
  cp "$wd/netlist-backup/report.json" "$fl/netlist/report.json"
  grep -qx 'caller-survived rc=2' "$wd/verpin.out" \
    || bad "version pin source: expected refusal rc=2 against a re-pinned report (tail: $(tail -n 1 "$wd/verpin.out"))"
  grep -qF "klt '$STUB_KLT_VERSION' is not the klt '$other_klt' that produced" "$wd/verpin.err" \
    || bad "version pin source: refusal does not name the report's version as the pin"
  wd_intact "version pin source"

  # A klt that does not answer --version is refused the same way.
  STUB_KLT_VERSION_FAIL=1 wd_run pass "$wd/verfail" bash "$fl/synthesize.sh"
  grep -qx 'caller-survived rc=2' "$wd/verfail.out" \
    || bad "version unreadable: expected refusal rc=2 (tail: $(tail -n 1 "$wd/verfail.out"))"
  grep -q 'did not report a version' "$wd/verfail.err" \
    || bad "version unreadable: refusal does not say the klt on hand is the problem"
  grep -qF "klt '$STUB_KLT_VERSION'" "$wd/verfail.err" \
    || bad "version unreadable: refusal does not name the pinned klt"
  wd_intact "version unreadable"

  # --check under a mismatched klt: klt's own status still propagates (the
  # stub exits 7), the warning names both versions, and nothing is written.
  STUB_KLT_VERSION=$other_klt wd_run fail "$wd/verchk" bash "$fl/synthesize.sh" --check
  grep -qx 'caller-survived rc=7' "$wd/verchk.out" \
    || bad "--check version mismatch: klt's exit status 7 not propagated (tail: $(tail -n 1 "$wd/verchk.out"))"
  grep -q '^synthesize.sh: warning: ' "$wd/verchk.err" \
    || bad "--check version mismatch: no warning on stderr"
  grep -qF "klt '$other_klt'" "$wd/verchk.err" \
    || bad "--check version mismatch: warning does not name the klt on hand"
  grep -qF "klt '$STUB_KLT_VERSION'" "$wd/verchk.err" \
    || bad "--check version mismatch: warning does not name the pinned klt"
  wd_intact "--check version mismatch"

  # --check hang: bounded despite no longer exec'ing; 124; diagnostics that
  # name the stub and its child; the caller (this lint) survived the kill.
  wd_run hang "$wd/chk" bash "$fl/synthesize.sh" --check
  grep -qx 'caller-survived rc=124' "$wd/chk.out" \
    || bad "--check hang: expected wrapper rc=124 with the caller alive (tail: $(tail -n 2 "$wd/chk.out"))"
  grep -q 'klt-watchdog: timed out after 2s' "$wd/chk.err" \
    || bad "--check hang: no watchdog expiry message on stderr"
  grep -q 'diagnostics in ' "$wd/chk.err" \
    || bad "--check hang: stderr does not name the diagnostic file"
  diag=$(ls "$fl/"klt-watchdog-check-*.diag.txt 2> /dev/null | head -n 1)
  if [ -z "$diag" ]; then
    bad "--check hang: no diagnostic file in flow/"
  else
    grep -q "$wd/bin/stub" "$diag" || bad "--check hang: diagnostic does not name the stub"
    grep -q "pid $(tail -n 1 "$wd/last-pids" | awk '{print $2}')" "$diag" \
      || bad "--check hang: diagnostic does not name the stub's child"
  fi
  wd_no_survivors "--check hang"
  rm -f "$fl/"klt-watchdog-check-*.diag.txt

  # --check propagates klt's own exit status unchanged (stub exits 7).
  wd_run fail "$wd/chkf" bash "$fl/synthesize.sh" --check
  grep -qx 'caller-survived rc=7' "$wd/chkf.out" \
    || bad "--check fail: exit status 7 not propagated (tail: $(tail -n 1 "$wd/chkf.out"))"

  # --check with "-" against a regular caller file: klt_bounded must
  # DUPLICATE the caller's descriptors, not reopen /dev/fd/N (a fresh open
  # applies O_TRUNC, resets the offset, drops O_APPEND, and the two "-"
  # streams would collide at offset 0). With both caller streams merged into
  # one file, the pre-wrapper line, the stub's stdout line, the stub's
  # stderr line and the post-wrapper status must all survive, in order.
  {
    echo "PRE-wrapper-line"
    env PDK_ROOT="$wd/pdk" KLT_TIMEOUT=2 KLT="$wd/bin/stub" \
        STUB_MODE=fail KLT_STUB_PIDFILE="$wd/last-pids" \
        timeout 60 bash "$fl/synthesize.sh" --check
    echo "POST-wrapper-line rc=$?"
  } > "$wd/redir.out" 2>&1
  tr '\n' '|' < "$wd/redir.out" \
    | grep -q 'PRE-wrapper-line|stub deliberate failure|stub deliberate failure|POST-wrapper-line rc=7|' \
    || bad "--check redir: '-' passthrough truncated, collided or reordered the caller's file (cat: $(cat "$wd/redir.out"))"

  smoke_record() { sed -n 's/^records in flow\/smoke\///p' "$1"; }

  # A warm checkout has both a legacy run-* netlist and a successful run
  # immediately before the failure. Neither may reach P&R after synthesis fails.
  legacy="$fl/smoke/.klt/synthesize/run-old"
  mkdir -p "$legacy"
  echo '// previous smoke netlist' > "$legacy/smoke_counter_synth.v"
  wd_run smoke-pass "$wd/smoke-pass" bash "$fl/smoke/run.sh"
  pass_rec=$(smoke_record "$wd/smoke-pass.out")
  grep -qx 'caller-survived rc=0' "$wd/smoke-pass.out" \
    || bad "smoke pass: expected wrapper rc=0"
  grep -qx '// current smoke netlist' "$fl/smoke/$pass_rec/place-and-route.stderr" \
    || bad "smoke pass: P&R did not read the synthesized netlist"

  wd_run smoke-fail "$wd/smoke-fail" bash "$fl/smoke/run.sh"
  fail_rec=$(smoke_record "$wd/smoke-fail.out")
  grep -qx 'caller-survived rc=1' "$wd/smoke-fail.out" \
    && grep -qx -- '--- synthesize FAILED (rc=7)' "$wd/smoke-fail.err" \
    || bad "smoke failure: expected wrapper rc=1 after synthesis rc=7"
  grep -qx 'missing smoke netlist' "$fl/smoke/$fail_rec/place-and-route.stderr" \
    || bad "smoke failure: P&R should report a missing input after synthesis fails"
  [ "$pass_rec" != "$fail_rec" ] || bad "smoke failure: reused the preceding record"

  # smoke/run.sh: only the synthesize stage hangs; the flow must record it
  # (rc=124) and carry on, exiting non-zero at the end.
  wd_run synthesize "$wd/smoke" bash "$fl/smoke/run.sh"
  grep -qx 'caller-survived rc=1' "$wd/smoke.out" \
    || bad "smoke hang: expected wrapper rc=1 (tail: $(tail -n 1 "$wd/smoke.out"))"
  grep -q -- '--- synthesize FAILED (rc=124)' "$wd/smoke.err" \
    || bad "smoke hang: synthesize stage not recorded as FAILED (rc=124)"
  smoke_rec=$(smoke_record "$wd/smoke.out")
  if [ -z "$smoke_rec" ]; then
    bad "smoke hang: could not locate the run's record directory"
  else
    for stage in synthesize place-and-route drc extract lvs sta; do
      [ -f "$fl/smoke/$smoke_rec/$stage.json" ] || bad "smoke hang: missing $stage report"
    done
    [ -f "$fl/smoke/$smoke_rec/synthesize.watchdog.diag.txt" ] \
      || bad "smoke hang: no synthesize.watchdog.diag.txt in the run's record directory"
  fi
  wd_no_survivors "smoke hang"

  # sta-preroute.sh negative control timed out: rc=124 must fail the run --
  # never masquerade as the expected ORD-2013 non-linkage.
  wd_run negctl "$wd/negctl" bash "$fl/sta-preroute.sh" --out "$wd/rec"
  grep -qx 'caller-survived rc=1' "$wd/negctl.out" \
    || bad "sta-preroute timeout: expected wrapper rc=1 (tail: $(tail -n 1 "$wd/negctl.out"))"
  grep -q '(expected: ORD-2013' "$wd/negctl.err" \
    && bad "sta-preroute timeout: negative control reported the expected-failure line for a timed-out run"
  grep -q 'hit the watchdog bound (rc=124)' "$wd/negctl.err" \
    || bad "sta-preroute timeout: no watchdog-bound failure message on stderr"
  [ -f "$wd/rec/negative-control-jpeg_codec_top.watchdog.diag.txt" ] \
    || bad "sta-preroute timeout: no watchdog diagnostic in the --out record"
  wd_no_survivors "sta-preroute timeout"

  # sta-preroute.sh negative control, issue #274: only the recorded ORD-2013
  # missing-master failure may satisfy the control. Each module child succeeds
  # and the chip top exits 1 with the selected envelope on stderr.
  export STUB_NEGCTL_ENVELOPE
  records="$(pwd)/flow/records/20261118T170201Z-55a500a"
  STUB_NEGCTL_ENVELOPE="$records/negative-control-jpeg_codec_top.stderr"
  wd_run negctl-fail "$wd/nc-ord" bash "$fl/sta-preroute.sh" --out "$wd/rec-ord"
  grep -qx 'caller-survived rc=0' "$wd/nc-ord.out" \
    || bad "sta-preroute ORD-2013 replay: expected wrapper rc=0 (tail: $(tail -n 1 "$wd/nc-ord.out"))"
  grep -q '(expected: ORD-2013' "$wd/nc-ord.out" \
    || bad "sta-preroute ORD-2013 replay: no expected-failure line from the wrapper"
  grep -q 'ORD-2013' "$wd/rec-ord/negative-control-jpeg_codec_top.stderr" \
    || bad "sta-preroute ORD-2013 replay: envelope not saved to the --out record"

  # Change just the master in the OpenROAD error. The original name still
  # appears in klt's advice later in the same message.
  jq '.error.message |= sub("LEF master gf180_sram_256x32 "; "LEF master gf180_sram_256x32_alt ")' \
    "$STUB_NEGCTL_ENVELOPE" > "$wd/near-match.stderr" || bad "could not build near-match envelope"
  jq '.error.message = ["ORD-2013", "gf180_sram_256x32"]' \
    "$STUB_NEGCTL_ENVELOPE" > "$wd/array.stderr" || bad "could not build array envelope"
  # Not an envelope at all: the whole document is a JSON array (issue #398).
  printf '[]\n' > "$wd/top-array.stderr"
  check_rejected_envelope() {
    local replay="$1"
    STUB_NEGCTL_ENVELOPE="$2"
    wd_run negctl-fail "$wd/nc-$replay" bash "$fl/sta-preroute.sh" --out "$wd/rec-$replay"
    grep -qx 'caller-survived rc=1' "$wd/nc-$replay.out" \
      || bad "sta-preroute $replay replay: expected wrapper rc=1"
    grep -q '(expected: ORD-2013' "$wd/nc-$replay.out" \
      && bad "sta-preroute $replay replay: reported the expected ORD-2013 outcome"
    grep -q 'unexpected engine error' "$wd/nc-$replay.err" \
      || bad "sta-preroute $replay replay: missing unexpected-engine-error diagnostic"
    cmp -s "$STUB_NEGCTL_ENVELOPE" "$wd/rec-$replay/negative-control-jpeg_codec_top.stderr" \
      || bad "sta-preroute $replay replay: envelope not saved to the --out record"
  }
  check_rejected_envelope STA-1390 "$records/paramod_jc_sram_arb_N_s32_00000000000000000000000000000010.stderr"
  check_rejected_envelope near-match "$wd/near-match.stderr"
  check_rejected_envelope array "$wd/array.stderr"
  grep -q 'negative-control-jpeg_codec_top.json' "$wd/rec-array/summary.md" \
    || bad "sta-preroute array replay: failure missing from summary"
  check_rejected_envelope top-array "$wd/top-array.stderr"
  # The stub leaves every other child's response empty, so those files read
  # as unreadable too. Both reports must call the control unreadable, and
  # the provenance pass must still reach the entries sorted after it.
  grep -q 'negative-control-jpeg_codec_top.json.* | unreadable response |$' "$wd/rec-top-array/summary.md" \
    || bad "sta-preroute top-level array replay: no unreadable-response failure row in summary"
  grep -q '^  negative-control-jpeg_codec_top *UNREADABLE RESPONSE: ' "$wd/rec-top-array/versions.txt" \
    || bad "sta-preroute top-level array replay: no unreadable-response provenance line"
  awk '/^  negative-control-jpeg_codec_top / { seen = 1 }
       seen && /^  paramod_jc_sram_arb_N_s32_00000000000000000000000000000100 / { found = 1 }
       END { exit !found }' "$wd/rec-top-array/versions.txt" \
    || bad "sta-preroute top-level array replay: no provenance entry sorted after the control"
  unset STUB_NEGCTL_ENVELOPE

  # A bad provenance block must leave the module's timing usable and allow
  # subsequent modules to contribute to both reports.
  responses="$wd/sta-responses"
  rec="$wd/rec-provenance"
  mkdir -p "$responses"
  jq '.provenance = []' "$records/jc_bitpack.json" > "$responses/jc_bitpack.json"
  jq '.provenance.pdk = "gf180mcuD"' "$records/jc_dct.json" > "$responses/jc_dct.json"
  jq '.provenance.input = false' "$records/jc_huff.json" > "$responses/jc_huff.json"
  cp "$records/jc_qoi.json" "$responses/"
  STUB_STA_RESPONSES="$responses" wd_run sta-replay "$wd/provenance" bash "$fl/sta-preroute.sh" \
    --out "$rec" --only jc_bitpack --only jc_dct --only jc_huff --only jc_qoi
  grep -qx 'caller-survived rc=0' "$wd/provenance.out" || bad "malformed provenance lost usable timing"
  for pair in 'jc_bitpack provenance' 'jc_dct provenance.pdk' 'jc_huff provenance.input'; do
    read -r module field <<< "$pair"
    grep -F "  $module " "$rec/versions.txt" | grep -Fq "INVALID PROVENANCE: $field must be an object" \
      || bad "missing $field diagnostic for $module"
  done
  grep '^  jc_qoi ' "$records/versions.txt" | grep -Fxq -f - "$rec/versions.txt" \
    || bad "valid provenance after malformed responses was lost"
  timing_rows="^[|] \`(jc_bitpack|jc_dct|jc_huff|jc_qoi)\` [|]"
  grep -E "$timing_rows" "$records/summary.md" > "$wd/expected-rows" || bad "missing recorded timing rows"
  grep -E "$timing_rows" "$rec/summary.md" | diff -u "$wd/expected-rows" - \
    || bad "malformed provenance changed the reported timing rows"

  # A malformed timing field fails the run and costs only that module's rows:
  # the diagnostic, later provenance and later timing must all survive.
  qoi_rows="^[|] \`jc_qoi\` [|]"
  grep -E "$qoi_rows" "$records/summary.md" > "$wd/expected-qoi-rows" || bad "missing recorded jc_qoi rows"
  for mutation in '.corners = 5' '.corners = [5]' \
      '.corners[1].worst_slack_ns = "x"' '.corners[1].worst_hold_slack_ns = false' '.corners[1].worst_setup_path = 5' \
      '.corners[1].constraint_completeness.unclocked_registers = 5'; do
    rm -rf "$wd/rec-timing"
    jq "$mutation" "$records/jc_dct.json" > "$responses/jc_dct.json"
    STUB_STA_RESPONSES="$responses" wd_run sta-replay "$wd/timing" bash "$fl/sta-preroute.sh" \
      --out "$wd/rec-timing" --only jc_dct --only jc_qoi
    grep -qx 'caller-survived rc=1' "$wd/timing.out" || bad "$mutation: expected wrapper rc=1"
    grep -Eq '^[|] `jc_dct.json` [|].*invalid timing: corners' "$wd/rec-timing/summary.md" \
      || bad "$mutation: no timing failure row for jc_dct"
    for module in jc_dct jc_qoi; do
      grep "^  $module " "$records/versions.txt" | grep -Fxq -f - "$wd/rec-timing/versions.txt" \
        || bad "$mutation: $module provenance lost"
    done
    grep -E "$qoi_rows" "$wd/rec-timing/summary.md" | diff -u "$wd/expected-qoi-rows" - \
      || bad "$mutation: later timing rows changed"
  done

  # A successful timing command cannot mask failure to write a report, and
  # the report that can still be written must be complete.
  cp "$records/jc_dct.json" "$responses/"
  wr_rows="^[|] \`(jc_dct|jc_qoi)\` [|]"
  grep -E "$wr_rows" "$records/summary.md" > "$wd/expected-wr-rows" || bad "missing recorded jc_dct/jc_qoi rows"
  for blocked in summary.md versions.txt; do
    mkdir -p "$wd/rec-write-$blocked/$blocked"
    STUB_STA_RESPONSES="$responses" wd_run sta-replay "$wd/write-$blocked" bash "$fl/sta-preroute.sh" \
      --out "$wd/rec-write-$blocked" --only jc_dct --only jc_qoi
    grep -qx 'caller-survived rc=1' "$wd/write-$blocked.out" || bad "unwritable $blocked reported success"
  done
  for module in jc_dct jc_qoi; do
    grep "^  $module " "$records/versions.txt" | grep -Fxq -f - "$wd/rec-write-summary.md/versions.txt" \
      || bad "unwritable summary.md: $module provenance lost"
  done
  grep -E "$wr_rows" "$wd/rec-write-versions.txt/summary.md" | diff -u "$wd/expected-wr-rows" - \
    || bad "unwritable versions.txt: timing rows lost"

  # Regeneration cases run last: synthesize.sh's main path clears netlist/
  # before its klt call, and every case above needed the copy's netlist as
  # committed. Main path hang: bounded, 124, no descendant left.
  wd_run hang "$wd/main" bash "$fl/synthesize.sh"
  grep -qx 'caller-survived rc=124' "$wd/main.out" \
    || bad "synthesize hang: expected wrapper rc=124 (tail: $(tail -n 1 "$wd/main.out"))"
  grep -q 'klt-watchdog: timed out after 2s' "$wd/main.err" \
    || bad "synthesize hang: no watchdog expiry message on stderr"
  diag=$(ls "$fl/"klt-watchdog-[0-9]*.diag.txt 2> /dev/null | head -n 1)
  [ -n "$diag" ] || bad "synthesize hang: no diagnostic file in flow/"
  wd_no_survivors "synthesize hang"
  rm -f "$fl/"klt-watchdog-[0-9]*.diag.txt

  # Main path, stub fails fast: the watchdog must not mask the real status,
  # and the main path's "-" stderr must carry the stub's failure line.
  wd_run fail "$wd/mainf" bash "$fl/synthesize.sh"
  grep -qx 'caller-survived rc=7' "$wd/mainf.out" \
    || bad "synthesize fail: stub's exit status 7 was not propagated unchanged (tail: $(tail -n 1 "$wd/mainf.out"))"
  grep -q 'stub deliberate failure' "$wd/mainf.err" \
    || bad "synthesize fail: stub stderr did not reach the caller's stderr via '-'"

  # Main path, stub exits 0 fast, well inside the bound: exit 0, no
  # diagnostics, no watchdog output at all. The stub's version is the pin, so
  # this is also the matching-version case: the guard lets a pinned klt
  # through without a word. netlist/ has been gone since the hang case (the
  # fail case ran the same way), so here the pin is the committed report at
  # HEAD: the fallback must be as quiet as the working-tree pin.
  wd_run pass "$wd/mainp" bash "$fl/synthesize.sh"
  grep -qx 'caller-survived rc=0' "$wd/mainp.out" \
    || bad "synthesize pass: healthy stub run did not exit 0 (tail: $(tail -n 1 "$wd/mainp.out"))"
  ls "$fl/"klt-watchdog-*.diag.txt > /dev/null 2>&1 \
    && bad "synthesize pass: healthy run wrote diagnostic files"
  grep -q 'klt-watchdog' "$wd/mainp.err" \
    && bad "synthesize pass: healthy run printed watchdog output"
  grep -q '^synthesize.sh:' "$wd/mainp.err" \
    && bad "synthesize pass: the version guard spoke on a matching klt"

  # The override lets the mismatched klt through on purpose and says so:
  # netlist/ is cleared first, so the stub's pass-mode output can only have
  # landed there if the regeneration actually ran.
  rm -rf "$fl/netlist"
  KLT_ALLOW_VERSION_MISMATCH=1 STUB_KLT_VERSION=$other_klt \
    wd_run pass "$wd/verover" bash "$fl/synthesize.sh"
  grep -qx 'caller-survived rc=0' "$wd/verover.out" \
    || bad "version override: the regeneration did not run (tail: $(tail -n 1 "$wd/verover.out"))"
  grep -q 'KLT_ALLOW_VERSION_MISMATCH=1' "$wd/verover.err" \
    || bad "version override: no notice on stderr"
  grep -qF "klt '$other_klt'" "$wd/verover.err" \
    || bad "version override: the notice does not name the klt on hand"
  grep -qF "klt '$STUB_KLT_VERSION'" "$wd/verover.err" \
    || bad "version override: the notice does not name the pinned klt"
  [ -f "$fl/netlist/stub.ys" ] \
    || bad "version override: the stub's regeneration did not reach netlist/"
  exit "$fail"
  ) || fail=1
fi

step "10. QOI golden encoder matches the vendored qoi.h"
python3 verification/golden/qoi_crosscheck.py || bad "QOI cross-check exited $?"
echo "QOI negative control (expected exit 1)"
python3 verification/golden/qoi_crosscheck.py --inject-fault
qoi_rc=$?
[ "$qoi_rc" -eq 1 ] || bad "QOI negative control exited $qoi_rc (expected 1)"

echo
step "11. P&R netlist and SRAM timing inputs (issues #31 and #354)"
bash flow/bind-sram.sh || bad "bind-sram exited $?"
bash flow/bind-sram.sh --check || bad "bind-sram --check exited $?"
bash .github/scripts/test_route_heavylong.sh || bad "heavylong route worker and collection"
# Check the production request only. Archived experiments may omit Liberty.
python3 - <<'PY' || bad "P&R SRAM timing inputs"
import hashlib
import json
import re
from pathlib import Path

request = json.loads(Path("flow/place-and-route.json").read_text())
lock = json.loads(Path("reuse.lock.json").read_text())
sram = next(entry for entry in lock["imports"] if entry["from"] == "2AMLogic/gf180-sram")
paths = set()
for view in sram["files"]:
    path = Path(view["local"])
    contents = path.read_bytes()
    digest = hashlib.sha256(contents).hexdigest()
    if digest != view["sha256"] or digest != view["local_sha256"]:
        raise SystemExit(f"{path} does not match the locked SRAM view")
    paths.add(path.relative_to("flow"))
    if path.suffix == ".lib":
        # Match the published Q bus block by its closing brace's indentation.
        liberty = re.sub(r"/\*.*?\*/", "", contents.decode(), flags=re.S)
        q_bus = re.search(r"^([ \t]*)bus\s*\(\s*Q\s*\)\s*\{(.*?)^\1\}", liberty, re.M | re.S)
        if not q_bus or any(
            not re.search(rf"^\s*{edge}_transition\s*\(", q_bus[2], re.M)
            for edge in ("rise", "fall")
        ):
            raise SystemExit(f"{path} is missing Q transition tables")

macros = request["macros"]
instances = {f"u_m{index}/u_macro" for index in range(3)}
if len(macros) != len(instances) or {macro["instance"] for macro in macros} != instances:
    raise SystemExit("P&R request must declare all three SRAM instances")
corner = request["pdk"]["corner"]
for macro in macros:
    lib = macro.get("lib", {}).get(corner)
    if not lib or Path(lib) not in paths or Path(lib).name != f"sram_256x32__{corner}.lib":
        raise SystemExit(f"{macro['instance']} needs the locked SRAM Liberty for {corner}")
    for kind in ("lef", "gds"):
        path = Path(macro[kind])
        if path not in paths or path.name != f"sram_256x32.{kind}":
            raise SystemExit(f"{macro['instance']} needs the locked SRAM {kind.upper()}")
PY

step "12. klt top_golden requests list run_stage.py's TOP_SOURCES (issue #376)"
# Both klt functional-verification requests hand-list the sources the
# top_golden bench builds, and nothing else tied those lists to the bench:
# from 5456ac0 to #375 they were stale and the two klt commands in
# verification/README.md could not elaborate. Each request's `sources`,
# resolved relative to verification/klt/, must equal TOP_SOURCES as imported
# from run_stage.py (never copied), order included -- for the negative
# control with negctl/jc_bitpack_nostuff.v where the bench has
# rtl/jc_bitpack.v. run_stage.py does not import cocotb, so this needs no
# simulator, no klt and no PDK.
python3 - <<'PY' || bad "klt top_golden request sources"
import importlib.util
import json
import sys
from collections import Counter
from pathlib import Path

spec = importlib.util.spec_from_file_location(
    "run_stage", "verification/rtl/run_stage.py")
run_stage = importlib.util.module_from_spec(spec)
spec.loader.exec_module(run_stage)

root = run_stage.ROOT
klt = root / "verification" / "klt"
bench = [Path(s).resolve() for s in run_stage.TOP_SOURCES]
bitpack = (root / "rtl" / "jc_bitpack.v").resolve()
mutant = (klt / "negctl" / "jc_bitpack_nostuff.v").resolve()


def rel(p):
    try:
        return str(p.relative_to(root))
    except ValueError:
        return str(p)


status = 0
if bitpack not in bench:
    print(f"FAIL {rel(bitpack)} is no longer in TOP_SOURCES, so the "
          "negative-control substitution has nothing to replace")
    status = 1
negative = [mutant if s == bitpack else s for s in bench]

for name, expected in (
    ("top_golden.request.json", bench),
    ("top_golden.negative_control.request.json", negative),
):
    path = klt / name
    try:
        actual = [(klt / s).resolve() for s in json.loads(path.read_text())["sources"]]
    except (OSError, ValueError, KeyError, TypeError) as e:
        print(f"FAIL {rel(path)}: could not read its sources list: {e!r}")
        status = 1
        continue
    if actual == expected:
        print(f"{rel(path)}: the expected {len(actual)} sources, order included")
        continue
    status = 1
    missing = list((Counter(expected) - Counter(actual)).elements())
    extra = list((Counter(actual) - Counter(expected)).elements())
    if not missing and not extra:
        print(f"FAIL {rel(path)}: the same sources as the expected list, "
              "only in a different order")
        continue
    print(f"FAIL {rel(path)}: sources differ from the expected list")
    for p in missing:
        print(f"  missing: {rel(p)}")
    for p in extra:
        print(f"  extra: {rel(p)}")

print("klt request sources: " + ("FAIL" if status else "OK"))
sys.exit(status)
PY

step "13. Top-level host waits are bounded (issue #390; no cocotb, simulator or PDK)"
# cfg_host.cfg_write waited `while True` on cfg_ready, so a design that never
# raised it hung the top-level benches, and at gate level a hang is not a
# detection. The contract test steps the driver's coroutines by hand against
# a stub cocotb: each wait (cfg_ready, status_idle, out_last) is bounded, a
# bound that fires names its signal, and the frame bound stays above every
# frame in the committed records.
# Run from the files item 9 ships so a missing measurement or helper fails CI.
python3 -I - <<'PY' || bad "host bounds contract test from item 9 inventory"
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

inventory = json.loads(Path("manifests/attest/item9.inventory.json").read_text())
with tempfile.TemporaryDirectory() as tmp:
    for member in inventory["testbenches"]:
        relative = Path(member).resolve().relative_to(Path.cwd())
        target = Path(tmp) / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(member, target)
    subprocess.run([sys.executable, "-I", "verification/rtl/test_host_bounds.py"],
                   cwd=tmp, check=True)
PY

step "14. negctl/jc_bitpack_nostuff.v is rtl/jc_bitpack.v plus its one change (issue #396)"
# The attested negative_control.sh replaces line 55 by number. Check what
# that line contains before deriving the expected mutant.
negctl_fresh() {
  python3 - "$1" "$2" <<'PY'
import sys
from difflib import diff_bytes, unified_diff
from pathlib import Path

rtl, mutant = map(Path, sys.argv[1:])
with rtl.open("rb") as source:
    expected = source.readlines()
if expected[54:55] != [b"  wire        n_ff      = (nbyte == 8'hFF);\n"]:
    print(f"{rtl}:55: expected the n_ff byte-stuffing assignment")
    sys.exit(1)
expected[54] = b"  wire        n_ff      = 1'b0;\n"
with mutant.open("rb") as copy:
    actual = copy.readlines()
if actual != expected:
    sys.stdout.buffer.writelines(diff_bytes(
        unified_diff, expected, actual, bytes(rtl) + b" with line 55 mutated",
        bytes(mutant), n=0))
    sys.exit(1)
PY
}
neg_rtl=rtl/jc_bitpack.v
neg_mut=verification/klt/negctl/jc_bitpack_nostuff.v
if negctl_fresh "$neg_rtl" "$neg_mut"; then
  echo "$neg_mut: $neg_rtl with line 55 mutated"
else
  bad "$neg_mut is not $neg_rtl with the n_ff assignment on line 55 disabled"
fi
# Negative controls on the check itself: every pair below is stale and must
# be rejected. Process substitution feeds the edited text, so the committed
# RTL and copy are never touched.
negctl_fresh <(sed '54s/.*/  wire an_rtl_edit_the_copy_lacks;/' "$neg_rtl") "$neg_mut" > /dev/null \
  && bad "negative control passed: an RTL edit outside line 55 left the copy stale"
negctl_fresh <(sed '54d' "$neg_rtl") "$neg_mut" > /dev/null \
  && bad "negative control passed: an RTL edit that moves n_ff off line 55 left the copy stale"
# Move n_ff below a block comment. A blind refresh now changes only the comment.
shifted_rtl() { sed '54i\
  /*\
   * padding\
   */' "$neg_rtl"; }
negctl_fresh <(shifted_rtl) <(shifted_rtl | sed "55s/.*/  wire        n_ff      = 1'b0;/") > /dev/null \
  && bad "negative control passed: a refreshed copy still performs byte stuffing"
negctl_fresh "$neg_rtl" <(sed '54s/.*/  wire a_second_difference;/' "$neg_mut") > /dev/null \
  && bad "negative control passed: a copy carrying a second difference"
negctl_fresh "$neg_rtl" "$neg_rtl" > /dev/null \
  && bad "negative control passed: a copy with no mutation at all"

echo
if [ "$fail" -ne 0 ]; then echo "lint FAILED"; exit 1; fi
echo "lint OK"
