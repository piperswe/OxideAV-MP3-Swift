#!/usr/bin/env python3
"""Build two local drivers, compare their output, and identify the first difference per vector."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
import tempfile
from generate_corpus import FIXTURES, RATES, samples

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
BUILD = ROOT / ".build" / "parity"


def build_rust():
    target = BUILD / "rust"
    subprocess.run(["cargo", "build", "--locked", "--release", "--manifest-path",
                    HERE / "RustReference/Cargo.toml", "--target-dir", target], check=True)
    return target / "release/mp3-parity-reference"


def build_swift():
    base = ["swift", "build", "--package-path", HERE / "SwiftReference",
            "--scratch-path", BUILD / "swift", "-c", "release"]
    subprocess.run([*base, "--product", "Reference"], check=True)
    return Path(subprocess.check_output([*base, "--show-bin-path"], text=True).strip()) / "Reference"


def compare(label, left, right, kind):
    if kind == "event":
        a, b = left.read_text().splitlines(), right.read_text().splitlines()
    else:
        a, b = left.read_bytes(), right.read_bytes()
        if kind == "sample":
            if len(a) % 2 or len(b) % 2:
                raise ValueError(f"{label}: incomplete Int16 sample")
            import struct
            a = [x[0] for x in struct.iter_unpack("<h", a)]
            b = [x[0] for x in struct.iter_unpack("<h", b)]
    if a == b:
        return
    index = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))
    rust = a[index] if index < len(a) else "EOF"
    swift = b[index] if index < len(b) else "EOF"
    raise ValueError(f"{label}: first differing {kind} at {index}: Rust={rust}, Swift={swift} "
                     f"(lengths {len(a)}, {len(b)})")


def run(binary, *args):
    result = subprocess.run([binary, *map(str, args)], capture_output=True, text=True)
    if result.returncode:
        raise ValueError(f"{binary.name}: exit {result.returncode}: {result.stderr.strip()}")


def decode(drivers, folder, input_file, swift_input=None):
    files = []
    for i, driver in enumerate(drivers):
        pcm, trace = folder / f"output-{i}.pcm", folder / f"trace-{i}.txt"
        run(driver, "decode", swift_input if i == 1 and swift_input else input_file, pcm, trace)
        files.append((pcm, trace))
    compare(input_file.name, files[0][1], files[1][1], "event")
    compare(input_file.name, files[0][0], files[1][0], "sample")


def encode(drivers, folder, rate, channels, setting):
    pcm = folder / "input.pcm"
    pcm.write_bytes(samples(rate, channels, 3 * 1152 + 233))
    outputs = []
    for i, driver in enumerate(drivers):
        path = folder / f"encoder-{i}.mp3"
        run(driver, "encode", pcm, path, rate, channels, 128 if rate >= 32000 else 64, setting)
        outputs.append(path)
    compare(f"encode {rate}Hz/{channels}ch/{setting}", *outputs, "byte")
    decode(drivers, folder, *outputs)
    if setting == "packet-mux":
        stream = (folder / "trace-0.txt").read_text().splitlines()[0].split()
        first_frame, first_audio = map(int, stream[1:3])
        if first_audio <= first_frame or stream[-2:] != ["-1", "-1"]:
            raise ValueError(f"expected an information frame without gapless trim, got {stream}")


def cases(folder):
    fixture_root = FIXTURES.parent
    for path in sorted(fixture_root.rglob("*.mp3")):
        yield "decode:" + path.relative_to(fixture_root).as_posix(), decode, (path,)
    splice = folder / "splice.mp3"
    splice.write_bytes(b"".join((fixture_root / "splice" / name).read_bytes() for name in (
        "tagged_44100.mp3", "tagged_22050_mono.mp3", "raw_8000.mp3")))
    yield "decode:splice", decode, (splice,)
    # A fixed-bitrate untagged stream becomes free format by clearing the bitrate
    # nibble on every frame. Its size and padding slots are exactly preserved.
    manifest = json.loads((FIXTURES / "manifest.json").read_text())
    entry = next(x for x in manifest if x["rate"] == 44100)
    data = bytearray((FIXTURES / (entry["name"] + ".mp3")).read_bytes())
    for offset in entry["packetOffsets"]:
        data[offset + 2] &= 0x0F
    free = folder / "free.mp3"
    free.write_bytes(data)
    yield "decode:free-format", decode, (free,)
    for rate in RATES:
        for channels in (1, 2):
            yield f"encode:{rate}/{channels}/default", encode, (rate, channels, "default")
    for rate in (44100, 22050, 8000):
        for option in ("short", "mixed", "intensity", "short-intensity", "mixed-intensity",
                       "auto-ms", "adaptive-intensity", "transparent"):
            yield f"encode:{rate}/2/{option}", encode, (rate, 2, option)
    for rate, channels in ((44100, 2), (22050, 1)):
        yield f"encode:{rate}/{channels}/packet-mux", encode, (rate, channels, "packet-mux")
    for option in ("crc", "info", "ms", "vbr", "standard", "auto"):
        yield "encode:44100/2/" + option, encode, (44100, 2, option)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rust", type=Path, help="already-built Rust driver")
    parser.add_argument("--swift", type=Path, help="already-built Swift driver")
    parser.add_argument("--filter", default="", help="run case names containing this substring")
    args = parser.parse_args()
    drivers = (args.rust or build_rust(), args.swift or build_swift())
    with tempfile.TemporaryDirectory() as work:
        folder = Path(work)
        successes = total = 0
        for name, function, params in cases(folder):
            if args.filter not in name:
                continue
            total += 1
            try:
                function(drivers, folder, *params)
            except ValueError as error:
                print(f"{name}: FAIL: {error}", file=sys.stderr, flush=True)
            else:
                successes += 1
                print(f"{name}: OK", flush=True)
        print(f"Same-host parity: {successes}/{total}")
        return 0 if total and successes == total else 1


if __name__ == "__main__":
    sys.exit(main())
