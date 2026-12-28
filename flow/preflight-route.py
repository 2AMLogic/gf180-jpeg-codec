#!/usr/bin/env python3
"""Validate the extracted heavylong payload using the pinned local klt run.

Run from a disposable extraction of the source archive. klt prepares the
first stage in that tree, then this script stops it before launching OpenROAD.
"""

import os
import sys
from importlib.metadata import version
from pathlib import Path
from unittest.mock import patch

try:
    from klayout_tools import place_and_route
    from klayout_tools.output_lock import OutputLockError
except ImportError as exc:
    print(f"preflight-route: cannot import pinned klayout-tools: {exc}", file=sys.stderr)
    sys.exit(2)


class FirstStageReady(Exception):
    """The pinned runner reached its first OpenROAD invocation."""


def stop_before_openroad(script_path, *_args, **_kwargs):
    raise FirstStageReady(Path(script_path).parent)


def input_paths(request):
    yield "netlist", request["netlist"]
    floorplan = request["floorplan"]
    if isinstance(floorplan, dict):
        yield "floorplan.def_path", floorplan.get("def_path")
    macros = request.get("macros")
    if isinstance(macros, list):
        for index, macro in enumerate(macros):
            if not isinstance(macro, dict):
                continue
            for key in ("lef", "gds"):
                yield f"macros[{index}].{key}", macro.get(key)
            for key in ("lib", "liberty"):
                lib = macro.get(key)
                if isinstance(lib, dict):
                    for corner, path in lib.items():
                        yield f"macros[{index}].{key}[{corner}]", path


def preflight(request_path, variant, pdk_root):
    request = place_and_route.load_request(str(request_path))
    request_dir = request_path.parent
    payload = request_dir.parent
    work = request_dir / ".klt/place-and-route"
    if request.get("outputs", {}).get("dir", ".klt/place-and-route") != ".klt/place-and-route":
        raise place_and_route.PlaceAndRouteError(
            "heavylong requires the default outputs.dir (.klt/place-and-route)"
        )
    for field, value in input_paths(request):
        if not isinstance(value, str) or not value:
            continue  # Let klt report malformed fields.
        path = Path(value)
        if (
            path.is_absolute() or value.startswith(("~", "file:")) or "$" in value
            or not (request_dir / path).resolve().is_relative_to(payload)
        ):
            raise place_and_route.PlaceAndRouteError(
                f"request.{field} must be a relative path inside the source archive: {value}"
            )

    # Use the same entry point and backend as the worker. Intercept just the
    # engine call in the pin so request checks and first-stage setup stay in klt.
    with patch.object(place_and_route, "run_stage", stop_before_openroad):
        try:
            place_and_route.run_place_and_route(
                str(request_path), pdk_variant=variant, pdk_root=pdk_root, backend="local",
            )
        except FirstStageReady as ready:
            if ready.args[0] != work:
                raise place_and_route.PlaceAndRouteError(
                    "heavylong requires a single run; pdk.rebuild_corners is unsupported"
                ) from None
            return
    raise RuntimeError("pinned klt did not reach the first-stage hook")


def main():
    if len(sys.argv) != 3 or not os.environ.get("PDK_ROOT"):
        print("usage: PDK_ROOT=<root> preflight-route.py <request.json> <pdk-variant>",
              file=sys.stderr)
        return 2
    try:
        request = Path(sys.argv[1]).resolve()
        preflight(request, sys.argv[2], os.environ["PDK_ROOT"])
    except (place_and_route.PlaceAndRouteError, OutputLockError) as exc:
        print(f"preflight-route: {exc}", file=sys.stderr)
        return 1
    except (AttributeError, OSError, RuntimeError) as exc:
        print(f"preflight-route: {exc}", file=sys.stderr)
        return 2
    print(f"preflight ok: {sys.argv[1]} on klt {version('klayout-tools')}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
