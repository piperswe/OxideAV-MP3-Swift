#!/usr/bin/env python3
"""Compare release-build codec throughput on deterministic in-memory workloads."""
import argparse
from pathlib import Path
import random
import statistics
import struct
import subprocess
import tempfile

from generate_corpus import samples
from parity import build_rust, build_swift


WORKLOADS = (
    ("MPEG-1 stereo", 44100, 2, 128, False),
    ("MPEG-1 stereo, dense spectrum", 48000, 2, 192, True),
    ("MPEG-2 mono", 22050, 1, 64, False),
    ("MPEG-2.5 stereo", 8000, 2, 32, False),
)
SECONDS = 3


def make_inputs(directory, rate, channels, kbps, dense=False):
    pcm = directory / f"{rate}.pcm"
    mp3 = directory / f"{rate}.mp3"
    if dense:
        rng = random.Random(984653)
        values = [rng.getrandbits(14) - 8192 for _ in range(rate * SECONDS * channels)]
        pcm.write_bytes(struct.pack(f"<{len(values)}h", *values))
    else:
        pcm.write_bytes(samples(rate, channels, rate * SECONDS))
    subprocess.run([
        "ffmpeg", "-nostdin", "-v", "error", "-f", "s16le", "-ar", str(rate),
        "-ac", str(channels), "-i", pcm, "-c:a", "libmp3lame", "-b:a", f"{kbps}k",
        "-write_xing", "0", "-id3v2_version", "0", mp3,
    ], check=True)
    return {"encode": pcm, "decode": mp3}


def measure(drivers, mode, source, rate, channels, kbps, trials):
    iterations = 2 if mode == "encode" else 12
    arguments = [mode, source, str(iterations), str(rate), str(channels), str(kbps), "1"]
    timings = {name: [] for name, _ in drivers}
    expected_count = None
    for trial in range(trials):
        order = drivers[trial % len(drivers):] + drivers[:trial % len(drivers)]
        for name, binary in order:
            elapsed, count = map(int, subprocess.check_output([binary, "benchmark", *arguments]).split())
            if count <= 0 or (expected_count is not None and count != expected_count):
                raise ValueError(f"{name} {mode} {rate} Hz: unexpected output count {count}")
            expected_count = count
            timings[name].append(elapsed / iterations / 1e6)
    return [statistics.median(timings[name]) for name, _ in drivers]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rust", type=Path, help="already-built Rust driver")
    parser.add_argument("--swift", type=Path, help="already-built Swift driver")
    parser.add_argument("--baseline", type=Path, help="optional Swift driver with the original codec")
    parser.add_argument("--trials", type=int, default=7, help="timed trials per codec and workload")
    args = parser.parse_args()
    if args.trials < 1:
        parser.error("--trials must be positive")
    rust = args.rust.resolve() if args.rust else build_rust()
    swift = args.swift.resolve() if args.swift else build_swift()
    drivers = [("Rust", rust), ("Swift", swift)]
    if args.baseline:
        drivers.insert(1, ("Swift baseline", args.baseline.resolve()))
    labels = [f"{name} ms" for name, _ in drivers]
    print("| Workload | Operation | " + " | ".join(labels) + " | Swift / Rust |", flush=True)
    print("|" + "---|" * (3 + len(labels)), flush=True)
    with tempfile.TemporaryDirectory() as work:
        for name, rate, channels, kbps, dense in WORKLOADS:
            inputs = make_inputs(Path(work), rate, channels, kbps, dense)
            for mode, source in inputs.items():
                medians = measure(drivers, mode, source, rate, channels, kbps, args.trials)
                values = " | ".join(f"{median:.2f}" for median in medians)
                print(f"| {name} | {mode} | {values} | {medians[-1] / medians[0]:.2f}× |", flush=True)


if __name__ == "__main__":
    main()
