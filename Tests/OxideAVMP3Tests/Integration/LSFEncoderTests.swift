import Foundation
import XCTest
@testable import OxideAVMP3

/// Upstream measures peak SNR after eight warmup granules and 1057 samples of codec delay.
func assertEncoderPSNR(_ source: [Int16], _ decoded: [Int16], above threshold: Double,
                       minimumCount: Int = 0, file: StaticString = #filePath, line: UInt = #line) {
    let warmup = 8 * 576
    let head = warmup + 1057
    let count = min(source.count - warmup, decoded.count - head)
    XCTAssertGreaterThan(count, minimumCount, file: file, line: line)
    guard count > 0 else { return }
    var error: Double = 0
    for i in 0..<count {
        let delta = Double(source[warmup + i]) - Double(decoded[head + i])
        error += delta * delta
    }
    let psnr = 10 * log10(Double(Int16.max) * Double(Int16.max) * Double(count) / error)
    XCTAssertGreaterThan(psnr, threshold, file: file, line: line)
}

func lsfStereoPCM(_ left: [Int16], _ right: [Int16]) -> [Int16] {
    zip(left, right).flatMap { [$0, $1] }
}

final class LSFEncoderTests: XCTestCase {
    private func mono(_ rate: Int, _ bitrate: Int, _ frequency: Float, samples: Int? = nil,
                      psnr: Double = 20, configure: (inout EncoderConfig) -> Void = { _ in }) throws -> [EncodedFrame] {
        let pcm = integrationSine(samples ?? rate, rate: rate, frequencies: [frequency])
        var settings = EncoderConfig(sampleRate: rate, bitrateKbps: bitrate, channelMode: .mono)
        configure(&settings)
        let bytes = try integrationEncode(pcm, with: settings)
        let planes = try integrationDecode(bytes)
        XCTAssertEqual(planes.count, 1)
        assertEncoderPSNR(pcm, try XCTUnwrap(planes.first), above: psnr)
        let frames = try EncodedFrame.walk(bytes)
        let first = try XCTUnwrap(frames.first)
        XCTAssertEqual(first.header.version, rate < 16000 ? .mpeg25 : .mpeg2)
        XCTAssertEqual(first.header.sampleRate, rate)
        XCTAssertEqual(first.header.samplesPerFrame, 576)
        return frames
    }

    // upstream-test: tests/lsf_encoder_roundtrip.rs::lsf_mono_22050_sine_roundtrip
    func testMono22050() throws {
        let frames = try mono(22050, 64, 440)
        XCTAssertEqual(frames.count, (22050 + 1057 + 575) / 576)
        for frame in frames {
            XCTAssertEqual(frame.header.version, .mpeg2)
            XCTAssertEqual(frame.header.samplesPerFrame, 576)
            XCTAssertEqual(frame.header.bitrateKbps, 64)
            XCTAssertTrue(frame.side.lsf)
            XCTAssertEqual(frame.side.granuleCount, 1)
            XCTAssertEqual(frame.side.byteLength, 9)
        }
    }

    // upstream-test: tests/lsf_encoder_roundtrip.rs::lsf_mono_24000_and_16000_roundtrip
    func testMono24000And16000() throws {
        for (rate, bitrate) in [(24000,64), (16000,48)] {
            _ = try mono(rate, bitrate, 330, samples: rate / 2)
        }
    }

    // upstream-test: tests/lsf_encoder_roundtrip.rs::mpeg25_mono_11025_roundtrip
    func testMono11025() throws { _ = try mono(11025, 32, 220) }

    // upstream-test: tests/lsf_encoder_roundtrip.rs::mpeg25_mono_12000_roundtrip
    func testMono12000() throws { _ = try mono(12000, 32, 300) }

    // upstream-test: tests/lsf_encoder_roundtrip.rs::mpeg25_mono_8000_roundtrip
    func testMono8000() throws { _ = try mono(8000, 32, 1000) }

    // upstream-test: tests/lsf_encoder_roundtrip.rs::mpeg25_mono_8000_short_blocks_band_aligned_roundtrip
    func test8000ShortBandAlignment() throws {
        let frames = try mono(8000, 32, 1200, samples: 10000, psnr: 18) { $0.blockMode = .short }
        XCTAssertTrue(frames.allSatisfy { $0.granules[0][0].shortBlock })
    }

    // upstream-test: tests/lsf_encoder_roundtrip.rs::mpeg25_threshold_in_quiet_psychoacoustic_roundtrip_all_rates
    func testThresholdInQuietRoundtrip() throws {
        for rate in [8000,11025,12000] {
            _ = try mono(rate, 32, 700, psnr: 18) { $0.thresholdInQuiet = true }
        }
    }

    // upstream-test: tests/lsf_encoder_roundtrip.rs::mpeg25_threshold_in_quiet_band_vector_is_band_aligned
    func testThresholdInQuietBands() throws {
        for rate in [8000,11025,12000] {
            let long = XminThresholds.thresholdInQuiet(sampleRate: rate, version: .mpeg25, bitrateKbpsPerChannel: 32).long.prefix(21)
            XCTAssertTrue(long.allSatisfy { $0.isFinite && $0 > 0 })
            XCTAssertGreaterThan(try XCTUnwrap(long.max()) / XCTUnwrap(long.min()), 4)
        }
    }

    private func stereo(ms: Bool) throws {
        let left = integrationSine(11025, rate: 22050, frequencies: [440], amplitude: ms ? 0.5 : 0.45)
        let right = integrationSine(11025, rate: 22050, frequencies: [ms ? 440 : 660], amplitude: ms ? 0.4 : 0.45)
        var settings = EncoderConfig(sampleRate: 22050, bitrateKbps: 128, channelMode: .stereo)
        if ms { settings.stereo = .midSide }
        let bytes = try integrationEncode(lsfStereoPCM(left, right), with: settings)
        for frame in try EncodedFrame.walk(bytes) {
            XCTAssertEqual(frame.side.byteLength, 17)
            if ms {
                XCTAssertEqual(frame.header.channelMode, .jointStereo)
                XCTAssertEqual(frame.header.modeExtension & 2, 2)
                XCTAssertEqual(frame.header.version, .mpeg2)
            }
        }
        let planes = try integrationDecode(bytes)
        XCTAssertEqual(planes.count, 2)
        for (pcm, plane) in zip([left,right], planes) { assertEncoderPSNR(pcm, plane, above: 20) }
    }

    // upstream-test: tests/lsf_encoder_roundtrip.rs::lsf_stereo_22050_independent_roundtrip
    func testIndependentStereo() throws { try stereo(ms: false) }

    // upstream-test: tests/lsf_encoder_roundtrip.rs::lsf_ms_joint_stereo_roundtrip
    func testMidSide() throws { try stereo(ms: true) }

    // upstream-test: tests/lsf_encoder_roundtrip.rs::lsf_outer_loop_writes_scalefac_compress_399
    func testOuterLoopCompress() throws {
        let frames = try mono(22050, 64, 880, samples: 11025) { $0.outerLoopThreshold = 1e6 }
        let active = frames.map { $0.granules[0][0] }.filter { $0.part23Length > 0 }
        XCTAssertFalse(active.isEmpty)
        XCTAssertTrue(active.allSatisfy { $0.scalefacCompress == 399 })
    }

    // upstream-test: tests/lsf_encoder_roundtrip.rs::lsf_force_short_blocks_roundtrip
    func testForcedShort() throws {
        let frames = try mono(22050, 64, 550, samples: 11025, psnr: 10) { $0.blockMode = .short }
        XCTAssertTrue(frames.allSatisfy { $0.granules[0][0].shortBlock })
    }

    // upstream-test: tests/lsf_encoder_roundtrip.rs::lsf_crc_frames_carry_valid_checksum
    func testProtectedChecksums() throws {
        var settings = EncoderConfig(sampleRate: 22050, bitrateKbps: 64, channelMode: .mono)
        settings.crcEnabled = true
        let bytes = try integrationEncode(integrationSine(22050 / 4, rate: 22050), with: settings)
        let frames = try EncodedFrame.walk(bytes)
        XCTAssertFalse(frames.isEmpty)
        for frame in frames {
            let data = Array(frame.frame.data)
            XCTAssertTrue(frame.header.crcProtected)
            let checksum = UInt16(data[4]) << 8 | UInt16(data[5])
            XCTAssertEqual(checksum, crc16Layer3(header: Array(data.prefix(4)), sideInfo: Array(data[6..<15])))
        }
        XCTAssertFalse(try XCTUnwrap(integrationDecode(bytes).first).isEmpty)
    }

    // upstream-test: tests/lsf_encoder_roundtrip.rs::lsf_vbr_picks_indices_on_lsf_ladder
    func testVBRLadder() throws {
        var settings = EncoderConfig(sampleRate: 22050, bitrateKbps: 64, channelMode: .mono)
        settings.vbr = 16...64
        let bytes = try integrationEncode(integrationSine(11025, rate: 22050), with: settings)
        for frame in try EncodedFrame.walk(bytes) {
            XCTAssertTrue((16...64).contains(try XCTUnwrap(frame.header.bitrateKbps)))
        }
        XCTAssertFalse(try XCTUnwrap(integrationDecode(bytes).first).isEmpty)
        settings.vbr = 16...320
        XCTAssertThrowsError(try MP3Encoder(settings: settings))
    }

    // upstream-test: tests/lsf_encoder_roundtrip.rs::lsf_intensity_constructors_build
    func testIntensityConstructors() throws {
        for mode in [MP3StereoCoding.independent, .midSide, .automatic()] {
            var settings = EncoderConfig(sampleRate: 22050, bitrateKbps: 64, channelMode: .stereo)
            settings.stereo = mode
            settings.intensityStartBand = 7
            XCTAssertNoThrow(try MP3Encoder(settings: settings))
        }
    }

    // upstream-test: tests/lsf_encoder_roundtrip.rs::lsf_auto_block_type_accepted
    func testAutomaticBlockTypes() throws {
        for mixed in [nil, 0.5] as [Double?] {
            let encoder = try MP3Encoder(sampleRate: 22050, bitrateKbps: 64, channelMode: .mono)
            let mode = MP3BlockMode.automatic(threshold: 2, mixedThreshold: mixed)
            try encoder.setBlockMode(mode)
            XCTAssertEqual(encoder.settings.blockMode, mode)
        }
    }
}
