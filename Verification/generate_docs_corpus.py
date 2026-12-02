#!/usr/bin/env python3
"""Generate separately identified replacements for the unavailable upstream docs recordings."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import wave

from generate_corpus import samples

HERE = Path(__file__).resolve().parent
RECORDED = HERE.parent / "Tests/OxideAVMP3Tests/Fixtures/reference_pcm"
# Suffix, rate, channels, table bitrate (or VBR quality), coding mode.
CASES = (
    ("cbr-320kbps-stereo-44100", 44100, 2, 320, "stereo"),
    ("intensity-stereo-44100-low", 44100, 2, 64, "intensity"),
    ("joint-stereo-44100-128kbps", 44100, 2, 128, "joint"),
    ("mixed-block-flag", 44100, 2, 128, "mixed"),
    ("mono-44100-128kbps", 44100, 1, 128, "mono"),
    ("mono-44100-64kbps-short", 44100, 1, 64, "short"),
    ("mpeg2-22050-64kbps", 22050, 2, 64, "recorded"),
    ("mpeg25-11025-32kbps", 11025, 1, 32, "recorded"),
    ("ms-stereo-44100-128kbps", 44100, 2, 128, "ms"),
    ("padding-byte-cycle", 44100, 1, 128, "mono"),
    ("stereo-32000-128kbps", 32000, 2, 128, "stereo"),
    ("stereo-44100-128kbps", 44100, 2, 128, "stereo"),
    ("stereo-48000-128kbps", 48000, 2, 128, "stereo"),
    ("vbr-q5-stereo-44100", 44100, 2, 5, "vbr"),
    ("with-id3v2-tag", 44100, 2, 128, "tagged"),
    ("with-xing-vbri-tag", 44100, 2, 5, "tagged-vbr"),
)


def run(*args):
    return subprocess.check_output([str(arg) for arg in args])


def require(ok, message):
    if not ok:
        raise ValueError(message)


def xing_fields(data, start):
    # MPEG-1 or LSF Layer III side info. Here the generated information
    # frames are unprotected and the tag follows immediately after side info.
    h = int.from_bytes(data[start:start + 4], "big")
    lsf = (h >> 19) & 3 != 3
    mono = (h >> 6) & 3 == 3
    side = (9 if mono else 17) if lsf else (17 if mono else 32)
    pos = start + 4 + side
    tag = bytes(data[pos:pos + 4]).decode("ascii")
    require(tag in ("Info", "Xing"), f"Missing information tag at {pos}")
    flags = int.from_bytes(data[pos + 4:pos + 8], "big")
    fields = {"tag": tag, "flags": hex(flags)}
    pos += 8
    for mask, key, width in [(1, "frames", 4), (2, "bytes", 4), (4, "toc_present", 100), (8, "quality", 4)]:
        if mask & flags:
            fields[key] = 1 if mask == 4 else int.from_bytes(data[pos:pos + width], "big")
            pos += width
    return fields, pos


def include_leading_silence_in_trim(path):
    # The Rust encoder delays audio by 528 samples. Its input has 48 leading
    # silent samples, so the combined delay before this recording is 576.
    # Keep trailing padding intact, and update the LAME information-tag CRC.
    data = bytearray(path.read_bytes())
    _, ext = xing_fields(data, 0)
    limits = int.from_bytes(data[ext + 21:ext + 24], "big")
    require(limits >> 12 == 528, "Unexpected Rust encoder delay")
    data[ext + 21:ext + 24] = (limits + (48 << 12)).to_bytes(3, "big")
    crc = 0
    for byte in data[:ext + 34]:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ (0xa001 if crc & 1 else 0)
    data[ext + 34:ext + 36] = crc.to_bytes(2, "big")
    path.write_bytes(data)


def encode(mode, name, rate, channels, bitrate, driver, work, path):
    if mode == "recorded":
        shutil.copyfile(RECORDED / (name + ".mp3"), path)
        return "checked-in FFmpeg/libmp3lame low-rate recording"
    pcm = samples(rate, channels, rate * 4 // 5)
    if mode in ("intensity", "mixed", "short"):
        raw = work / "input.s16"
        raw.write_bytes(bytes(48 * channels * 2) + pcm)
        run(driver, "encode", raw, path, rate, channels, bitrate, "corpus-" + mode)
        include_leading_silence_in_trim(path)
        return "oxideav-mp3 0.1.4 Rust encoder"
    wav = work / "input.wav"
    with wave.open(str(wav), "wb") as stream:
        stream.setparams((channels, 2, rate, 0, "NONE", "not compressed"))
        stream.writeframes(pcm)
    stereo = {"joint": "j", "ms": "f", "mono": "m"}.get(mode, "s")
    options = ["-V", bitrate] if "vbr" in mode else ["-b", bitrate]
    if "tagged" in mode:
        options += ["--id3v2-only", "--tt", "OxideAV generated replacement"]
    run("lame", "--silent", "--resample", rate / 1000, "-m", stereo, *options, wav, path)
    return "LAME command-line encoder"


def inspect(directory, name, rate, channels, bitrate, mode):
    path = directory / "input.mp3"
    data = path.read_bytes()
    result = json.loads(run("ffprobe", "-v", "error", "-select_streams", "a:0", "-show_packets",
                            "-show_streams", "-of", "json", path))
    stream = result["streams"][0]
    require((stream["codec_name"], int(stream["sample_rate"]), stream["channels"]) == ("mp3", rate, channels),
            "Unexpected codec, rate or channel count")
    packets = result["packets"]
    skips = [side["skip_samples"] for side in packets[0].get("side_data_list", []) if "skip_samples" in side]
    require(skips == [1105], f"Expected independent 1105-sample trim, got {skips}")
    first = 0
    rows = []
    if data.startswith(b"ID3"):
        first = 10 + sum((b & 127) << shift for b, shift in zip(data[6:10], (21, 14, 7, 0)))
        first += 10 if data[5] & 16 else 0
        rows.append(("ID3V2_HEADER", {"total": first}))
    require("tagged" not in mode or first > 0, "Missing ID3v2 frontmatter")
    xing, ext = xing_fields(data, first)
    rows.append(("XING_HEADER", xing))
    rows.append(("HEADER", {"frame_index": 0, "offset": hex(first)}))
    require(int(packets[0]["pos"]) > first, "ffprobe did not skip the information frame")

    modes, extensions, blocks, padding, rates = set(), set(), set(), set(), set()
    for index, packet in enumerate(packets, 1):
        offset = int(packet["pos"])
        size = int(packet["size"])
        frame = data[offset:offset + size]
        header = int.from_bytes(frame[:4], "big")
        require(header >> 21 == 0x7ff and (header >> 17) & 3 == 1, "Invalid ffprobe packet boundary")
        version = (header >> 19) & 3
        channel_mode = (header >> 6) & 3
        extension = (header >> 4) & 3
        bitrates = ([0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320] if version == 3
                    else [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160])
        kbps = bitrates[(header >> 12) & 15]
        pad = (header >> 9) & 1
        require(size == (144000 if version == 3 else 72000) * kbps // rate + pad, "Wrong frame length")
        modes.add(channel_mode)
        padding.add(pad)
        rates.add(kbps)
        if channel_mode == 1:
            extensions.add(extension)
        # MPEG-1 side information packs a 59-bit record per granule/channel.
        # Each starts with 33 fixed bits followed by window_switching_flag.
        windows = []
        if version == 3:
            side_size = 17 if channels == 1 else 32
            start = 4 if header & 0x10000 else 6
            side = int.from_bytes(frame[start:start + side_size], "big")
            head_bits = 9 + (5 if channels == 1 else 3) + 4 * channels
            for gc in range(2 * channels):
                shift = side_size * 8 - head_bits - gc * 59 - 37
                flags = (side >> shift) & 15
                block, mixed = ((flags >> 1) & 3, flags & 1) if flags & 8 else (0, 0)
                windows.append(f"{block}/{mixed}")
                blocks.add((block, mixed))
        rows.append(("HEADER", dict(frame_index=index, offset=hex(offset), size=size, bitrate_kbps=kbps,
                                    channel_mode=channel_mode, mode_extension=extension, padding=pad,
                                    block_type_mixed=",".join(windows))))
    if mode in ("tagged-vbr", "vbr"):
        require(xing["tag"] == "Xing" and len(rates) > 1, "Expected variable-bitrate Xing stream")
    else:
        require(rates == {bitrate}, f"Unexpected audio bitrate values {rates}")
    if mode == "vbr":
        require(len(packets) == 32 and xing["frames"] == 32, "Wrong VBR timeline")
    if mode in ("stereo", "mono", "joint", "ms", "intensity"):
        required_mode = {"stereo": 0, "mono": 3}.get(mode, 1)
        require(modes == {required_mode}, f"Unexpected channel modes {modes}")
    if mode == "ms":
        require(all(e & 2 for e in extensions), "Expected forced MS coding")
    if mode == "intensity":
        require(any(e & 1 for e in extensions), "Expected intensity coding")
    if mode == "mixed":
        require((2, 1) in blocks, "Expected mixed blocks")
    if mode == "short":
        require((2, 0) in blocks, "Expected short blocks")
    if name == "padding-byte-cycle":
        require(padding == {0, 1}, "Expected padded and unpadded frames")
    rows.append(("REFERENCE_PCM", {"lag": skips[0]}))
    (directory / "trace.txt").write_text("".join(kind + "\t" + "\t".join(f"{k}={v}" for k, v in fields.items())
                                                + "\n" for kind, fields in rows))
    return dict(packets=len(packets), bitrates=sorted(rates), channelModes=sorted(modes),
                jointModeExtensions=sorted(extensions), blockTypeMixed=sorted(blocks), padding=sorted(padding),
                ffprobeSkipSamples=skips[0], infoEncoderDelay=int.from_bytes(data[ext + 21:ext + 23], "big") >> 4)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--rust-driver", type=Path, help="Prebuilt Verification/RustReference executable")
    args = parser.parse_args()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    require(not args.output.exists() or (args.output.is_dir() and not any(args.output.iterdir())),
            "Choose an empty output directory for the replacement corpus")
    with tempfile.TemporaryDirectory(dir=args.output.parent) as tmp:
        work = Path(tmp)
        staging = work / "recordings"
        staging.mkdir()
        driver = args.rust_driver
        if driver is None:
            target = Path(os.environ.get("CARGO_TARGET_DIR", str(work / "target"))).resolve()
            run("cargo", "build", "--locked", "--release", "--manifest-path", HERE / "RustReference/Cargo.toml",
                "--target-dir", target)
            driver = target / "release/mp3-parity-reference"
        cases = {}
        for name, rate, channels, bitrate, mode in CASES:
            directory = staging / ("layer3-" + name)
            directory.mkdir()
            path = directory / "input.mp3"
            try:
                encoder = encode(mode, name, rate, channels, bitrate, driver, work, path)
                evidence = inspect(directory, name, rate, channels, bitrate, mode)
                expected = directory / "expected.wav"
                run("ffmpeg", "-v", "error", "-nostdin", "-i", path, "-map_metadata", "-1", "-fflags", "+bitexact",
                    "-c:a", "pcm_s16le", expected)
                with wave.open(str(expected), "rb") as wav:
                    require((wav.getframerate(), wav.getnchannels(), wav.getsampwidth(), wav.getnframes()) ==
                            (rate, channels, 2, rate * 4 // 5), "Unexpected independently decoded WAV format or length")
                hashes = {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in directory.iterdir()}
                cases[directory.name] = dict(encoder=encoder, **evidence, sha256=hashes)
            except Exception as error:
                raise RuntimeError(f"{name}: {error}") from error
        versions = {tool: run(tool, flag).decode().splitlines()[0] for tool, flag in
                    (("lame", "--version"), ("ffmpeg", "-version"), ("ffprobe", "-version"))}
        (staging / "manifest.json").write_text(json.dumps(dict(provenance="Generated replacement corpus",
            tools=versions, recordings=cases), indent=2) + "\n")
        staging.replace(args.output)
        print(f"Generated and verified {len(cases)} replacement recordings in {args.output}")


if __name__ == "__main__":
    main()
