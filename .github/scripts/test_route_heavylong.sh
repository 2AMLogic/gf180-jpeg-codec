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
        printf ' (CELL\n  (CELLTYPE "sram_256x32")\n  (INSTANCE %s.u_macro)\n' "$inst"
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
    printf '{"status":"ok","stage_reached":"route","power":{"pdn":true},"provenance":{"klt_version":"%s","pdk":{"name":"gf180mcuD"},"input":{"content_hash":"sha256:%s"}},"gds_path":{"path":"x/jpeg_codec_top.gds"},"def_path":{"path":"x/jpeg_codec_top.def"},"verilog_path":{"path":"x/jpeg_codec_top.v"},"spef_sta":{"spef_path":"x/jpeg_codec_top_route.spef","sdf_path":"x/jpeg_codec_top_route.sdf"}}\n' "${VERSION:-0.10.18}" "$net"
    exit "${ROUTE_RC:-0}"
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
   "$root/flow/"{route-job.sh,read-route-klt.sh,route-klt.version,pdk.env,place-and-route.json} "$flow/"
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
  env "$@" bash flow/route-job.sh || rc=$?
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
[[ $(awk '{print $4}' build/pnr/timeline.log | sort | tr '\n' ' ') \
  == "./jpeg_codec_top.def ./jpeg_codec_top.gds ./jpeg_codec_top.v ./jpeg_codec_top_route.sdf ./jpeg_codec_top_route.spef ./pnr_jpeg_codec_top_route_spef.tcl " ]]
[[ $(awk 'NF != 4 || $1 !~ /^20[0-9]{2}-/' build/pnr/timeline.log | wc -l) == 0 ]]
[[ ! -e build/pnr/process.log ]]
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
run_worker failed-route 7 ROUTE_RC=7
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
check_route good -
[[ $(arc_counts good) == '{"u_m0.u_macro":32,"u_m1.u_macro":32,"u_m2.u_macro":32}' ]]
[[ -z $(skipped good) ]]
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
check_route cut-sdf sdf_sram_arcs,worker_sizes
rm "$scratch/cut-sdf/build/pnr/klt-files.txt"
check_route cut-sdf sdf_sram_arcs
[[ $(skipped cut-sdf) == worker_sizes ]]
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
check_route good artifact.sdf,worker_sizes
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
submit_dry() {
  (cd "$submit_repo" && env PDK_ROOT="$scratch/pdk" UV_ARGS="$scratch/uv-args" \
     "$@" bash flow/route-heavylong.sh --submit --dry-run \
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
