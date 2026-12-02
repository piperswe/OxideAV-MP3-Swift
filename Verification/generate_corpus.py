#!/usr/bin/env python3
"""Record independent packet and PCM references from synthetic, redistributable signals."""
import argparse
import hashlib
import json
from pathlib import Path
import struct
import subprocess
import tempfile
import wave

FIXTURES = Path(__file__).resolve().parents[1] / "Tests/OxideAVMP3Tests/Fixtures/independent"
RATES = (8000, 11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000)


def samples(rate, channels, count):
    # Integer oscillators and a transient exercise fractional frames, channel order
    # and short-block decisions without a platform math or PRNG dependency.
    result = bytearray()
    for t in range(count):
        for c in range(channels):
            phase = ((t * (317 + 134 * c) * 16384) // rate) % 16384
            triangle = 2 * abs(phase - 8192) - 8192
            burst = ((t % 2) * 2 - 1) * 1400 if t % 987 < 23 else 0
            result.extend(struct.pack("<h", triangle + burst))
    return result


def run(*args):
    return subprocess.check_output(args)


def generate(output):
    output.mkdir(parents=True, exist_ok=True)
    manifest = []
    with tempfile.TemporaryDirectory() as work:
        wav = Path(work) / "input.wav"
        for i, rate in enumerate(RATES):
            channels = 1 + i % 2
            with wave.open(str(wav), "wb") as writer:
                writer.setparams((channels, 2, rate, 0, "NONE", "not compressed"))
                writer.writeframes(samples(rate, channels, rate // 4 + 79))
            name = f"tone-{rate}-{channels}ch"
            mp3 = output / (name + ".mp3")
            # No information frame: both reference decoders expose the full PCM
            # timeline, including warmup and padding, without gapless delay.
            options = ["-q:a", "3"] if i % 3 == 2 else ["-b:a", "64k"]
            run("ffmpeg", "-nostdin", "-v", "error", "-y", "-i", str(wav),
                "-map_metadata", "-1", "-fflags", "+bitexact", "-c:a", "libmp3lame",
                "-flags:a", "+bitexact", *options, "-write_xing", "0",
                "-id3v2_version", "0", str(mp3))
            pcm = output / (name + ".s16le")
            run("ffmpeg", "-nostdin", "-v", "error", "-y", "-i", str(mp3),
                "-f", "s16le", "-acodec", "pcm_s16le", str(pcm))
            probe = json.loads(run("ffprobe", "-v", "error", "-select_streams", "a:0",
                              "-show_packets", "-show_streams", "-of", "json", str(mp3)))
            manifest.append(dict(name=name, rate=rate, channels=channels,
                packetOffsets=[int(p["pos"]) for p in probe["packets"]],
                packetSizes=[int(p["size"]) for p in probe["packets"]],
                mp3SHA256=hashlib.sha256(mp3.read_bytes()).hexdigest(),
                pcmSHA256=hashlib.sha256(pcm.read_bytes()).hexdigest()))
    (output / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=FIXTURES)
    generate(parser.parse_args().output)
