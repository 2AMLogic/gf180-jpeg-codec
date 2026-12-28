#!/usr/bin/env bash
# Check a codec route output directory against what issue #31 claims of it.
#
#   flow/check-route.sh DIR
#
# DIR is a `klt place-and-route` output directory: the response
# `place-and-route.json`, the worker's `environment.txt` when a fleet job
# produced it, and `klt/` holding the artifacts -- either a fresh
# collection's `s00/files/build/pnr` or a record's copy of one. The check is
# read-only. It prints a JSON summary and exits 0 when every check passes,
# 1 when one fails (the summary names it) and 2 on misuse.
#
# What it verifies, read from the committed request rather than hardcoded:
# - the response: `status: ok`, `stage_reached: route`, `power.pdn: true`,
#   PDK `gf180mcuD`;
# - the five routed artifacts the response names (GDS, DEF, Verilog, SPEF,
#   SDF) are under `klt/` by file name and not empty;
# - the SDF was produced with the macro timing loaded: every stage script
#   that `write_sdf`s also `read_liberty`s each `macros[].lib` the request
#   declares for its corner;
# - the SDF carries `IOPATH` arcs from `CLK` to `Q` on every declared macro
#   instance (klt writes `-divider .`, so `u_m0/u_macro` is `u_m0.u_macro`);
# - the klt that ran is the pin `route-heavylong.sh` installs;
# - the response's `provenance.input` is the committed bound netlist and,
#   with `environment.txt`, the request, netlist and SRAM views the worker
#   hashed are the committed ones.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
dir="${1:-}"
if [ $# -gt 1 ] || [ -z "$dir" ] || [ ! -d "$dir" ] || [ ! -f "$dir/place-and-route.json" ]; then
  sed -n '3,5p' "$0" | sed 's/^# //' >&2
  exit 2
fi
pin=$(sed -n 's/.*--pip klayout-tools==\([0-9][0-9A-Za-z.]*\).*/\1/p' "$here/route-heavylong.sh")
python3 - "$dir" "$here" "$pin" <<'PY'
import hashlib, json, os, re, sys

out, flow, pin = sys.argv[1:4]
request = json.load(open(os.path.join(flow, "place-and-route.json")))
top = request["hdl_toplevel"]
corner = request["pdk"]["corner"]
libs = {os.path.basename(m["lib"][corner]) for m in request["macros"]}
instances = [m["instance"].replace("/", ".") for m in request["macros"]]

checks, facts = [], {}


def check(name, ok, **detail):
    checks.append({"name": name, "status": "pass" if ok else "fail", **detail})


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


response = json.load(open(os.path.join(out, "place-and-route.json")))
provenance = response.get("provenance") or {}
check("response",
      response.get("status") == "ok" and response.get("stage_reached") == "route"
      and (response.get("power") or {}).get("pdn") is True
      and (provenance.get("pdk") or {}).get("name") == "gf180mcuD",
      response_status=response.get("status"), stage_reached=response.get("stage_reached"),
      power_pdn=(response.get("power") or {}).get("pdn"),
      pdk=(provenance.get("pdk") or {}).get("name"))

klt_dir = os.path.join(out, "klt")


def leaf(path):
    return path.get("path") if isinstance(path, dict) else path


artifacts = {}
for key, path in (("gds", response.get("gds_path")), ("def", response.get("def_path")),
                  ("verilog", response.get("verilog_path")),
                  ("spef", (response.get("spef_sta") or {}).get("spef_path")),
                  ("sdf", (response.get("spef_sta") or {}).get("sdf_path"))):
    path = leaf(path)
    name = os.path.basename(path) if path else None
    local = os.path.join(klt_dir, name) if name else None
    size = os.path.getsize(local) if local and os.path.isfile(local) else 0
    artifacts[key] = {"path": name, "bytes": size}
    if size:
        artifacts[key]["sha256"] = sha256(local)
    check(f"artifact.{key}", size > 0, **artifacts[key])
facts["artifacts"] = artifacts

scripts = []
for name in sorted(os.listdir(klt_dir)) if os.path.isdir(klt_dir) else []:
    if not name.endswith(".tcl"):
        continue
    with open(os.path.join(klt_dir, name), errors="replace") as f:
        text = f.read()
    if re.search(r"^\s*write_sdf\b", text, re.M):
        read = {os.path.basename(p.strip('"{}')) for p in re.findall(r"^\s*read_liberty\s+.*?(\S+)\s*$", text, re.M)}
        scripts.append({"script": name, "macro_libs": sorted(read & libs)})
check("sdf_macro_liberty", bool(scripts) and all(s["macro_libs"] == sorted(libs) for s in scripts),
      expected=sorted(libs), scripts=scripts)

arcs = {}


def atoms(node):
    return [a for item in node for a in atoms(item)] if isinstance(node, list) else [node]


def lists(node):
    if isinstance(node, list):
        yield node
        for item in node:
            yield from lists(item)


def instance_cell(block):
    """The CELL's nested lists when it is one of the macro instances, else None."""
    head = "".join(block[:40])
    m = re.search(r"\(\s*INSTANCE\s+([^\s()]+)", head)
    if not m or m[1].strip('"').replace("\\", "") not in instances:
        return None
    root, stack = [], []
    for token in re.findall(r'\(|\)|"[^"]*"|[^\s()"]+', "".join(block).replace("\\", "")):
        if token == "(":
            stack.append([])
        elif token == ")":
            if not stack:
                break
            node = stack.pop()
            (stack[-1] if stack else root).append(node)
        elif stack:
            stack[-1].append(token.strip('"'))
    return m[1].strip('"').replace("\\", ""), root


sdf = os.path.join(klt_dir, artifacts["sdf"]["path"] or "")
if os.path.isfile(sdf) and os.path.getsize(sdf):
    depth, block, base = 0, None, 0
    with open(sdf, errors="replace") as f:
        for line in f:
            if block is None and re.match(r"\s*\(CELL\b", line):
                block, base = [], depth
            if block is not None:
                if len(block) < 40:
                    block.append(line)
                depth += line.count("(") - line.count(")")
                if depth == base:
                    found = instance_cell(block)
                    block = None
                    if not found:
                        continue
                    inst, cell = found
                    count = 0
                    for node in lists(cell):
                        if node and node[0] == "IOPATH":
                            ports = [a for a in atoms(node)[1:] if not re.fullmatch(r"\d*:\d*:\d*", a)]
                            if "CLK" in ports and any(p.startswith("Q") for p in ports[ports.index("CLK") + 1:]):
                                count += 1
                    arcs[inst] = count
            else:
                depth += line.count("(") - line.count(")")
    check("sdf_sram_arcs", all(arcs.get(i, 0) > 0 for i in instances), clk_to_q_iopaths=arcs)

env_path = os.path.join(out, "environment.txt")
env = open(env_path, errors="replace").read() if os.path.isfile(env_path) else ""
version = re.search(r"^klt: klt (\S+)", env, re.M)
facts["klt"] = version[1] if version else provenance.get("klt_version")
check("klt_pin", bool(pin) and facts["klt"] == pin, expected=pin or None)

netlist_hash = sha256(os.path.join(flow, "netlist-pnr", f"{top}_pnr.v"))
check("netlist_is_committed",
      (provenance.get("input") or {}).get("content_hash") == f"sha256:{netlist_hash}",
      netlist_sha256=netlist_hash)

if env:
    committed = {}
    for rel in ["place-and-route.json", "netlist-pnr/jpeg_codec_top_pnr.v"] + sorted(
            f"macros/gf180-sram/{n}" for n in os.listdir(os.path.join(flow, "macros", "gf180-sram"))):
        committed[rel] = sha256(os.path.join(flow, rel))
    recorded = {(path[5:] if path.startswith("flow/") else path): digest
                for digest, path in re.findall(r"^([0-9a-f]{64})\s+(\S+)$", env, re.M)}
    facts["input_sha256"] = committed
    check("worker_inputs", all(recorded.get(rel) == digest for rel, digest in committed.items()),
          recorded={rel: recorded.get(rel) for rel in committed})

facts.update({
    "top": top,
    "engine_version": response.get("engine_version"),
    "threads": (response.get("environment") or {}).get("threads"),
    "timing_status": response.get("timing_status"),
    "worst_setup_slack_ns": response.get("worst_setup_slack_ns"),
    "route_drc_violation_count": response.get("route_drc_violation_count"),
    "detailed_route": (response.get("congestion") or {}).get("detailed_route"),
})
print(json.dumps({"dir": out, "status": "pass" if all(c["status"] == "pass" for c in checks) else "fail",
                  "checks": checks, "facts": facts}, indent=1, sort_keys=True))
sys.exit(0 if all(c["status"] == "pass" for c in checks) else 1)
PY
