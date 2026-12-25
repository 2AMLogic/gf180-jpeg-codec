#!/usr/bin/env python3
"""Check that group reports cover the 180-case golden suite exactly once.

`klt functional-verification` selects tests by name (request key
`testbench.testcase`), so a suite too long for one run is split into groups,
each with its own request and report. This checks the reports the way a
record must show them: together they hold every case of
verification/rtl/test_top_golden.py exactly once, every one passed and none
skipped. The expected names are derived from the test module (its SIZES and
QUALITIES literals and the image list of verification/images/gen_images.py),
never copied.

    python3 verification/rtl/golden_coverage.py OUT.json REPORT.json [REPORT.json ...]

Writes OUT.json (each report's counts, the missing, repeated and unexpected
names, and every test that did not pass) and exits 0 only when the reports
satisfy all of that. Exit 1 when they do not, exit 2 when the suite's shape
or a report could not be read.
"""

import ast
import json
import sys
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(ROOT / "verification" / "images"))

TEST_MODULE = HERE / "test_top_golden.py"
JPEG_TESTS = ("test_colour_golden", "test_grey_golden")
QOI_TESTS = ("test_qoi_golden",)
STATUSES = ("passed", "failed", "skipped")


def expected_names():
    """Every case name, `test_x/case=<i>` with <i> into the module's parameter lists."""
    import gen_images  # noqa: E402

    literals = {}
    for node in ast.parse(TEST_MODULE.read_text()).body:
        if isinstance(node, ast.Assign) and len(node.targets) == 1 and isinstance(node.targets[0], ast.Name):
            try:
                literals[node.targets[0].id] = ast.literal_eval(node.value)
            except ValueError:
                pass
    images, sizes, qualities = len(gen_images.IMAGES), len(literals["SIZES"]), len(literals["QUALITIES"])
    if not (images and sizes and qualities):
        raise ValueError(f"empty image list, SIZES or QUALITIES for {TEST_MODULE}")
    names = [f"{test}/case={i}" for test in JPEG_TESTS for i in range(images * sizes * qualities)]
    names += [f"{test}/case={i}" for test in QOI_TESTS for i in range(images * sizes)]
    return names


def read_report(path):
    """(summary, counts match the report's own test list, the test list)."""
    report = json.loads(Path(path).read_text())
    tests = report["tests"]
    counted = Counter(t["status"] for t in tests)
    summary = {k: report[k] for k in ("status", "test_count", "passed_count", "failed_count", "skipped_count")}
    summary["file"] = str(path)
    consistent = len(tests) == report["test_count"] and all(
        summary[f"{s}_count"] == counted[s] for s in STATUSES
    ) and sum(summary[f"{s}_count"] for s in STATUSES) == report["test_count"]
    return summary, consistent, tests


def main(argv):
    if len(argv) < 3:
        print(__doc__, file=sys.stderr)
        return 2
    try:
        expected = expected_names()
    except (OSError, ValueError, SyntaxError, KeyError, ImportError) as exc:
        print(f"golden_coverage: cannot read the suite's shape: {exc}", file=sys.stderr)
        return 2
    seen, reports, not_passed = Counter(), [], []
    for path in argv[2:]:
        try:
            summary, consistent, tests = read_report(path)
        except (OSError, ValueError, KeyError, TypeError) as exc:
            print(f"golden_coverage: cannot read {path}: {exc}", file=sys.stderr)
            return 2
        reports.append(summary)
        if not consistent:
            not_passed.append(f"{path}: counts disagree with its own test list")
        seen.update(t["name"] for t in tests)
        not_passed += [f"{path}: {t['name']} {t['status']}" for t in tests if t["status"] != "passed"]
    want = set(expected)
    missing = sorted(want - set(seen))
    repeated = sorted(n for n in want if seen[n] > 1)
    unexpected = sorted(set(seen) - want)
    ok = not (not_passed or missing or repeated or unexpected)
    result = {
        "test_module": str(TEST_MODULE.relative_to(ROOT)),
        "expected_count": len(expected),
        "report_count": len(reports),
        "reports": reports,
        "covered_count": len(want) - len(missing),
        "missing": missing,
        "repeated": repeated,
        "unexpected": unexpected,
        "not_passed": not_passed,
        "ok": ok,
    }
    Path(argv[1]).write_text(json.dumps(result, indent=2) + "\n")
    print(f"golden_coverage: {len(want) - len(missing)}/{len(expected)} cases covered once in "
          f"{len(reports)} reports, {'OK' if ok else 'FAIL'}")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
