#!/usr/bin/env bash
# Check a codec route output directory against what issue #31 claims of it.
#
#   flow/check-route.sh DIR
#
# DIR is a `klt place-and-route` output directory: the response
# `place-and-route.json`, the worker's `environment.txt` when a fleet job
# produced it, and `klt/` holding the artifacts -- either a fresh
# collection's `s00/files/build/pnr` or a record's copy of one. The check is
# read-only. It prints a JSON summary and exits 0 when no check fails, 1 when
# one does (the summary names it) and 2 on misuse. A check whose input is
# absent is listed with status `skip` and its reason: read the summary for
# those before quoting a `pass`.
#
# What it verifies, read from the committed request rather than hardcoded:
# - the response: `status: ok` or `ok_partial`, `stage_reached: route`,
#   `power.pdn: true`, PDK `gf180mcuD`;
# - `ok_partial` is explained: klt reports it when OpenROAD discloses
#   technology-LEF rules it does not apply, and every rule the response lists
#   in `lef_rule_coverage.skipped_rules` is one `route-lef-rule-skips.json`
#   accepts. An `ok_partial` that lists none, or lists another, fails;
# - the five routed artifacts the response names (GDS, DEF, Verilog, SPEF,
#   SDF) are under `klt/` by file name and not empty;
# - the SDF was produced with the macro timing loaded: every stage script
#   that `write_sdf`s the response-named SDF `read_liberty`s, before that
#   write, each `macros[].lib` the request declares for its corner;
# - the artifact sizes are those the worker listed in `klt-files.txt`, and
#   their SHA-256s those it wrote to `artifacts.sha256`. A job whose
#   `environment.txt` announces that list, or that left a `--check` comparison,
#   fails without it; a job from before the list existed skips it;
# - the SDF is one complete `DELAYFILE` and carries `IOPATH` arcs from `CLK` to `Q` on every declared macro
#   instance. The routed DEF is flat, so with klt's `-divider .` the instance
#   `u_m0/u_macro` reads `u_m0\/u_macro`, a `/` inside one name; the
#   hierarchical spelling `u_m0.u_macro` is the same instance here;
# - the response's `klt_version`, and the worker's banner in `environment.txt`
#   when present, are the pin `route-heavylong.sh` installs;
# - the response's `provenance.input` matches a fresh bind of HEAD and,
#   with `environment.txt`, the worker hashes match that bind and the request
#   and SRAM views in this checkout.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
dir="${1:-}"
if [ $# -gt 1 ] || [ -z "$dir" ] || [ ! -d "$dir" ] || [ ! -f "$dir/place-and-route.json" ]; then
  sed -n '3,5p' "$0" | sed 's/^# //' >&2
  exit 2
fi
if ! pin=$(bash "$here/read-route-klt.sh" "$here/route-klt.version"); then
  echo "check-route.sh: missing or invalid klt pin in $here/route-klt.version" >&2
  exit 2
fi
if ! jq -e '.accepted | type == "array" and all(.[]; (.layer | type) == "string"
    and (.property | type) == "string")' "$here/route-lef-rule-skips.json" > /dev/null 2>&1; then
  echo "check-route.sh: missing or invalid accepted-skips list in $here/route-lef-rule-skips.json" >&2
  exit 2
fi
if ! netlist_hash=$(bash "$here/export-bound-netlist.sh" HEAD | sha256sum | cut -d' ' -f1); then
  echo "check-route.sh: could not derive the P&R netlist from HEAD" >&2
  exit 2
fi
python3 - "$dir" "$here" "$pin" "$netlist_hash" <<'PY'
import hashlib, json, os, re, sys

out, flow, pin, netlist_hash = sys.argv[1:]
request = json.load(open(os.path.join(flow, "place-and-route.json")))
top = request["hdl_toplevel"]
corner = request["pdk"]["corner"]
libs = {os.path.basename(m["lib"][corner]) for m in request["macros"]}
instances = [m["instance"].replace("/", ".") for m in request["macros"]]

checks, facts = [], {}


def check(name, ok, **detail):
    checks.append({"name": name, "status": "pass" if ok else "fail", **detail})


def skip(name, reason):
    checks.append({"name": name, "status": "skip", "reason": reason})


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


# The worker opens the response before klt starts, so an interrupted job
# leaves it empty or partial: report that, and go on to check the rest.
response, error = {}, {}
try:
    with open(os.path.join(out, "place-and-route.json"), errors="replace") as f:
        loaded = json.load(f)
    if isinstance(loaded, dict):
        response = loaded
    else:
        error = {"error": "not a JSON object"}
except ValueError as exc:
    error = {"error": f"not JSON: {exc}"}
provenance = response.get("provenance") or {}
status = response.get("status")
check("response",
      status in ("ok", "ok_partial") and response.get("stage_reached") == "route"
      and (response.get("power") or {}).get("pdn") is True
      and (provenance.get("pdk") or {}).get("name") == "gf180mcuD",
      response_status=status, stage_reached=response.get("stage_reached"),
      power_pdn=(response.get("power") or {}).get("pdn"),
      pdk=(provenance.get("pdk") or {}).get("name"), **error)

# `ok_partial` is klt's word for a finished run in which OpenROAD disclosed
# technology-LEF rules it skipped. It passes only as far as it is explained:
# at least one rule listed, and each of them accepted by name in the flow.
with open(os.path.join(flow, "route-lef-rule-skips.json")) as f:
    accepted = {(r["layer"], r["property"]) for r in json.load(f)["accepted"]}
coverage = response.get("lef_rule_coverage")
rules = coverage.get("skipped_rules") if isinstance(coverage, dict) else None
listed_rules = rules if isinstance(rules, list) else []
skipped = [(r["layer"], r["property"]) for r in listed_rules if isinstance(r, dict)
           and isinstance(r.get("layer"), str) and isinstance(r.get("property"), str)]
malformed_rules = (not isinstance(coverage, (dict, type(None)))
                   or not isinstance(rules, (list, type(None)))
                   or len(skipped) != len(listed_rules))
if status in ("ok", "ok_partial"):
    check("lef_rule_skips",
          not malformed_rules and all(rule in accepted for rule in skipped)
          and (bool(skipped) or status == "ok"),
          response_status=status, malformed=malformed_rules,
          skipped=[f"{layer} {prop}" for layer, prop in skipped],
          not_accepted=[f"{layer} {prop}" for layer, prop in skipped if (layer, prop) not in accepted])
else:
    skip("lef_rule_skips", f"the response status is {status!r}")

klt_dir = os.path.join(out, "klt")
env_path = os.path.join(out, "environment.txt")
env = open(env_path, errors="replace").read() if os.path.isfile(env_path) else ""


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

listing_path = os.path.join(out, "klt-files.txt")
if os.path.isfile(listing_path):
    with open(listing_path, errors="replace") as f:
        listed = {name: int(size) for size, name in re.findall(r"^(\d+) \./(.+)$", f.read(), re.M)}
    differ = {a["path"]: {"listed": listed.get(a["path"]), "found": a["bytes"]}
              for a in artifacts.values() if a["path"] and listed.get(a["path"]) != a["bytes"]}
    check("worker_sizes", bool(listed) and not differ, differ=differ)
else:
    skip("worker_sizes", "klt-files.txt is absent")

digests_path = os.path.join(out, "artifacts.sha256")
if os.path.isfile(digests_path):
    with open(digests_path, errors="replace") as f:
        written = dict((name, digest) for digest, name in
                       re.findall(r"^([0-9a-f]{64}) [ *](\S+)$", f.read(), re.M))
    differ = {a["path"]: {"worker": written.get(a["path"]), "found": a.get("sha256")}
              for a in artifacts.values() if a["path"] and written.get(a["path"]) != a.get("sha256")}
    check("worker_digests", bool(written) and not differ, differ=differ)
elif (re.search(r"^artifact digests: artifacts\.sha256$", env, re.M)
      or os.path.exists(os.path.join(out, "place-and-route.check.json"))):
    check("worker_digests", False, error="artifacts.sha256 is absent from a job that writes it")
else:
    skip("worker_digests", "artifacts.sha256 is absent, and nothing says the job wrote one")

sdf_name = artifacts["sdf"]["path"]
scripts = []
for name in sorted(os.listdir(klt_dir)) if os.path.isdir(klt_dir) else []:
    if not name.endswith(".tcl"):
        continue
    with open(os.path.join(klt_dir, name), errors="replace") as f:
        text = f.read()
    read, loaded_at_write = set(), []
    for line in text.splitlines():
        command = re.match(r"\s*(read_liberty|write_sdf)\s+(.*?)\s*(?:;\s*#.*)?$", line)
        if not command:
            continue
        target = os.path.basename(command[2].split()[-1].strip('"{}'))
        if command[1] == "read_liberty":
            read.add(target)
        elif target == sdf_name:
            loaded_at_write.append(read & libs)
    if loaded_at_write:
        scripts.append({"script": name, "macro_libs": sorted(set.intersection(*loaded_at_write))})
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


def clk_to_q_iopaths(block):
    """Count the CLK-to-Q IOPATH arcs in the lines of one whole CELL."""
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
    count = 0
    for node in lists(root):
        if node and node[0] == "IOPATH":
            ports = atoms(node)[1:]
            if "CLK" in ports and any(p.startswith("Q") for p in ports[ports.index("CLK") + 1:]):
                count += 1
    return count


sdf = os.path.join(klt_dir, artifacts["sdf"]["path"] or "")
if os.path.isfile(sdf) and os.path.getsize(sdf):
    # A CELL is buffered until its INSTANCE is read. One that is not a macro
    # is then dropped; a macro's is kept whole, however long it is.
    depth, block, base, inst = 0, None, 0, None
    # Complete means `(DELAYFILE` opens the file, its parenthesis closes, and
    # nothing follows: a file cut anywhere short of that fails.
    started, closed, malformed = False, False, False
    with open(sdf, errors="replace") as f:
        for line in f:
            if block is None and re.match(r"\s*\(CELL\b", line):
                block, base, inst = [], depth, None
            if line.strip():
                if closed or (not started and not line.lstrip().startswith("(DELAYFILE")):
                    malformed = True
                started = True
            for paren in re.findall(r"[()]", re.sub(r'\\.|"[^"]*"', "", line)):
                depth += 1 if paren == "(" else -1
                closed = closed or depth == 0
                malformed = malformed or depth < 0
            if block is None:
                continue
            if inst is not False:
                block.append(line)
            if inst is None:
                m = re.search(r"\(\s*INSTANCE(?=[\s)])\s*([^\s()]*)", line)
                if m:
                    name = m[1].strip('"').replace("\\", "").replace("/", ".")
                    inst = name if name in instances else False
                    if inst is False:
                        block = []
            if depth == base:
                if inst:
                    arcs[inst] = clk_to_q_iopaths(block)
                block = None
    complete = closed and depth == 0 and not malformed
    check("sdf_sram_arcs", complete and all(arcs.get(i, 0) > 0 for i in instances),
          complete_delayfile=complete, clk_to_q_iopaths=arcs)
else:
    skip("sdf_sram_arcs", "no nonempty SDF under klt/")

banner = re.search(r"^klt: klt (\S+)", env, re.M)
facts["klt"] = provenance.get("klt_version")
facts["klt_worker"] = banner[1] if banner else None
check("klt_pin", bool(pin) and facts["klt"] == pin and facts["klt_worker"] in (None, pin),
      expected=pin or None, response=facts["klt"], worker=facts["klt_worker"])

check("netlist_is_committed",
      (provenance.get("input") or {}).get("content_hash") == f"sha256:{netlist_hash}",
      netlist_sha256=netlist_hash)

if env:
    committed = {request["netlist"]: netlist_hash}
    for rel in ["place-and-route.json"] + sorted(
            f"macros/gf180-sram/{n}" for n in os.listdir(os.path.join(flow, "macros", "gf180-sram"))):
        committed[rel] = sha256(os.path.join(flow, rel))
    recorded = {(path[5:] if path.startswith("flow/") else path): digest
                for digest, path in re.findall(r"^([0-9a-f]{64})\s+(\S+)$", env, re.M)}
    facts["input_sha256"] = committed
    check("worker_inputs", all(recorded.get(rel) == digest for rel, digest in committed.items()),
          recorded={rel: recorded.get(rel) for rel in committed})
else:
    skip("worker_inputs", "environment.txt is absent or empty")

facts.update({
    "top": top,
    "engine_version": response.get("engine_version"),
    "threads": (response.get("environment") or {}).get("threads"),
    "timing_status": response.get("timing_status"),
    "worst_setup_slack_ns": response.get("worst_setup_slack_ns"),
    "route_drc_violation_count": response.get("route_drc_violation_count"),
    "skipped_lef_rules": [f"{layer} {prop}" for layer, prop in skipped],
    "detailed_route": (response.get("congestion") or {}).get("detailed_route"),
})
failed = any(c["status"] == "fail" for c in checks)
print(json.dumps({"dir": out, "status": "fail" if failed else "pass",
                  "checks": checks, "facts": facts}, indent=1, sort_keys=True))
sys.exit(1 if failed else 0)
PY
