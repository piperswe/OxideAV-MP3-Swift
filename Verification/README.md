# Verification

The library builds and tests offline. Run `swift test` and `swift test -c release` at the package root. The additional tools below apply only to verification.

## Results for the v0.1.4 port

| Check | Result |
| --- | --- |
| Offline debug and release | Each suite contains 1,270 XCTest declarations and 67 Swift Testing declarations. With the optional inputs and tools disabled, 14 original-corpus tests, eight external-tool tests and one generated-corpus test report skips. |
| Pinned upstream test inventory | All 1,169 unit cases and all 253 integration cases across 43 integration files mapped to Swift. |
| Additional Swift coverage | 18 additional test declarations cover public Swift APIs, buffer boundaries, streaming behavior, thresholds and independent recordings. The inventory counts parameterized declarations once. |
| Same-host Rust parity | All 92 vectors passed on macOS arm64 and Ubuntu arm64, including exact encoded bytes, decoded samples and packet or format events. |
| Interoperability | FFmpeg, ffprobe, LAME and mpg123 ran on both hosts. Of 960 encoder configurations, 952 were supported. In 933 cases the Swift decoder agreed with both external decoders at the upstream tolerance, and in 19 it agreed with one. Of 970 externally encoded streams, 969 agreed with both decoders and one agreed with one. All 18 registry configurations and all 39 validator stimuli passed. |
| Wider encoder comparison | On macOS, identical input WAVs yielded identical MP3 bytes for every one of the 952 supported configurations in the encoder matrix. |
| Original external corpus | The 14 tests that need the upstream workspace's original recordings reported explicit skips. The corresponding checks ran on separately generated recordings. All 31 audio fixtures distributed in the release tag are bundled. |

## Compare Rust and Swift on the same host

Run `python3 Verification/parity.py` with Swift 6.1 or newer and Rust 1.95 or newer installed. Cargo downloads dependencies on the first build. The runner builds both executable drivers in release mode, compares decoded interleaved signed 16-bit samples, packet timing, frame lengths, format events, gapless metadata, and checks every encoded byte. A mismatch identifies the case and the first differing byte, sample, or trace line. Use `--filter decode:free-format` or `--filter encode:44100/2` to isolate a case.

The suite covers all nine rates, mono and stereo, tagged and free-format inputs, and splices. It compares final file bytes from both the direct encoder and the packet encoder followed by the muxer.

The Rust driver uses oxideav-mp3 0.1.4 from crates.io. Its packaged `.cargo_vcs_info.json` identifies commit `9c8508ecef43080d155950c161bd7ab0dafff345`. The crate SHA-256 is `32cac68f81027f049d176ec97dfe79738c0fe3f4ad89096b6b75abbbca982d98`. The verification lockfile pins oxideav-core 0.1.43 and the runtime dependency versions from the published codec lockfile. [Tagged source](https://github.com/OxideAV/oxideav-mp3/tree/v0.1.4)

## Benchmark Rust and Swift on the same host

Run `python3 Verification/benchmark.py` with Swift, Rust, and FFmpeg with libmp3lame installed. The runner builds the same release drivers as the parity suite. It measures four three-second synthetic inputs across MPEG-1, MPEG-2, and MPEG-2.5, including a dense-spectrum MPEG-1 stereo input. Encoding runs from preloaded Int16 samples to an in-memory MP3. Decoding runs from preloaded MP3 bytes through the demuxer to planar Int16 samples. The timed regions include codec initialization and flush. Fixture generation, file I/O, trace formatting, and the first warm-up pass are outside those regions.

The report gives median milliseconds per stream over seven trials and the Swift-to-Rust elapsed-time ratio. The runner rotates the timing order and checks output counts. Use the parity suite to verify actual output bytes and samples. Pass `--rust` and `--swift` to use prebuilt drivers, and `--baseline` to include a second Swift release driver built with the same benchmark code against an earlier codec revision.

## Audit test origins

Run `python3 Verification/coverage.py --upstream /path/to/oxideav-mp3 --details` against the pinned source. The audit compares the committed inventory with the Rust test declarations and requires a corresponding Swift test for each of the 1,169 unit and 253 integration cases. It also lists the additional Swift tests separately. Use `--report` for a progress report that permits outstanding ports. Supply `--test-list /path/to/list.txt` with the output of `swift test list` to verify SwiftPM discovered the functions. Each line in `upstream-tests.txt` identifies an original source file and test function.

A translated test can use the Rust test function name verbatim. For a parameterized or renamed test, place `// upstream-test: src/example.rs::original_name` on the test or next to the case assertions. Use a qualified marker when the same function name appears in multiple Rust modules. The audit checks test mappings. Run the suites to check code behavior.

## Fixture provenance

The `Fixtures/splice`, `Fixtures/output_params`, and `Fixtures/stream_params` resources are from the pinned MIT-licensed upstream repository, with its generation scripts. The separately generated `Fixtures/independent` corpus contains nine deterministic recordings at 8–48 kHz. The input is a synthetic integer triangle wave with alternating high-frequency bursts and different frequencies in each channel. FFmpeg with libmp3lame encoded the MP3s. FFmpeg independently decoded the raw little-endian signed PCM, and ffprobe measured packet offsets and sizes. These resources are redistributable under the package license.

Run `python3 Verification/generate_corpus.py --output /tmp/mp3-corpus` to regenerate the recordings separately and compare them with the checked-in files. The committed manifest includes both audio digests. Generation used FFmpeg 9.0.2 and LAME 4.0 on macOS. Other versions can change encoder output. The offline tests use the original measurement rather than regenerating the expectation from Swift. Every file uses the complete frame timeline and the normalized RMS bound of 0.0002 from the upstream independent decoder tests. All nine reference decodes were checked against the pinned Rust implementation when the corpus was recorded.

The two tagged streams under `Fixtures/reference_pcm` exercise the 22.05 kHz stereo and 11.025 kHz mono reference checks offline. Their `generate.sh` creates 0.8-second signals with FFmpeg/libmp3lame and independently decodes gapless 16-bit WAVs. The original fixture tests run separately through `OXIDEAV_MP3_CORPUS`.

## External implementations

Install the ffmpeg, ffprobe, lame, and mpg123 executables. Run `OXIDEAV_MP3_BLACKBOX=1 OXIDEAV_MP3_VALIDATOR_DECODE='ffmpeg -v error -y -i {IN} -c:a pcm_s16le {OUT}' swift test -c release`. The interoperability CI jobs install these tools before running the same tests.

## Upstream documentation corpus

Set `OXIDEAV_MP3_CORPUS` to the upstream workspace's `docs/audio/mp3/fixtures` directory and run `swift test -c release`. Its 16 Layer III fixture directories contain `input.mp3`, `trace.txt`, and `expected.wav`. The tests check packet offsets and timing, Xing and ID3v2 fields, CBR seeking, gapless durations and independently decoded PCM. The waveform comparison measures the strongest channel's alignment, requires the upstream 1,105-sample lag and compares steady-state error across every channel. Each test reports a skip if its original files are unavailable. A malformed file or a failed comparison fails the test.

For the redistributable replacement recordings, run the following from the package root with Python 3, Rust, LAME, FFmpeg and ffprobe available.

```sh
replacement_dir=$(mktemp -d)
python3 Verification/generate_docs_corpus.py --output "$replacement_dir"
OXIDEAV_MP3_REPLACEMENT_CORPUS="$replacement_dir" swift test -c release --filter ReplacementCorpusTests
```

The generator measures packet positions and independently decodes all 16 WAV references with FFmpeg. It uses the pinned Rust encoder for forced short blocks, mixed blocks and MPEG-1 intensity stereo, and checks those features in frame headers and side information. The replacement suite applies the same nine documentation checks, including the 1,105-sample alignment and normalized RMS error below 0.0002. The separate upstream tests report skips when the original files are unavailable.
