import Foundation
import XCTest

@testable import OxideAVMP3

final class StreamEncoderTests: XCTestCase {
    private func encoder(
        _ rate: Int = 44100, _ kbps: Int = 128, _ mode: ChannelMode = .mono,
        _ configure: (inout MP3Encoder.Settings) -> Void = { _ in }
    ) throws -> MP3Encoder {
        var settings = MP3Encoder.Settings(sampleRate: rate, bitrateKbps: kbps, channelMode: mode)
        configure(&settings)
        return try MP3Encoder(settings: settings)
    }

    private func tone(_ index: Int) -> Int16 { Int16(8191 * sin(Double(index) * 0.061)) }

    func testSilentAndLowRateFrames() throws {
        // upstream-test: src/stream_encoder.rs::silent_frame_helper_matches_silent_encoder
        let silent = try encodeSilentFrame(makeSilentHeader(sampleRate: 44100, bitrateKbps: 128, mode: .mono))
        XCTAssertEqual(silent.count, 417)
        XCTAssertEqual(try MP3FrameHeader.parse(silent).version, .mpeg1)
        // upstream-test: src/stream_encoder.rs::silence_encode_then_decode_zero_bytes
        let mono = try encoder()
        try mono.pushSamples(Array(repeating: Int16.zero, count: 2304))
        let bytes = try mono.finish()
        XCTAssertGreaterThanOrEqual(bytes.count, 834)
        let decoder = MP3Decoder()
        try decoder.sendFrameBytes(Array(bytes.prefix(417)))
        guard case .audio(let frame) = try decoder.receiveFrame() else { return XCTFail() }
        XCTAssertEqual(frame.planes[0], Array(repeating: 0, count: 1152))
        // upstream-test: src/stream_encoder.rs::mpeg25_8khz_encode_produces_valid_stream
        let lsf = try encoder(8000, 32)
        try lsf.pushSamples((0..<3456).map(tone))
        let hdr = try MP3FrameHeader.parse(lsf.finish())
        XCTAssertEqual(hdr.version, .mpeg25)
        XCTAssertEqual(hdr.sampleRate, 8000)
        // upstream-test: src/stream_encoder.rs::mixed_blocks_accepted_at_8khz
        for rate in [8000, 12000] {
            let e = try encoder(rate, 32)
            for mode: MP3BlockMode in [
                .mixed, .automatic(threshold: 2, mixedThreshold: 6), .short,
                .automatic(threshold: 2, mixedThreshold: nil),
            ] {
                try e.setBlockMode(mode)
                XCTAssertEqual(e.settings.blockMode, mode)
            }
        }
    }

    func testCompletedFramesRetainOriginalModeWhenIntensityIsEnabled() throws {
        let e = try encoder(44100, 192, .stereo)
        let samples = (0..<2304).map(tone)
        try e.pushSamples(samples)
        try e.enableIntensityStereo(startBand: 8)
        try e.pushSamples(samples)
        let bytes = try e.finish()
        let first = try MP3FrameHeader.parse(bytes)
        let second = try MP3FrameHeader.parse(bytes[(try XCTUnwrap(first.frameLength))...])
        XCTAssertEqual(first.channelMode, .stereo)
        XCTAssertEqual(second.channelMode, .jointStereo)
        XCTAssertEqual(second.modeExtension, 1)
    }

    func testIncompleteStereoPairUsesIndependentChannelBuffers() throws {
        let odd = try encoder(44100, 192, .stereo)
        let aligned = try encoder(44100, 192, .stereo)
        try odd.pushSamples([Int16(1), 2, 3])
        try odd.pushSamples([Int16(4), 5])
        try aligned.pushSamples([Int16(1), 2, 3, 5, 4, 0])
        XCTAssertEqual(try odd.finish(), try aligned.finish())
    }

    func testCRCAndFrameCapacity() throws {
        let unprotected = try encoder()
        let protected = try encoder()
        // upstream-test: src/stream_encoder.rs::protection_bit_toggle_default_is_false
        XCTAssertFalse(protected.settings.crcEnabled)
        // upstream-test: src/stream_encoder.rs::protection_bit_toggle_round_trips
        for enabled in [true, false, true] {
            protected.setProtectionBit(enabled)
            XCTAssertEqual(protected.settings.crcEnabled, enabled)
        }
        let pcm = (0..<4608).map(tone)
        try protected.pushSamples(pcm)
        try unprotected.pushSamples(pcm)
        let plain = try unprotected.finish()
        let crc = try protected.finish()
        // upstream-test: src/stream_encoder.rs::crc_enabled_frame_length_unchanged
        XCTAssertEqual(plain.count, crc.count)
        var pos = 0
        var count = 0
        while pos < crc.count {
            let header = try MP3FrameHeader.parse(crc[pos...])
            XCTAssertTrue(header.crcProtected)
            XCTAssertFalse(try MP3FrameHeader.parse(plain[pos...]).crcProtected)
            // upstream-test: src/stream_encoder.rs::crc_value_matches_recomputed_crc
            let expected = crc16Layer3(header: Array(crc[pos..<pos + 4]), sideInfo: Array(crc[pos + 6..<pos + 23]))
            XCTAssertEqual(expected, UInt16(crc[pos + 4]) << 8 | UInt16(crc[pos + 5]))
            pos += try XCTUnwrap(header.frameLength)
            count += 1
        }
        XCTAssertEqual(count, 5)
    }

    func testStereoPositions() {
        // upstream-test: src/stream_encoder.rs::intensity_position_derivation_grid
        for (l, r, p): (Double, Double, Int) in [(1, 1, 3), (16, 1, 5), (1, 16, 1), (1, 0, 6), (0, 1, 0), (0, 0, 6)] {
            XCTAssertEqual(MP3Encoder.position(left: l, right: r, lsf: false), p)
        }
        // upstream-test: src/stream_encoder.rs::intensity_position_monotone_in_energy_ratio
        let sweep = (-30...30).map { MP3Encoder.position(left: pow(2, Double($0)), right: 1, lsf: false) }
        XCTAssertEqual(sweep, sweep.sorted())
        XCTAssertEqual(sweep.last, 6)
        // upstream-test: src/stream_encoder.rs::intensity_position_derivation_grid_lsf
        for (pos, unit) in [0, -1, 1, -2, 2, -3, 3].enumerated() {
            XCTAssertEqual(MP3Encoder.position(left: pow(2, Double(unit) / 2), right: 1, lsf: true), pos)
        }
        XCTAssertEqual(MP3Encoder.position(left: 0, right: 1, lsf: true), 5)
        XCTAssertEqual(MP3Encoder.position(left: 1, right: 0, lsf: true), 6)
    }

    func testIntensityConfigurationAndBound() throws {
        // upstream-test: src/stream_encoder.rs::intensity_constructors_arm_state_and_template_bits
        for (mode, bits): (MP3StereoCoding, Int) in [(.independent, 1), (.midSide, 3), (.automatic(), 1)] {
            let e = try encoder(44100, 192, .stereo) {
                $0.stereo = mode
                $0.intensityStartBand = 8
            }
            XCTAssertEqual(e.template.channelMode, .jointStereo)
            XCTAssertEqual(e.template.modeExtension, bits)
            XCTAssertEqual(e.settings.intensityStartBand, 8)
            // upstream-test: src/stream_encoder.rs::intensity_rejects_block_type_toggles
            try e.setBlockMode(.short)
            try e.setBlockMode(.automatic(threshold: 10, mixedThreshold: nil))
            if mode == .independent {
                try e.setBlockMode(.mixed)
            } else {
                XCTAssertThrowsError(try e.setBlockMode(.mixed))
            }
            XCTAssertThrowsError(try e.setBlockMode(.automatic(threshold: 10, mixedThreshold: 4)))
        }
        // upstream-test: src/stream_encoder.rs::intensity_start_sfb_out_of_range_rejected
        // upstream-test: src/stream_encoder.rs::enable_intensity_stereo_arms_and_rejects_mono
        let stereo = try encoder(44100, 192, .stereo)
        for band in [0, 21, 30] { XCTAssertThrowsError(try stereo.enableIntensityStereo(startBand: band)) }
        for band in [1, 8, 20] {
            try stereo.enableIntensityStereo(startBand: band)
            XCTAssertEqual(stereo.template.modeExtension, 1)
            XCTAssertEqual(stereo.settings.intensityStartBand, band)
        }
        XCTAssertThrowsError(try encoder().enableIntensityStereo(startBand: 8))
        // upstream-test: src/stream_encoder.rs::intensity_auto_adaptive_constructor_state
        let auto = try encoder(44100, 192, .stereo) {
            $0.intensityStartBand = 7
            $0.intensityAutoThreshold = 0.25
        }
        XCTAssertEqual(auto.template.modeExtension, 1)
        XCTAssertEqual(auto.settings.intensityAutoThreshold, 0.25)
        for (input, value) in [(2.0, 1.0), (-1, 0), (0.25, 0.25)] {
            auto.setAutomaticIntensityThreshold(input)
            XCTAssertEqual(auto.settings.intensityAutoThreshold, value)
        }
        stereo.setAutomaticIntensityThreshold(1)
        XCTAssertNil(stereo.settings.intensityAutoThreshold)
        // upstream-test: src/stream_encoder.rs::choose_intensity_bound_picks_low_stereo_tail
        let bands = longBandStarts(44100, .mpeg1)
        for (boundary, amplitude) in [(7, 1), (15, 1), (21, 1), (7, 0)] {
            let left = [Float](repeating: Float(amplitude), count: 576)
            var right = left
            for i in 0..<bands[boundary] { right[i] = -right[i] }
            var pair = [left, right]
            let coupled = auto.coupleIntensity(&pair, block: .init())
            XCTAssertEqual(coupled.long.firstIndex(where: { $0 != 7 }) ?? 21, boundary)
        }
    }

    func testAutomaticStereoPicker() throws {
        // upstream-test: src/stream_encoder.rs::auto_ms_picker_default_threshold_is_half
        let e = try encoder(44100, 192, .stereo) { $0.stereo = .automatic() }
        XCTAssertEqual(e.settings.stereo, .automatic(threshold: 0.5))
        XCTAssertEqual(e.template.modeExtension, 0)
        // upstream-test: src/stream_encoder.rs::auto_ms_picker_threshold_override_clamps
        for (input, value) in [(0.25, 0.25), (-1.0, 0), (9, 1)] {
            e.setAutomaticStereoThreshold(input)
            XCTAssertEqual(e.settings.stereo, .automatic(threshold: value))
        }
        // upstream-test: src/stream_encoder.rs::auto_ms_picker_threshold_override_noop_on_non_auto
        for mode: MP3StereoCoding in [.midSide, .independent] {
            let fixed = try encoder(44100, 192, .stereo) { $0.stereo = mode }
            fixed.setAutomaticStereoThreshold(0.1)
            XCTAssertEqual(fixed.settings.stereo, mode)
        }
        // upstream-test: src/stream_encoder.rs::auto_ms_picker_correlated_input_chooses_ms
        // upstream-test: src/stream_encoder.rs::auto_ms_picker_anticorrelated_input_chooses_lr
        // upstream-test: src/stream_encoder.rs::auto_ms_picker_zero_threshold_forces_lr_on_any_side_energy
        for (threshold, scale, want): (Double, Double, Int) in [(0.5, 1, 2), (0.5, -1, 0), (0, 0.97, 0)] {
            let enc = try encoder(44100, 192, .stereo) { $0.stereo = .automatic(threshold: threshold) }
            let pcm = (0..<2304).flatMap { i in [tone(i), Int16(Double(tone(i)) * scale)] }
            try enc.pushSamples(pcm)
            XCTAssertEqual(enc.frames.map(\.extensionBits), [want, want])
        }
    }

    private func quiet(_ kbps: Int, _ mode: ChannelMode, _ offset: Double? = nil) throws -> XminThresholds {
        let e = try encoder(44100, kbps, mode) {
            $0.thresholdInQuiet = true
            $0.thresholdInQuietOffsetDB = offset
        }
        XCTAssertEqual(e.settings.outerLoopThreshold, 1e6)
        return try XCTUnwrap(e.installedThresholds)
    }
    func testQuietThresholds() throws {
        // upstream-test: src/stream_encoder.rs::new_with_threshold_in_quiet_enables_outer_loop_and_per_band
        // upstream-test: src/stream_encoder.rs::new_with_threshold_in_quiet_offset_arms_outer_loop_and_per_band
        let low = try quiet(64, .mono)
        let high = try quiet(128, .mono)
        // upstream-test: src/stream_encoder.rs::new_with_threshold_in_quiet_carries_long_band_bowl_shape
        XCTAssertLessThan(low.long.min()!, low.long[0])
        XCTAssertLessThan(low.long.min()!, low.long[20])
        // upstream-test: src/stream_encoder.rs::new_with_threshold_in_quiet_applies_step3_offset_per_channel_bitrate
        // upstream-test: src/stream_encoder.rs::new_with_threshold_in_quiet_stereo_uses_per_channel_bitrate_for_step3
        XCTAssertEqual(try quiet(128, .stereo), low)
        XCTAssertEqual(try quiet(192, .stereo), high)
        // upstream-test: src/stream_encoder.rs::new_with_threshold_in_quiet_offset_minus12_matches_spec_high_bitrate_path
        // upstream-test: src/stream_encoder.rs::new_with_threshold_in_quiet_offset_zero_matches_spec_low_bitrate_path
        XCTAssertEqual(try quiet(64, .mono, -12), high)
        XCTAssertEqual(try quiet(128, .mono, 0), low)
        // upstream-test: src/stream_encoder.rs::new_with_threshold_in_quiet_offset_monotone_in_offset_db
        let mid = try quiet(64, .mono, -6)
        for i in low.long.indices {
            XCTAssertLessThan(high.long[i], mid.long[i])
            XCTAssertLessThan(mid.long[i], low.long[i])
            XCTAssertEqual(high.long[i] / low.long[i], pow(10, -1.2), accuracy: 1e-12)
        }
    }

    func testScfsi() throws {
        var a = ScaleFactors()
        var b = ScaleFactors()
        // upstream-test: src/stream_encoder.rs::scfsi_all_groups_reuse_when_granules_identical
        XCTAssertEqual(MP3Encoder.reuseGroups(a, b), Array(repeating: true, count: 4))
        // upstream-test: src/stream_encoder.rs::scfsi_no_reuse_when_all_bands_differ
        for i in b.long.indices { b.long[i] = 1 }
        XCTAssertEqual(MP3Encoder.reuseGroups(a, b), Array(repeating: false, count: 4))
        // upstream-test: src/stream_encoder.rs::scfsi_per_group_independence
        for i in 6..<16 { a.long[i] = 1 }
        XCTAssertEqual(MP3Encoder.reuseGroups(a, b), [false, true, true, false])
        // upstream-test: src/stream_encoder.rs::scfsi_reuse_auto_armed_by_default_disarmed_by_toggle
        let e = try encoder()
        XCTAssertTrue(e.settings.scfsiReuse)
        for value in [false, true] {
            e.setSCFSIReuse(value)
            XCTAssertEqual(e.settings.scfsiReuse, value)
        }
        // upstream-test: src/stream_encoder.rs::scfsi_disabled_when_either_granule_short
        try e.setBlockMode(.short)
        try e.pushSamples(Array(repeating: 0, count: 1152))
        XCTAssertEqual(e.frames.first?.side.scfsi[0], Array(repeating: false, count: 4))
    }
}
