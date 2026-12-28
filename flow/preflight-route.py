#!/usr/bin/env python3
# Preflight a `klt place-and-route` request on the pinned klt, without a stage.
#
#   . flow/pdk.env
#   uv run --no-project --with klayout-tools==<pin> python3 flow/preflight-route.py \
#     flow/place-and-route.json gf180mcuD
#
# Runs every check `klt place-and-route` runs between reading the request and
# starting its first OpenROAD stage, through the pin's own code: the request
# shape and corner-independent validation, the Liberty and LEF resolution,
# the macro Liberty each swept corner resolves, the track-offset check, the
# macro LEF binding, the PDN core fit, the stage prerequisites and the
# pin-access and tap-gap preflights. Nothing is written outside a temporary
# directory and no engine starts.
#
# Why: heavylong job rs-20261228T095443Z-2052e8f-s00 spent a fleet slot and
# a queue wait to learn, 41 s in, that klt 0.10.13 refuses a `macros[].lib`
# keyed for the nominal corner alone (klayout-tools#9346); the image's 0.10.0
# had accepted that request. `flow/route-heavylong.sh --submit` runs this
# first and refuses to submit when it fails.
#
# The checks are the pin's private entry points, imported by name: a pin
# bump may rename them, which this script reports as exit 2 rather than
# passing on a check it could not run.
#
# Exit 0 = the request passes on the installed klt, whose version is printed;
# exit 1 = a check refused it (the check's own message, on stderr); exit 2 =
# misuse, or klt is not importable (run it through `uv run --with`).

import os
import sys
import tempfile

try:
    from importlib.metadata import version

    from klayout_tools._dont_use import cell_exclusion_fields
    from klayout_tools.macro_lef_binding import bind_macro_lefs
    from klayout_tools.place_and_route import (
        STAGE_ORDER,
        PlaceAndRouteError,
        _validate_pdn_core_fit,
        _validate_request_level,
        _validate_stage_prerequisites,
        load_request,
    )
    from klayout_tools.place_and_route_pin_access import preflight_pin_access
    from klayout_tools.place_and_route_request import (
        _resolve_lef,
        _resolve_liberty,
        validate_tech_lef_track_offsets,
    )
    from klayout_tools.place_and_route_split_cuts import input_warnings
    from klayout_tools.place_and_route_stage_root import preflight_output_dir
    from klayout_tools.place_and_route_sta import _sweep_macro_libs
    from klayout_tools.place_and_route_tap_gap import preflight_tap_gap
    from klayout_tools.pdk_sweep_corners import list_sweep_corners
except ImportError as exc:
    print("preflight-route: klt is not importable ("
          f"{exc}); run through 'uv run --no-project --with klayout-tools==<pin> python3'",
          file=sys.stderr)
    sys.exit(2)


def names(paths):
    return sorted({os.path.basename(p) for p in paths})


def preflight(request, variant, pdk_root):
    # Mirrors run_place_and_route's calls, in its order, up to the stage loop.
    request_dir = os.path.dirname(request)
    level = _validate_request_level(
        load_request(request), request_dir,
        corner_override=None, pdk_variant=variant, pdk_root=pdk_root,
    )
    (threads, _engine, netlist, toplevel, cell_library, corner, interconnect, sweep,
     floorplan, library, io_spec, macros, _groups, power, _clocks, _transition,
     _capacitance, _fanout, _in_delay, _out_delay, _activity, _seed, target_stage,
     _critical, _density, _congestion, _allow, _layers, _antenna, spef, _portable,
     _dbu, sdf, _multicycle, _unit, _margins, _pin_access) = level
    liberty, corner, pdk_info = _resolve_liberty(cell_library, corner, variant=variant,
                                                  root=pdk_root)
    tech_lef, cell_lef = _resolve_lef(cell_library, pdk_info, interconnect)
    cell_exclusion_fields(cell_library, library, liberty, error_cls=PlaceAndRouteError)
    nominal = _sweep_macro_libs(macros, corner)
    corners = list_sweep_corners(cell_library, pdk_info, PlaceAndRouteError, sweep)
    per_corner = {c["name"]: _sweep_macro_libs(macros, c["name"]) for c in corners}
    validate_tech_lef_track_offsets(floorplan, tech_lef)
    with tempfile.TemporaryDirectory() as scratch, preflight_output_dir(scratch):
        bind_macro_lefs(macros, scratch, cell_key="cell_name", repo_root=None,
                        error_cls=PlaceAndRouteError)
        _validate_pdn_core_fit(
            floorplan=floorplan, power=power, tech_lef=tech_lef,
            cell_lefs=[cell_lef, *(m["lef"] for m in macros)],
            netlist_path=netlist, hdl_toplevel=toplevel,
        )
        cuts = input_warnings(power, tech_lef)
        _validate_stage_prerequisites(
            stage_index=STAGE_ORDER.index(target_stage), target_stage=target_stage,
            cell_library=cell_library, io_spec=io_spec, power=power, library=library,
            tech_lef=tech_lef,
        )
        pin_access = preflight_pin_access(cell_library, library, cell_lef, target_stage, None)
        tap_gap = preflight_tap_gap(cell_library, library, power, cell_lef, tech_lef, None)
    print(f"preflight ok: {request} on klt {version('klayout-tools')}")
    print(f"threads {threads}, target_stage {target_stage}, "
          f"post_route_spef {spef}, post_route_sdf {sdf}")
    print(f"liberty {os.path.basename(liberty)}, tech_lef {os.path.basename(tech_lef)}, "
          f"cell_lef {os.path.basename(cell_lef)}")
    print(f"nominal corner {corner}: macro liberty {names(nominal)}")
    print(f"swept corners {len(corners)}: " + ", ".join(
        f"{name} {names(libs)}" for name, libs in sorted(per_corner.items())))
    print(f"macro LEF {names(m['lef'] for m in macros)}")
    for label, lines in (("split_cuts", cuts), ("pin_access", pin_access), ("tap_gap", tap_gap)):
        for line in lines:
            print(f"warning [{label}] {line}")


def main(argv):
    if len(argv) != 3 or not os.path.isfile(argv[1]) or not os.environ.get("PDK_ROOT"):
        print("usage: PDK_ROOT=<pdk root> preflight-route.py REQUEST PDK_VARIANT", file=sys.stderr)
        return 2
    try:
        preflight(os.path.abspath(argv[1]), argv[2], os.environ["PDK_ROOT"])
    except PlaceAndRouteError as exc:
        print(f"preflight refused: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
