#!/usr/bin/env python3
"""Check the named Swift tests mapped to every unit/integration test in the pinned release."""
import argparse
from collections import defaultdict
from pathlib import Path
import re
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
INVENTORY = HERE / "upstream-tests.txt"
ATTR = re.compile(r"^\s*#\[test\]", re.M)
RUST_FN = re.compile(r"^\s*#\[test\]\s*(?:(?:#\[[^\n]*\]|//[^\n]*)\s*)*fn\s+(\w+)", re.M)
MARKER = re.compile(r"//\s*upstream-test:\s*((?:src|tests)/[\w/-]+\.rs::\w+)")


def upstream(directory):
    inventory = set()
    for folder in ("src", "tests"):
        for path in sorted((directory / folder).rglob("*.rs")):
            source = path.read_text()
            functions = RUST_FN.findall(source)
            if len(functions) != len(ATTR.findall(source)) or len(set(functions)) != len(functions):
                raise ValueError(f"unrecognized or duplicate test in {path}")
            inventory.update(f"{path.relative_to(directory)}::{name}" for name in functions)
    if len(inventory) != 1422:
        raise ValueError(f"expected 1422 tests in the v0.1.4 tree, found {len(inventory)}")
    return inventory


def swift_tests(source):
    # Mask comments and strings for brace matching but keep source offsets for
    # origin markers. Local helper declarations are part of the enclosing test.
    literal = re.compile(r'//[^\n]*|/\*.*?\*/|""".*?"""|"(?:\\.|[^"\\])*"', re.S)
    code = literal.sub(lambda m: re.sub(r"[^\n]", " ", m[0]), source)
    stack, ends = [], {}
    for token in re.finditer(r"[{}]", code):
        if token[0] == "{":
            stack.append(token.start())
        elif stack:
            ends[stack.pop()] = token.end()
    scopes = []
    for decl in re.finditer(r"\b(?:class|struct|enum|extension)\s+(\w+)[^{}]*\{", code):
        start = decl.end() - 1
        if start in ends:
            scopes.append((start, ends[start], decl[1]))
    declaration = re.compile(r"\bfunc\s+(\w+)\s*\(")
    for match in declaration.finditer(code):
        name = match[1]
        prefix = code[:match.start()].rstrip()
        modifiers = r"(?:(?:private|public|static|mutating|nonisolated)\s+)*"
        annotated = re.search(r"@Test\s*(?:\([^{}]*\)\s*)?" + modifiers + r"$", prefix)
        if not annotated and not (name.startswith("test") and "XCTestCase" in code):
            continue
        start = annotated.start() if annotated else match.start()
        line_start = source.rfind("\n", 0, start) + 1
        # Support origins directly above the declaration or its annotation.
        while line_start > 0:
            previous = source.rfind("\n", 0, line_start - 1) + 1
            line = source[previous:line_start].strip()
            if line and not line.startswith("//"):
                break
            line_start = previous
        body = code.find("{", match.end())
        if body not in ends:
            raise ValueError(f"unterminated Swift test body for {name}")
        suite = ".".join(label for start, end, label in scopes if start < body < end)
        key = f"{suite}/{name}" if suite else name
        yield name, key, MARKER.findall(source[line_start:ends[body]])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--upstream", type=Path, help="compare inventory against a local v0.1.4 tree")
    parser.add_argument("--record", action="store_true", help="write the inventory from --upstream")
    parser.add_argument("--report", action="store_true", help="list outstanding cases without failing on omissions")
    parser.add_argument("--test-list", type=Path, help="also require tests to appear in SwiftPM's test list")
    parser.add_argument("--details", action="store_true", help="print every missing case")
    args = parser.parse_args()
    discovered = None
    if args.test_list:
        # XCTest and Swift Testing use Suite/test syntax. Free-standing
        # Swift Testing functions have a module.function(arguments:) entry.
        discovered = set()
        for line in args.test_list.read_text().splitlines():
            match = re.fullmatch(r"OxideAVMP3Tests\.([\w./]+)(?:\([^)]*\))?", line.strip())
            if match:
                discovered.add(match[1])
        if not discovered:
            sys.exit("SwiftPM test list contains no recognized entries")
    original = upstream(args.upstream) if args.upstream else None
    if args.record:
        if original is None:
            parser.error("--record needs --upstream")
        INVENTORY.write_text("\n".join(sorted(original)) + "\n")
    expected = set(INVENTORY.read_text().splitlines())
    if original is not None and expected != original:
        sys.exit("inventory differs from pinned source")
    by_name = defaultdict(list)
    for case in expected:
        by_name[case.split("::")[-1]].append(case)
    mapped = set()
    additional = set()
    for path in sorted((ROOT / "Tests").rglob("*.swift")):
        source = path.read_text()
        markers = set(MARKER.findall(source))
        for name, key, explicit in swift_tests(source):
            markers.difference_update(explicit)
            for case in explicit:
                if case not in expected:
                    sys.exit(f"{path}: unrecognized test mapping {case}")
            names = by_name[name]
            if discovered is not None and key not in discovered:
                sys.exit(f"{path}: test {key} is absent from the SwiftPM test list")
            if not explicit and not names:
                additional.add(key)
            mapped.update(explicit)
            if len(names) == 1:
                mapped.add(names[0])
            if len(names) > 1 and not explicit:
                sys.exit(f"{path}: ambiguous upstream name {name}; add // upstream-test: path.rs::name")
        if markers:
            sys.exit(f"{path}: test mapping outside a discovered Swift test: {sorted(markers)[0]}")
    missing = expected - mapped
    for folder in ("src", "tests"):
        cases = {x for x in expected if x.startswith(folder + "/")}
        print(f"{folder}: {len(mapped & cases)}/{len(cases)} upstream cases mapped")
    print(f"Additional Swift test declarations: {len(additional)} (before parameter expansion)")
    if args.details:
        for key in sorted(additional):
            print(f"  Swift: {key}")
        for case in sorted(missing):
            print(f"  Missing: {case}")
    if missing and not args.report:
        sys.exit(f"{len(missing)} upstream cases lack a Swift mapping; pass --details to list them")


if __name__ == "__main__":
    main()
