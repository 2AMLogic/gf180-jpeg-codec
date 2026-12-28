#!/usr/bin/env bash
# Exercise the worker and collector with local fixtures, without fleet access.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
export PATH="$scratch/bin:$PATH" PDK_ROOT="$scratch/pdk"
mkdir -p "$scratch/bin" "$PDK_ROOT/gf180mcuD"
sed -n 's/^export OPEN_PDKS_REV=/open_pdks /p' "$root/flow/pdk.env" > "$PDK_ROOT/gf180mcuD/SOURCES"
cat > "$scratch/bin/klt" <<'EOF'
#!/usr/bin/env bash
set -eu
case "$1" in
  --version) echo "klt ${VERSION:-0.10.13}" ;;
  pdk) exit 0 ;;
  place-and-route)
    touch invoked
    mkdir -p flow/.klt/place-and-route
    cd flow/.klt/place-and-route
    for file in jpeg_codec_top.{gds,def,v} jpeg_codec_top_route.{spef,sdf} route.odb; do
      echo fixture > "$file"
    done
    if [[ -n ${EMPTY:-} ]]; then : > "$EMPTY"; fi
    echo '{"status":"ok","stage_reached":"route","power":{"pdn":true}}'
    exit "${ROUTE_RC:-0}"
    ;;
esac
EOF
cat > "$scratch/bin/tar" <<'EOF'
#!/usr/bin/env bash
if [[ ${FAIL_COPY:-} == yes && $1 == -xf ]]; then exit 1; fi
exec /bin/tar "$@"
EOF
chmod +x "$scratch/bin/"*

run_worker() {
  local name=$1 expected=$2 rc=0
  shift 2
  mkdir -p "$scratch/$name/flow"
  cd "$scratch/$name"
  cp "$root/flow/pdk.env" flow/
  ln -s "$root/flow/"{place-and-route.json,netlist-pnr,macros} flow/
  env "$@" bash "$root/flow/route-job.sh" || rc=$?
  [[ $rc == "$expected" ]] || { echo "$name exited $rc, expected $expected" >&2; exit 1; }
}

run_worker stale 2 VERSION=0.10.0
[[ ! -e invoked ]]
run_worker good 0
[[ -s build/pnr/klt/jpeg_codec_top_route.sdf && ! -e build/pnr/klt/route.odb ]]
run_worker failed-copy 1 FAIL_COPY=yes
[[ -s flow/.klt/place-and-route/jpeg_codec_top.gds && ! -e build/pnr/klt/jpeg_codec_top.gds ]]
run_worker empty 1 EMPTY=jpeg_codec_top_route.sdf
run_worker failed-route 7 ROUTE_RC=7

export REPO_SCRIPT_SUBMIT="$scratch/submit.py" REPO_SCRIPT_OUT="$scratch/collections"
export PDK_ROOT="$scratch/no-pdk"
cat > "$REPO_SCRIPT_SUBMIT" <<'EOF'
import sys
from pathlib import Path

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
collect() {
  bash "$root/flow/route-heavylong.sh" --collect "$1" 0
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
