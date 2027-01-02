#!/usr/bin/env bash
# Exercise the worker and collector with local fixtures, without fleet access.
# --real-preflight also exercises klt's pinned top-level validator through uv.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
real_uv=
if [[ ${1:-} == --real-preflight ]]; then real_uv=$(command -v uv); fi
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
export PATH="$scratch/bin:$PATH" PDK_ROOT="$scratch/pdk"
mkdir -p "$scratch/bin" "$PDK_ROOT/gf180mcuD"
sed -n 's/^export OPEN_PDKS_REV=/open_pdks /p' "$root/flow/pdk.env" > "$PDK_ROOT/gf180mcuD/SOURCES"
cat > "$scratch/bin/klt" <<'EOF'
#!/usr/bin/env bash
set -eu
touch klt-invoked
printf '%s\n' "$*" >> klt-args
case "$1" in
  --version) echo "klt ${VERSION:-0.10.18}" ;;
  pdk) exit 0 ;;
  place-and-route)
    touch invoked
    # `--check REPORT --rerun` reroutes, then prints the comparison around the
    # fresh report. An unreadable REPORT is an error before any stage.
    reference=
    args="$*"
    if [[ " $args " == *" --check "* ]]; then
      [[ " $args " == *" --rerun "* ]] || exit 1
      reference=${args#*--check }
      reference=${reference%% *}
      [[ -r $reference ]] || exit 1
    fi
    # A request klt refuses at validation leaves no working directory.
    if [[ -n ${NOWORK:-} ]]; then printf '{"error":{"message":"refused"}}\n'; exit "${ROUTE_RC:-1}"; fi
    mkdir -p flow/.klt/place-and-route
    net=$(sha256sum flow/netlist-pnr/jpeg_codec_top_pnr.v | cut -d' ' -f1)
    cd flow/.klt/place-and-route
    for file in jpeg_codec_top.{gds,def,v} jpeg_codec_top_route.{spef,sdf} route.odb; do
      echo fixture > "$file"
    done
    # Shaped like OpenSTA's output: a top-level interconnect cell, then per
    # macro a CELL with 32 bit-blasted Q arcs and a long TIMINGCHECK section.
    {
      printf '(DELAYFILE\n (DIVIDER .)\n (CELL\n  (CELLTYPE "jpeg_codec_top")\n  (INSTANCE)\n'
      printf '  (DELAY\n   (ABSOLUTE\n    (INTERCONNECT a u_m1.u_macro.CLK (1:2:3))\n   )\n  )\n )\n'
      for inst in u_m0 u_m1 u_m2; do
        [[ -n ${NOCELL:-} && $inst == u_m1 ]] && continue
        # A flat DEF's SDF escapes the `/` in the name (`u_m0\/u_macro`); the
        # hierarchical spelling `u_m0.u_macro` has to be read as well.
        divider='\/'; [[ $inst != u_m2 ]] || divider=.
        printf ' (CELL\n  (CELLTYPE "sram_256x32")\n  (INSTANCE %s%su_macro)\n' "$inst" "$divider"
        printf '  (DELAY\n   (ABSOLUTE\n'
        if [[ -z ${NOARCS:-} || $inst != u_m1 ]]; then
          for bit in {0..31}; do
            printf '    (IOPATH CLK Q\\[%s\\] (1.0:2.0:3.0) (1.0:2.0:3.0))\n' "$bit"
          done
        fi
        printf '   )\n  )\n  (TIMINGCHECK\n'
        for bit in {0..31}; do
          printf '    (SETUPHOLD (posedge D\\[%s\\]) (posedge CLK) (1.0:2.0:3.0) (1.0:2.0:3.0))\n' "$bit"
        done
        printf '  )\n )\n'
      done
      echo ')'
    } > jpeg_codec_top_route.sdf
    lib="read_liberty flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib"
    {
      echo "read_liberty /pdk/gf180mcu_fd_sc_mcu9t5v0__tt_025C_3v30.lib"
      [[ -n ${NOLIB:-}${LATELIB:-} ]] || echo "$lib"
      echo "read_spef jpeg_codec_top_route.spef"
      echo "write_sdf -divider . -include_typ ${SDF_TARGET:-jpeg_codec_top_route.sdf}"
      [[ -z ${LATELIB:-} ]] || echo "$lib"
    } > pnr_jpeg_codec_top_route_spef.tcl
    if [[ -n ${EMPTY:-} ]]; then : > "$EMPTY"; fi
    if [[ -n ${NO_DIGESTS:-} ]]; then mkdir ../../../build/pnr/artifacts.sha256; fi
    if [[ ${FAIL_PERIODIC_COPY:-} == yes ]]; then
      echo fixture > stage-marker
      # Let the periodic copy see this file, then remove it before the final one.
      attempted=../../../build/pnr/periodic-attempted
      for _ in {1..100}; do
        [[ -f $attempted ]] && break
        sleep 0.05
      done
      [[ -f $attempted ]] || exit 8
      rm stage-marker
    fi
    response=$(jq -cn --arg status "${STATUS:-ok}" --arg version "${VERSION:-0.10.18}" \
      --arg net "$net" --argjson skipped "${SKIPPED:-null}" '
      {status: $status, stage_reached: "route", power: {pdn: true},
       provenance: {klt_version: $version, pdk: {name: "gf180mcuD"},
                    input: {content_hash: ("sha256:" + $net)}},
       gds_path: {path: "x/jpeg_codec_top.gds"}, def_path: {path: "x/jpeg_codec_top.def"},
       verilog_path: {path: "x/jpeg_codec_top.v"},
       spef_sta: {spef_path: "x/jpeg_codec_top_route.spef",
                  sdf_path: "x/jpeg_codec_top_route.sdf"}}
      + (if $skipped == null then {} else {lef_rule_coverage: {skipped_rules: $skipped}} end)')
    if [[ -z $reference ]]; then
      printf '%s\n' "$response"
      exit "${ROUTE_RC:-0}"
    fi
    drift='[]'
    if [[ ${CHECK_STATUS:-match} == drifted ]]; then
      drift='[{"field":"wirelength_um","committed":1,"fresh":2}]'
    fi
    jq -cn --arg report "$reference" --arg status "${CHECK_STATUS:-match}" \
      --argjson drift "$drift" --argjson fresh "$response" \
      '{schema_version: 1, mode: "rerun", report: $report, status: $status, drift: $drift, fresh: $fresh}'
    if [[ -n ${CHECK_RC:-} ]]; then exit "$CHECK_RC"; fi
    [[ ${CHECK_STATUS:-match} == match ]] || exit 3
    exit 0
    ;;
esac
EOF
cat > "$scratch/bin/tar" <<'EOF'
#!/usr/bin/env bash
if [[ ${FAIL_COPY:-} == yes && $1 == -xf ]]; then exit 1; fi
if [[ ${FAIL_PERIODIC_COPY:-} == yes && $1 == '--exclude=*.odb' && -f stage-marker ]]; then
  /bin/tar "$@" || exit
  touch "$OLDPWD/build/pnr/periodic-attempted"
  exit 1  # GNU tar can write the archive and still report "file changed as we read it".
fi
exec /bin/tar "$@"
EOF
cat > "$scratch/bin/ps" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" > "${PS_ARGS:?}"
exec /bin/ps "$@"
EOF
chmod +x "$scratch/bin/"*

# Use a checkout with the production inputs and no tracked P&R netlist.
submit_repo="$scratch/submit-repo"
flow="$submit_repo/flow"
mkdir -p "$flow/netlist"
cp "$root/.gitignore" "$submit_repo/"
cp "$root/flow/"{bind-sram.sh,export-bound-netlist.sh,check-route.sh,route-heavylong.sh,preflight-route.py} \
   "$root/flow/"{route-job.sh,read-route-klt.sh,route-klt.version,pdk.env,place-and-route.json} \
   "$root/flow/route-lef-rule-skips.json" "$flow/"
cp -R "$root/flow/macros" "$flow/"
src="$flow/netlist/jpeg_codec_top_synth.v"
cp "$root/flow/netlist/jpeg_codec_top_synth.v" "$src"
git -C "$submit_repo" init -q
commit_fixture() {
  git -C "$submit_repo" add .gitignore flow
  git -C "$submit_repo" -c user.name=Fixture -c user.email=fixture@example.invalid \
    -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qm "$1"
}
commit_fixture "Packaged request"
committed_request="$scratch/request.json"
cp "$submit_repo/flow/place-and-route.json" "$committed_request"
commit=$(git -C "$submit_repo" rev-parse --short=7 HEAD)

bound_rel=$(jq -er .netlist "$committed_request")
bound="$flow/$bound_rel"
rc=0
bash "$flow/bind-sram.sh" --check || rc=$?
[[ $rc == 1 && ! -e $bound ]]
mkdir -p "$(dirname "$bound")"
echo stale > "$bound"
rc=0
bash "$flow/bind-sram.sh" --check || rc=$?
[[ $rc == 1 && $(cat "$bound") == stale ]]
bash "$flow/bind-sram.sh"
bash "$flow/bind-sram.sh" --check
expected_bound_sha=$(sha256sum "$bound" | cut -d' ' -f1)
[[ -z $(git -C "$submit_repo" status --porcelain) ]]
mv "$flow/netlist-pnr" "$scratch/worker-netlist"
for count in 0 2; do
  : > "$src"
  for ((i=0; i<count; i++)); do
    echo "  gf180_sram_256x32 u_macro$i (" >> "$src"
  done
  rc=0
  bash "$flow/bind-sram.sh" || rc=$?
  [[ $rc == 2 && ! -e $bound ]]
done
git -C "$submit_repo" restore flow/netlist/jpeg_codec_top_synth.v

job_args=()  # arguments for route-job.sh in the next run_worker
run_worker() {
  local name=$1 expected=$2 rc=0
  shift 2
  mkdir -p "$scratch/$name/flow"
  cd "$scratch/$name"
  cp "$root/flow/"{pdk.env,read-route-klt.sh,route-job.sh} flow/
  if [[ -n ${STAGED_PDK-} ]]; then
    sed -i "s/^export PDK=.*/export PDK=$STAGED_PDK/" flow/pdk.env
  fi
  if [[ ${PIN-} != absent ]]; then
    printf '%s\n' "${PIN-$(cat "$root/flow/route-klt.version")}" > flow/route-klt.version
  fi
  ln -s "$flow/"{place-and-route.json,macros} flow/
  ln -s "$scratch/worker-netlist" flow/netlist-pnr
  env "$@" bash flow/route-job.sh "${job_args[@]}" || rc=$?
  [[ $rc == "$expected" ]] || { echo "$name exited $rc, expected $expected" >&2; exit 1; }
}

run_worker stale 2 VERSION=0.10.0
[[ ! -e invoked ]]
PIN='' run_worker empty-pin 2
PIN='pin="0.10.18"' run_worker malformed-pin 2
PIN=0.10..18 run_worker doubled-dot-pin 2
PIN=$'0.10.18\n' run_worker extra-line-pin 2
PIN=absent run_worker missing-pin 2
for name in empty-pin malformed-pin doubled-dot-pin extra-line-pin missing-pin; do
  [[ ! -e "$scratch/$name/klt-invoked" && ! -e "$scratch/$name/build/pnr/pdk.env.txt" ]]
  grep -qF 'refused: missing or invalid klt pin in flow/route-klt.version' "$scratch/$name/build/pnr/job.log"
done
# The worker compares klt with the staged pin, not a literal.
PIN=0.99.0 run_worker moved-pin 0 VERSION=0.99.0
[[ -s build/pnr/klt/jpeg_codec_top_route.sdf ]]
PIN=0.99.0 run_worker moved-pin-stale 2
grep -qF 'expected klt 0.99.0 with SRAM Liberty support, got: klt 0.10.18' build/pnr/job.log
[[ ! -e invoked ]]
# The worker takes the variant from the staged pin, not from a literal or the
# caller's PDK.
mkdir "$PDK_ROOT/gf180mcuC"
{ cat "$PDK_ROOT/gf180mcuD/SOURCES"; echo 'fixture_variant gf180mcuC'; } \
  > "$PDK_ROOT/gf180mcuC/SOURCES"
STAGED_PDK=gf180mcuC run_worker staged-pdk 0 PDK=gf180mcuA
grep -qxF 'pdk find --pdk gf180mcuC' klt-args
grep -qxF 'place-and-route flow/place-and-route.json --pdk gf180mcuC --backend local --format json' klt-args
grep -qxF 'fixture_variant gf180mcuC' build/pnr/environment.txt
grep -qF -- '--pdk gf180mcuC --backend local' build/pnr/job.log
run_worker good 0
[[ -s build/pnr/klt/jpeg_codec_top_route.sdf && ! -e build/pnr/klt/route.odb ]]
# The timeline names each copied file once, with its mtime; no copy interval
# passed, so there is no process snapshot.
[[ $(awk '{print $4}' build/pnr/timeline.log | LC_ALL=C sort | tr '\n' ' ') \
  == "./jpeg_codec_top.def ./jpeg_codec_top.gds ./jpeg_codec_top.v ./jpeg_codec_top_route.sdf ./jpeg_codec_top_route.spef ./pnr_jpeg_codec_top_route_spef.tcl " ]]
[[ $(awk 'NF != 4 || $1 !~ /^20[0-9]{2}-/' build/pnr/timeline.log | wc -l) == 0 ]]
[[ ! -e build/pnr/process.log ]]
[[ $(awk '{print $2}' build/pnr/artifacts.sha256 | tr '\n' ' ') \
  == "jpeg_codec_top.gds jpeg_codec_top.def jpeg_codec_top.v jpeg_codec_top_route.spef jpeg_codec_top_route.sdf " ]]
(cd build/pnr/klt && sha256sum --quiet -c ../artifacts.sha256)
# A job that cannot write its digests does not succeed, whatever klt said.
run_worker failed-digests 1 NO_DIGESTS=yes
grep -q 'klt exit 0 ' build/pnr/job.log
grep -q 'artifacts.sha256 is missing or incomplete' build/pnr/job.log
run_worker failed-copy 1 FAIL_COPY=yes
[[ -s flow/.klt/place-and-route/jpeg_codec_top.gds && ! -e build/pnr/klt/jpeg_codec_top.gds ]]
grep -q 'final copy failed' build/pnr/job.log
grep -q ' ./jpeg_codec_top.gds$' build/pnr/timeline.log
run_worker periodic-copy 0 FAIL_PERIODIC_COPY=yes ROUTE_COPY_INTERVAL_S=0.2 PS_ARGS="$scratch/ps-args"
grep -q 'periodic copy failed' build/pnr/job.log
[[ -s build/pnr/klt/stage-marker && ! -e flow/.klt/place-and-route/stage-marker ]]
[[ $(grep -c ' ./stage-marker$' build/pnr/timeline.log) == 1 ]]
[[ -s build/pnr/process.log ]]
[[ $(cat "$scratch/ps-args") == '-eo pid,etimes,time,pcpu,rss,nlwp,comm --sort=-pcpu' ]]
run_worker empty 1 EMPTY=jpeg_codec_top_route.sdf
grep -q 'missing or empty routed artifact: jpeg_codec_top_route.sdf' build/pnr/job.log
run_worker failed-route 7 ROUTE_RC=7
# klt exits 0 only with `ok` or `ok_partial`; the job does not take its word
# for anything else.
run_worker failed-status 1 STATUS=failed
grep -q 'missing successful route response with power.pdn true' build/pnr/job.log
run_worker refused 7 NOWORK=1 ROUTE_RC=7
[[ ! -e flow/.klt/place-and-route && ! -e build/pnr/timeline.log ]]
if grep -q 'copy failed' build/pnr/job.log; then
  echo "a refused request with no working directory logged a copy failure" >&2
  exit 1
fi

check_route() {  # $1 = worker name, $2 = comma-joined failing checks ("-" for none)
  local rc=0 failed
  bash "$flow/check-route.sh" "$scratch/$1/build/pnr" > "$scratch/$1/check.json" || rc=$?
  [[ $rc == $([[ $2 == - ]] && echo 0 || echo 1) ]] || { echo "$1: check-route exited $rc" >&2; exit 1; }
  failed=$(jq -r '[.checks[] | select(.status == "fail") | .name] | sort | join(",")' "$scratch/$1/check.json")
  [[ $failed == $([[ $2 == - ]] && echo "" || echo "$2") ]] \
    || { echo "$1: check-route failed '$failed', expected '$2'" >&2; exit 1; }
}
arc_counts() {  # $1 = worker name
  jq -c '.checks[] | select(.name == "sdf_sram_arcs") | .clk_to_q_iopaths' "$scratch/$1/check.json"
}
skipped() {  # $1 = worker name
  jq -r '[.checks[] | select(.status == "skip") | .name] | sort | join(",")' "$scratch/$1/check.json"
}
check_route failed-digests worker_digests
check_route good -
[[ $(arc_counts good) == '{"u_m0.u_macro":32,"u_m1.u_macro":32,"u_m2.u_macro":32}' ]]
[[ -z $(skipped good) ]]
[[ $(jq -c '.facts.skipped_lef_rules' "$scratch/good/check.json") == '[]' ]]

# On the pin every gf180mcu route reads `ok_partial` and names the four
# cut-layer rules OpenROAD skips. That passes, with the rules in the summary;
# any other skipped rule, or an `ok_partial` that names none, does not.
lef_rules() {  # $1... = "Layer PROPERTY"
  local rule
  for rule in "$@"; do
    jq -cn --arg layer "${rule% *}" --arg property "${rule#* }" \
      '{layer: $layer, property: $property, code: "ODB-0388", kind: "unsupported"}'
  done | jq -cs .
}
eol=(Via{1,2,3,4}" LEF58_EOLENCLOSURE")
run_worker partial 0 STATUS=ok_partial SKIPPED="$(lef_rules "${eol[@]}")"
grep -qF 'status ok_partial: OpenROAD skipped technology-LEF rules: Via1 LEF58_EOLENCLOSURE, Via2 LEF58_EOLENCLOSURE, Via3 LEF58_EOLENCLOSURE, Via4 LEF58_EOLENCLOSURE' \
  build/pnr/job.log
check_route partial -
[[ -z $(skipped partial) ]]
[[ $(jq -c '.facts.skipped_lef_rules' "$scratch/partial/check.json") \
  == '["Via1 LEF58_EOLENCLOSURE","Via2 LEF58_EOLENCLOSURE","Via3 LEF58_EOLENCLOSURE","Via4 LEF58_EOLENCLOSURE"]' ]]
run_worker partial-other 0 STATUS=ok_partial SKIPPED="$(lef_rules "${eol[@]}" 'Metal2 LEF58_SPACING')"
check_route partial-other lef_rule_skips
[[ $(jq -c '.checks[] | select(.name == "lef_rule_skips") | .not_accepted' "$scratch/partial-other/check.json") \
  == '["Metal2 LEF58_SPACING"]' ]]
run_worker partial-unexplained 0 STATUS=ok_partial
grep -qF 'OpenROAD skipped technology-LEF rules: none listed' build/pnr/job.log
check_route partial-unexplained lef_rule_skips
run_worker partial-malformed 0 STATUS=ok_partial SKIPPED='["Via1 LEF58_EOLENCLOSURE"]'
check_route partial-malformed lef_rule_skips
# Every shape but a list of {layer, property} strings is a failed check in the
# summary, not a traceback in its place, under either accepted status.
count=0
for rules in 42 '"Via1"' '{}' false '[42]' '[{"layer":["Via1"],"property":"LEF58_EOLENCLOSURE"}]' \
    '[{"layer":"Via1","property":{}}]' '[{"layer":"Via1"}]'; do
  for status in ok ok_partial; do
    name=partial-malformed-$((count += 1))
    run_worker "$name" 0 STATUS="$status" SKIPPED="$rules"
    check_route "$name" lef_rule_skips
    jq -e '.checks[] | select(.name == "lef_rule_skips") | .malformed' "$scratch/$name/check.json" > /dev/null
  done
done
run_worker partial-coverage 0 STATUS=ok
sed -i 's/^{/{"lef_rule_coverage":42,/' build/pnr/place-and-route.json
check_route partial-coverage lef_rule_skips
# A response that did not finish fails on its status; its rules are not judged.
check_route failed-status response
[[ $(skipped failed-status) == lef_rule_skips ]]

# The reproduction pass: the job hands klt a committed report, keeps the
# comparison and the fresh report, and exits as klt does.
rerun_line='place-and-route flow/place-and-route.json --pdk gf180mcuD --backend local --check records/report.json --rerun --format json'
job_args=(--check records/report.json)
for name in rerun rerun-drifted rerun-unmatched; do
  mkdir -p "$scratch/$name/records"
  cp "$scratch/partial/build/pnr/place-and-route.json" "$scratch/$name/records/report.json"
done
run_worker rerun 0 STATUS=ok_partial SKIPPED="$(lef_rules "${eol[@]}")"
grep -qxF "$rerun_line" klt-args
jq -e '.mode == "rerun" and .status == "match" and .drift == []' build/pnr/place-and-route.check.json > /dev/null
cmp <(jq -S .fresh build/pnr/place-and-route.check.json) <(jq -S . build/pnr/place-and-route.json)
grep -qF 'check: status match, 0 drifted field(s) against records/report.json' build/pnr/job.log
grep -qxF "$(sha256sum records/report.json)" build/pnr/environment.txt
(cd build/pnr/klt && sha256sum --quiet -c ../artifacts.sha256)
check_route rerun -
# A lost digest list fails a job that announced it, so it cannot hide a file
# changed at its own size. Without the announcement, the comparison tells.
sed -i 's/fixture/Fixture/' build/pnr/klt/jpeg_codec_top.gds
check_route rerun worker_digests
rm build/pnr/artifacts.sha256
check_route rerun worker_digests
sed -i '/^artifact digests: /d' build/pnr/environment.txt
check_route rerun worker_digests
run_worker rerun-drifted 3 CHECK_STATUS=drifted
grep -qF 'check: status drifted, 1 drifted field(s) against records/report.json' build/pnr/job.log
jq -e '.status == "ok"' build/pnr/place-and-route.json > /dev/null
[[ -s build/pnr/klt/jpeg_codec_top.gds && -s build/pnr/artifacts.sha256 ]]
# Exit 0 is not a match unless the comparison says so.
run_worker rerun-unmatched 1 CHECK_STATUS=drifted CHECK_RC=0
grep -q 'klt exited 0 without a matching rerun comparison' build/pnr/job.log
# No report in the source, or one that is not a report: refused before klt runs.
job_args=(--check records/absent.json)
run_worker rerun-absent 2
mkdir -p "$scratch/rerun-empty/records"
echo '[]' > "$scratch/rerun-empty/records/absent.json"
run_worker rerun-empty 2
for name in rerun-absent rerun-empty; do
  [[ ! -e "$scratch/$name/invoked" ]]
  grep -qF 'refused: --check records/absent.json is not a place-and-route report in the source' \
    "$scratch/$name/build/pnr/job.log"
done
# klt would compare a report from another release, or one that names none, and
# could call it a match.
job_args=(--check records/report.json)
for name in rerun-other-klt rerun-no-klt; do
  mkdir -p "$scratch/$name/records"
  edit='del(.provenance.klt_version)'
  [[ $name == rerun-no-klt ]] || edit='.provenance.klt_version = "0.10.13"'
  jq "$edit" "$scratch/partial/build/pnr/place-and-route.json" > "$scratch/$name/records/report.json"
  run_worker "$name" 2
  [[ ! -e klt-invoked ]]
  grep -qF 'refused: --check records/report.json does not name the pinned klt 0.10.18' build/pnr/job.log
done
job_args=(--check '')
run_worker rerun-blank 2
[[ ! -e klt-invoked ]]
job_args=(--check)
run_worker rerun-usage 2
job_args=(--rerun records/report.json)
run_worker rerun-flag 2
[[ ! -e "$scratch/rerun-usage/klt-invoked" && ! -e "$scratch/rerun-flag/klt-invoked" ]]
job_args=()
[[ ! -e $bound && -z $(git -C "$submit_repo" status --porcelain) ]]
mkdir -p "$(dirname "$bound")"
echo stale > "$bound"
echo '// uncommitted synthesis' >> "$src"
check_route good -
[[ $(cat "$bound") == stale ]]

# Reject each independent claim about the bound bytes.
good="$scratch/good/build/pnr"
stale_sha=$(sha256sum "$bound" | cut -d' ' -f1)
cp "$good/place-and-route.json" "$scratch/good-response.json"
jq --arg hash "sha256:$stale_sha" '.provenance.input.content_hash = $hash' \
  "$scratch/good-response.json" > "$good/place-and-route.json"
check_route good netlist_is_committed
mv "$scratch/good-response.json" "$good/place-and-route.json"
cp "$good/environment.txt" "$scratch/good-environment.txt"
sed -i "s/^$expected_bound_sha /$stale_sha /" "$good/environment.txt"
check_route good worker_inputs
mv "$scratch/good-environment.txt" "$good/environment.txt"
mkdir -p "$scratch/checker/bin"
cat > "$scratch/checker/bin/python3" <<'EOF'
#!/usr/bin/env bash
touch "${CHECKER_INVOKED:?}"
EOF
chmod +x "$scratch/checker/bin/python3"
for pin in 'pin="0.10.18"' 0.10..18 absent; do
  if [[ $pin == absent ]]; then rm "$flow/route-klt.version"
  else printf '%s\n' "$pin" > "$flow/route-klt.version"; fi
  rc=0
  PATH="$scratch/checker/bin:$PATH" CHECKER_INVOKED="$scratch/checker/invoked" \
    bash "$flow/check-route.sh" "$scratch/good/build/pnr" \
    > "$scratch/checker/out" 2> "$scratch/checker/err" || rc=$?
  [[ $rc == 2 && ! -s "$scratch/checker/out" && ! -e "$scratch/checker/invoked" ]] \
    || { echo "checker reached Python or exited $rc for pin '$pin'" >&2; exit 1; }
  grep -qF 'missing or invalid klt pin in' "$scratch/checker/err"
  grep -qF '/route-klt.version' "$scratch/checker/err"
done
# The accepted skips are the checkout's too: without a readable list there is
# no verdict, rather than one that accepts nothing or everything.
git -C "$submit_repo" restore flow/route-klt.version
for skips in absent '{"accepted":[{"layer":"Via1"}]}' '[]'; do
  if [[ $skips == absent ]]; then rm "$flow/route-lef-rule-skips.json"
  else printf '%s\n' "$skips" > "$flow/route-lef-rule-skips.json"; fi
  rc=0
  PATH="$scratch/checker/bin:$PATH" CHECKER_INVOKED="$scratch/checker/invoked" \
    bash "$flow/check-route.sh" "$scratch/good/build/pnr" \
    > "$scratch/checker/out" 2> "$scratch/checker/err" || rc=$?
  [[ $rc == 2 && ! -s "$scratch/checker/out" && ! -e "$scratch/checker/invoked" ]] \
    || { echo "checker reached Python or exited $rc for skips '$skips'" >&2; exit 1; }
  grep -qF 'missing or invalid accepted-skips list in' "$scratch/checker/err"
done
git -C "$submit_repo" restore flow/route-lef-rule-skips.json
# The checker compares the response with its checkout's pin, not a literal.
echo 0.99.0 > "$flow/route-klt.version"
rc=0
bash "$flow/check-route.sh" "$scratch/good/build/pnr" > "$scratch/checker/out" || rc=$?
[[ $rc == 1 ]]
jq -e '([.checks[] | select(.status == "fail") | .name] == ["klt_pin"])
  and ([.checks[] | select(.name == "klt_pin") | .expected] == ["0.99.0"])' \
  "$scratch/checker/out" > /dev/null
git -C "$submit_repo" restore flow/route-klt.version
run_worker no-cell 0 NOCELL=1
check_route no-cell sdf_sram_arcs
run_worker no-arcs 0 NOARCS=1
check_route no-arcs sdf_sram_arcs
[[ $(arc_counts no-arcs) == '{"u_m0.u_macro":32,"u_m1.u_macro":0,"u_m2.u_macro":32}' ]]
run_worker no-lib 0 NOLIB=1
check_route no-lib sdf_macro_liberty
run_worker late-lib 0 LATELIB=1
check_route late-lib sdf_macro_liberty
run_worker other-sdf 0 SDF_TARGET=smoke_route.sdf
check_route other-sdf sdf_macro_liberty
# A response from another klt, under a worker banner that reads the pin.
run_worker old-response 0
sed -i 's/"klt_version":"0.10.18"/"klt_version":"0.10.0"/' "$scratch/old-response/build/pnr/place-and-route.json"
check_route old-response klt_pin
# A cut tail leaves every SRAM cell intact.
run_worker cut-sdf 0
truncate -s -2 "$scratch/cut-sdf/build/pnr/klt/jpeg_codec_top_route.sdf"
check_route cut-sdf sdf_sram_arcs,worker_digests,worker_sizes
# The same size with other bytes is caught by the digests alone.
printf ' \n' >> "$scratch/cut-sdf/build/pnr/klt/jpeg_codec_top_route.sdf"
check_route cut-sdf sdf_sram_arcs,worker_digests
truncate -s -2 "$scratch/cut-sdf/build/pnr/klt/jpeg_codec_top_route.sdf"
# A job from before the worker wrote either listing skips both.
rm "$scratch/cut-sdf/build/pnr/klt-files.txt" "$scratch/cut-sdf/build/pnr/artifacts.sha256"
check_route cut-sdf sdf_sram_arcs,worker_digests
sed -i '/^artifact digests: /d' "$scratch/cut-sdf/build/pnr/environment.txt"
check_route cut-sdf sdf_sram_arcs
[[ $(skipped cut-sdf) == worker_digests,worker_sizes ]]
# What an interrupted job leaves: an opened, unwritten or partial response.
for partial in '' '{"status":'; do
  printf '%s' "$partial" > "$scratch/cut-sdf/build/pnr/place-and-route.json"
  rc=0
  bash "$flow/check-route.sh" "$scratch/cut-sdf/build/pnr" > "$scratch/cut-sdf/check.json" || rc=$?
  [[ $rc == 1 ]]
  jq -e '.checks[] | select(.name == "response") | .status == "fail" and has("error")' \
    "$scratch/cut-sdf/check.json" >/dev/null
done
sed -i 's/^klt: klt 0.10.18/klt: klt 0.10.0/' "$scratch/good/build/pnr/environment.txt"
check_route good klt_pin
sed -i 's/^klt: klt 0.10.0/klt: klt 0.10.18/; s/  flow\/macros\/gf180-sram\/sram_256x32.gds$/  flow\/macros\/gf180-sram\/other.gds/' \
  "$scratch/good/build/pnr/environment.txt"
check_route good worker_inputs
rm "$scratch/good/build/pnr/environment.txt"
check_route good -
[[ $(skipped good) == worker_inputs ]]
rm "$scratch/good/build/pnr/klt/jpeg_codec_top_route.sdf"
check_route good artifact.sdf,worker_digests,worker_sizes
[[ $(skipped good) == sdf_sram_arcs,worker_inputs ]]

export REPO_SCRIPT_SUBMIT="$scratch/submit.py" REPO_SCRIPT_OUT="$scratch/collections"
export PDK_ROOT="$scratch/no-pdk"
cat > "$REPO_SCRIPT_SUBMIT" <<'EOF'
import hashlib
import sys
import tarfile
from pathlib import Path

if "--tarball" in sys.argv:
    out = Path(sys.argv[sys.argv.index("--out") + 1])
    out.mkdir(parents=True, exist_ok=True)
    (out / "submitted-args").write_text(" ".join(sys.argv[1:]))
    source = Path(sys.argv[sys.argv.index("--tarball") + 1])
    with tarfile.open(source) as archive:
        request = archive.extractfile("flow/place-and-route.json").read()
        version = archive.extractfile("flow/route-klt.version").read()
        bound = archive.extractfile("flow/netlist-pnr/jpeg_codec_top_pnr.v").read()
        assert "flow/netlist/jpeg_codec_top_synth.v" not in archive.getnames()
        assert "flow/bind-sram.sh" not in archive.getnames()
        assert archive.getmember("flow/read-route-klt.sh").isfile()
    (out / "submitted-request.sha").write_text(hashlib.sha256(request).hexdigest())
    (out / "submitted-bound.sha").write_text(hashlib.sha256(bound).hexdigest())
    (out / "submitted-version").write_text(version.decode())
    (out / "submitted-archive.sha").write_text(hashlib.sha256(source.read_bytes()).hexdigest())
    if "--shard" in sys.argv:
        shard = sys.argv[sys.argv.index("--shard") + 1]
        flag, _, report = shard.partition(" ")
        assert flag == "--check" and " " not in report, shard
        with tarfile.open(source) as archive:
            reference = archive.extractfile(report).read()
        (out / "submitted-shard").write_text(shard)
        (out / "submitted-report.sha").write_text(hashlib.sha256(reference).hexdigest())
    print("rs-stub-0000000-abcdef0")
    sys.exit(0)

group = sys.argv[sys.argv.index("--collect") + 1]
out = Path(sys.argv[sys.argv.index("--out") + 1])
assert out.parent.name == group and not any(out.iterdir())
files = out / "s00/files/build/pnr/klt"
files.mkdir(parents=True)
(out / "group.json").write_text(group)
if group == "rs-B" or (out.parent / "first").exists():
    sys.exit(1)
(out.parent / "first").touch()
(files / "jpeg_codec_top.gds").write_text("fixture")
EOF
cat > "$scratch/bin/uv" <<'EOF'
#!/usr/bin/env bash
set -eu
printf '%s\n' "$*" > "${UV_ARGS:?}"
if [[ ${UV_RC:-0} != 0 ]]; then exit "$UV_RC"; fi
if [[ -n ${UV_REAL:-} ]]; then exec "$UV_REAL" "$@"; fi
request=${@: -2:1}
sha256sum "$request" | cut -d' ' -f1 > "$UV_ARGS.request.sha"
netlist=$(jq -er .netlist "$request")
if [[ ! -f $(dirname "$request")/$netlist ]]; then
  echo "missing netlist in payload: $netlist" >&2
  exit 1
fi
sha256sum "$(dirname "$request")/$netlist" | cut -d' ' -f1 > "$UV_ARGS.bound.sha"
EOF
chmod +x "$scratch/bin/uv"
submit_args=()  # options between --submit and --dry-run in the next submit_dry
submit_dry() {
  (cd "$submit_repo" && env PDK_ROOT="$scratch/pdk" UV_ARGS="$scratch/uv-args" \
     "$@" bash flow/route-heavylong.sh --submit "${submit_args[@]}" --dry-run \
     > "$scratch/submit.out" 2> "$scratch/submit.err")
}
# The request, pin, synthesized source and ignored bound output in the checkout are all dirty.
request="$submit_repo/flow/place-and-route.json"
jq '.netlist = "uncommitted.v"' "$committed_request" > "$request"
echo 0.99.0 > "$submit_repo/flow/route-klt.version"
git -C "$submit_repo" check-ignore -q "flow/$bound_rel"
submit_dry
[[ $(cat "$scratch/uv-args.bound.sha") == "$expected_bound_sha" ]]
[[ $(cat "$REPO_SCRIPT_OUT/submitted-bound.sha") == "$expected_bound_sha" ]]
[[ $(cat "$scratch/uv-args") == "run --quiet --no-project --with klayout-tools==0.10.18 python3 $submit_repo/flow/preflight-route.py flow/place-and-route.json gf180mcuD" ]]
grep -qF -- "--commit $commit " "$REPO_SCRIPT_OUT/submitted-args"
grep -qF -- "--pip klayout-tools==0.10.18 " "$REPO_SCRIPT_OUT/submitted-args"
grep -qF -- "--needs pdk:gf180mcuD " "$REPO_SCRIPT_OUT/submitted-args"
[[ $(cat "$REPO_SCRIPT_OUT/submitted-version") == 0.10.18 ]]
expected_sha=$(sha256sum "$committed_request" | cut -d' ' -f1)
[[ $(cat "$scratch/uv-args.request.sha") == "$expected_sha" ]]
[[ $(cat "$REPO_SCRIPT_OUT/submitted-request.sha") == "$expected_sha" ]]
archive_sha=$(cat "$REPO_SCRIPT_OUT/submitted-archive.sha")
grep -qF "source.tar.gz sha256 $archive_sha " "$scratch/submit.err"
[[ ! -e "$REPO_SCRIPT_OUT/submitted-shard" ]]

# The reproduction pass carries a committed report of HEAD's bound netlist, and
# names it to the worker. Anything else is refused before preflight and upload.
records="$submit_repo/flow/records/r1"
mkdir -p "$records"
commit_report() {  # $1 = file under flow/records/r1, $2 = status, $3 = netlist sha256, $4 = klt ("" for none)
  jq -n --arg status "$2" --arg hash "sha256:$3" --arg klt "${4-0.10.18}" \
    '{status: $status, stage_reached: "route", provenance: ({input: {content_hash: $hash}}
      + if $klt == "" then {} else {klt_version: $klt} end)}' \
    > "$records/$1"
  git -C "$submit_repo" add -f -- "flow/records/r1/$1"
  git -C "$submit_repo" -c user.name=Fixture -c user.email=fixture@example.invalid \
    -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qm "Report $1" -- "flow/records/r1/$1"
}
commit_report place-and-route.json ok_partial "$expected_bound_sha"
commit_report failed.json failed "$expected_bound_sha"
commit_report other-netlist.json ok "$stale_sha"
commit_report old-klt.json ok "$expected_bound_sha" 0.10.13
commit_report no-klt.json ok "$expected_bound_sha" ''
# The checkout's uncommitted pin, which is not the one packaged.
commit_report dirty-klt.json ok "$expected_bound_sha" 0.99.0
[[ $(cat "$flow/route-klt.version") == 0.99.0 ]]
echo '{"status":"ok","stage_reached":"route"}' > "$records/uncommitted.json"
submit_args=(--check flow/records/r1/place-and-route.json)
submit_dry
[[ $(cat "$REPO_SCRIPT_OUT/submitted-shard") == '--check flow/records/r1/place-and-route.json' ]]
[[ $(cat "$REPO_SCRIPT_OUT/submitted-report.sha") \
  == "$(sha256sum "$records/place-and-route.json" | cut -d' ' -f1)" ]]
[[ $(cat "$REPO_SCRIPT_OUT/submitted-bound.sha") == "$expected_bound_sha" ]]
grep -qF ' flow/records/r1/place-and-route.json flow/netlist-pnr/jpeg_codec_top_pnr.v' "$scratch/submit.err"
refuse_check() {  # $1 = expected exit, $2 = stderr text, rest = options after --submit
  local expected=$1 text=$2 rc=0
  shift 2
  submit_args=("$@")
  rm -f "$REPO_SCRIPT_OUT/submitted-args" "$scratch/uv-args"
  submit_dry || rc=$?
  [[ $rc == "$expected" && ! -e "$REPO_SCRIPT_OUT/submitted-args" && ! -e "$scratch/uv-args" ]] \
    || { echo "submitter reached uv or the fleet, or exited $rc, for: $*" >&2; exit 1; }
  grep -qF -- "$text" "$scratch/submit.err"
}
refuse_check 2 'is not a file committed at' --check flow/records/r1/uncommitted.json
refuse_check 2 'is not a file committed at' --check flow/records/r1/../r1/place-and-route.json
refuse_check 2 'is not a file committed at' --check flow/records/r1
refuse_check 2 'is not a file committed at' --check "$records/place-and-route.json"
refuse_check 2 'is not a response that reached route' --check flow/records/r1/failed.json
refuse_check 2 'is not a response that reached route' --check flow/place-and-route.json
refuse_check 2 'was routed from another netlist' --check flow/records/r1/other-netlist.json
refuse_check 2 'was routed on klt 0.10.13, not the pinned 0.10.18' --check flow/records/r1/old-klt.json
refuse_check 2 'was routed on klt (none named), not the pinned 0.10.18' --check flow/records/r1/no-klt.json
refuse_check 2 'was routed on klt 0.99.0, not the pinned 0.10.18' --check flow/records/r1/dirty-klt.json
# A bare --check takes the next word as its report; an option is not a path.
refuse_check 2 '--check --dry-run is not a file committed at' --check
refuse_check 2 '--submit [--check REPORT] [--dry-run]' --check ''
refuse_check 2 '--submit [--check REPORT] [--dry-run]' \
  --check flow/records/r1/place-and-route.json --check flow/records/r1/place-and-route.json
refuse_check 2 '--submit [--check REPORT] [--dry-run]' --dry-run
refuse_check 2 '--submit [--check REPORT] [--dry-run]' --rerun
submit_args=()
rm "$REPO_SCRIPT_OUT/"submitted-{shard,report.sha}
submit_dry
[[ -s "$REPO_SCRIPT_OUT/submitted-args" && ! -e "$REPO_SCRIPT_OUT/submitted-shard" ]]

# Preflight and --needs take the variant from the committed pin, even when the
# checkout's pin and the caller's PDK differ and PDK_ROOT is relative.
commit_pin() {
  git -C "$submit_repo" -c user.name=Fixture -c user.email=fixture@example.invalid \
    -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qm "$1" -- flow/pdk.env
}
sed -i 's/^export PDK=.*/export PDK=gf180mcuC/' "$flow/pdk.env"
commit_pin "Staged PDK variant"
cp "$root/flow/pdk.env" "$flow/pdk.env"
submit_dry PDK=gf180mcuA PDK_ROOT=../pdk
[[ $(cat "$scratch/uv-args") == *" flow/place-and-route.json gf180mcuC" ]]
grep -qF -- "--needs pdk:gf180mcuC " "$REPO_SCRIPT_OUT/submitted-args"
commit_pin "Restore PDK variant"

# A refused preflight, an off-pin PDK, or an unpackaged input never submits.
rm "$REPO_SCRIPT_OUT/"submitted-{args,request.sha,archive.sha,bound.sha}
rc=0
submit_dry UV_RC=1 || rc=$?
[[ $rc == 1 && ! -e "$REPO_SCRIPT_OUT/submitted-args" ]]
rc=0
submit_dry PDK_ROOT="$scratch/no-pdk" || rc=$?
[[ $rc == 2 && ! -e "$REPO_SCRIPT_OUT/submitted-args" ]]
# A committed source the binder refuses must stop before preflight and upload.
git -C "$submit_repo" restore flow/place-and-route.json flow/route-klt.version
echo 'module jpeg_codec_top; endmodule' > "$src"
commit_fixture "No SRAM instantiation"
rm "$scratch/uv-args"
rc=0
submit_dry || rc=$?
[[ $rc == 2 && ! -e "$scratch/uv-args" && ! -e "$REPO_SCRIPT_OUT/submitted-args" ]]
grep -qF 'expected exactly 1 gf180_sram_256x32 instantiation' "$scratch/submit.err"
git -C "$submit_repo" restore --source="$commit" flow/netlist/jpeg_codec_top_synth.v

jq '.netlist = "outside.v"' "$committed_request" > "$request"
cp "$scratch/worker-netlist/jpeg_codec_top_pnr.v" "$flow/outside.v"
commit_fixture "Request uses an unpackaged netlist"
rc=0
submit_dry || rc=$?
[[ $rc == 1 && ! -e "$REPO_SCRIPT_OUT/submitted-args" ]]
grep -qF 'missing netlist in payload: outside.v' "$scratch/submit.err"

rm -f "$REPO_SCRIPT_OUT/"submitted-{args,version} "$scratch/uv-args"
version_file="$submit_repo/flow/route-klt.version"
for pin in 'pin="0.10.18"' 0.10..18 '' absent; do
  case "$pin" in
    absent) rm "$version_file" ;;
    '') : > "$version_file" ;;
    *) printf '%s\n' "$pin" > "$version_file" ;;
  esac
  commit_fixture "Invalid klt pin: $pin"
  cp "$root/flow/route-klt.version" "$version_file"
  rc=0
  submit_dry || rc=$?
  [[ $rc == 2 && ! -e "$REPO_SCRIPT_OUT/submitted-args" && ! -e "$scratch/uv-args" ]] \
    || { echo "submitter reached uv or the fleet, or exited $rc for pin '$pin'" >&2; exit 1; }
  if [[ $pin == absent ]]; then
    grep -qF 'missing flow/route-klt.version at commit' "$scratch/submit.err"
  else
    grep -qF 'missing or invalid klt pin in the packaged flow/route-klt.version' "$scratch/submit.err"
  fi
done
commit_fixture "Restore the klt pin"

if [[ -n $real_uv ]]; then
  # These refusals precede PDK resolution. Use the real pin with the fake deck.
  rc=0
  submit_dry UV_REAL="$real_uv" || rc=$?
  [[ $rc == 1 && ! -e "$REPO_SCRIPT_OUT/submitted-args" ]]
  grep -qF 'netlist not found: outside.v' "$scratch/submit.err"

  jq '.pdk.rebuild_corners = ["tt_025C_3v30"]' "$committed_request" > "$request"
  commit_fixture "Conflicting corner selectors"
  rc=0
  submit_dry UV_REAL="$real_uv" || rc=$?
  [[ $rc == 1 && ! -e "$REPO_SCRIPT_OUT/submitted-args" ]]
  grep -qF 'request.pdk.rebuild_corners and request.pdk.corner are mutually exclusive' "$scratch/submit.err"

  jq '.outputs.dir = "netlist-pnr"' "$committed_request" > "$request"
  commit_fixture "Output points to a populated input directory"
  rc=0
  submit_dry UV_REAL="$real_uv" || rc=$?
  [[ $rc == 1 && ! -e "$REPO_SCRIPT_OUT/submitted-args" ]]
  grep -qF 'heavylong requires the default outputs.dir' "$scratch/submit.err"
fi
rm "$version_file"
collect() {
  bash "$submit_repo/flow/route-heavylong.sh" --collect "$1" 0
}
collect rs-A
for group in rs-B rs-A; do
  rc=0
  collect "$group" || rc=$?
  [[ $rc == 1 ]]
done
[[ $(find "$REPO_SCRIPT_OUT" -name group.json | wc -l) == 3 ]]
[[ $(find "$REPO_SCRIPT_OUT" -name jpeg_codec_top.gds | wc -l) == 1 ]]
rc=0
collect .. || rc=$?
[[ $rc == 2 ]]
