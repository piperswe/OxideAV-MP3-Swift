import Foundation
import XCTest

@testable import OxideAVMP3

final class Model2EncoderTests: XCTestCase {
    private func encoder(_ rate: Int = 44100, _ stereo: Bool = false, outer: Bool = true) throws -> MP3Encoder {
        var settings = MP3Encoder.Settings(sampleRate: rate, bitrateKbps: 128, channelMode: stereo ? .stereo : .mono)
        settings.outerLoopThreshold = outer ? 1e6 : nil
        return try MP3Encoder(settings: settings)
    }

    private func sample(_ i: Int) -> Int16 {
        let gate = (i / 350).isMultiple(of: 2) ? 1.0 : 0.03
        return Int16(9000 * gate * sin(Double(i) * 2 * Double.pi * 9000 / 44100))
    }

    private func parsed(_ bytes: [UInt8]) throws -> [(MP3FrameHeader, SideInfo)] {
        var result = [(MP3FrameHeader, SideInfo)]()
        var pos = 0
        while pos < bytes.count {
            let h = try MP3FrameHeader.parse(bytes[pos...])
            let side = try parseSideInfo(h, Array(bytes[pos + 4..<pos + 4 + h.sideInfoLength]))
            result.append((h, side))
            pos += try XCTUnwrap(h.frameLength)
        }
        return result
    }

    func testPerBandInstallation() throws {
        let e = try encoder()
        let none = try encoder(outer: false)
        let lsf = try encoder(22050)
        var state = try XCTUnwrap(Model2Layer3State(sampleRate: 44100))
        let slab = (0..<576).map { Double(sample($0)) / 32768 }
        // upstream-test: src/stream_encoder.rs::model2_xmin_requires_outer_loop
        // upstream-test: src/stream_encoder.rs::auto_model2_requires_outer_loop
        XCTAssertThrowsError(try none.setPerBandThresholds(from: &state, granule: slab))
        XCTAssertThrowsError(try none.enableModel2())
        // upstream-test: src/stream_encoder.rs::model2_xmin_rejects_bad_granule_and_unsupported_rate
        // upstream-test: src/stream_encoder.rs::auto_model2_rejects_unsupported_rate
        XCTAssertThrowsError(try e.setPerBandThresholds(from: &state, granule: [0]))
        XCTAssertThrowsError(try lsf.setPerBandThresholds(from: &state, granule: slab))
        XCTAssertThrowsError(try lsf.enableModel2())
        // upstream-test: src/stream_encoder.rs::model2_xmin_installs_signal_dependent_threshold
        try e.setPerBandThresholds(from: &state, granule: slab)
        let long = try XCTUnwrap(e.installedThresholds?.long)
        XCTAssertTrue(long.allSatisfy { $0.isFinite && $0 > 0 })
        XCTAssertGreaterThan(long.max()!, 1.01 * long.min()!)
        // upstream-test: src/stream_encoder.rs::auto_model2_and_static_xmin_are_mutually_exclusive
        try e.enableModel2()
        XCTAssertNil(e.installedThresholds)
        XCTAssertTrue(e.settings.model2Psychoacoustics)
        try e.setPerBandThresholds(.uniform(100))
        XCTAssertEqual(e.installedThresholds, .uniform(100))
        XCTAssertFalse(e.settings.model2Psychoacoustics)
    }

    func testWindowCaptureAndDisarming() throws {
        let e = try encoder()
        // upstream-test: src/stream_encoder.rs::last_model2_window_switch_none_before_any_frame
        // upstream-test: src/stream_encoder.rs::model2_block_type_requires_model2_armed
        XCTAssertNil(e.windowDecision(granule: 0, channel: 0))
        XCTAssertThrowsError(try e.setBlockMode(.model2))
        try e.enableModel2()
        XCTAssertNil(e.windowDecision(granule: 0, channel: 0))
        // upstream-test: src/stream_encoder.rs::model2_block_type_mutually_exclusive_with_energy_auto_and_force
        for mode: MP3BlockMode in [.automatic(threshold: 4, mixedThreshold: nil), .model2, .short, .model2] {
            try e.setBlockMode(mode)
            XCTAssertEqual(e.settings.blockMode, mode)
        }
        try e.pushSamples((0..<1728).map(sample))
        // upstream-test: src/stream_encoder.rs::last_model2_window_switch_populated_after_encode
        for g in 0..<2 {
            let d = try XCTUnwrap(e.windowDecision(granule: g, channel: 0))
            XCTAssertTrue(d.perceptualEntropy.isFinite)
            XCTAssertEqual(d.attack, d.perceptualEntropy > 1800)
        }
        // upstream-test: src/stream_encoder.rs::last_model2_window_switch_rejects_out_of_range
        XCTAssertNil(e.windowDecision(granule: 2, channel: 0))
        XCTAssertNil(e.windowDecision(granule: 0, channel: 1))
        // upstream-test: src/stream_encoder.rs::auto_model2_threshold_is_spectrally_shaped_not_flat
        // upstream-test: src/stream_encoder.rs::model2_block_type_keeps_per_band_xmin_installed
        let long = try XCTUnwrap(e.installedThresholds?.long)
        XCTAssertTrue(long.allSatisfy { $0 > 0 && $0.isFinite })
        XCTAssertGreaterThan(long.max()!, long.min()! * 1.01)
        // upstream-test: src/stream_encoder.rs::last_model2_window_switch_cleared_when_mode_disarmed
        // upstream-test: src/stream_encoder.rs::model2_block_type_disarmed_when_model2_disarmed
        try e.setPerBandThresholds(.uniform(42))
        XCTAssertFalse(e.settings.model2Psychoacoustics)
        XCTAssertEqual(e.settings.blockMode, .long)
        XCTAssertNil(e.windowDecision(granule: 0, channel: 0))
    }

    func testEmissionAgreesWithCapture() throws {
        let e = try encoder()
        try e.enableModel2()
        try e.setBlockMode(.model2)
        var attacks = [Bool]()
        for i in 0..<5 {
            let start = i == 0 ? 0 : i * 1152 + 576
            let end = (i + 1) * 1152 + 576
            try e.pushSamples((start..<end).map(sample))
            attacks += try (0..<2).map { try XCTUnwrap(e.windowDecision(granule: $0, channel: 0)).attack }
        }
        let frames = try parsed(e.finish())
        let types = frames.flatMap { $0.1.granules.map { $0[0].blockType } }
        // upstream-test: src/stream_encoder.rs::model2_block_type_matches_captured_attack_after_single_frame
        // upstream-test: src/stream_encoder.rs::model2_block_type_per_frame_capture_matches_emission
        var scheduler = BlockTypeStateMachine()
        for i in 0..<attacks.count - 1 {
            XCTAssertEqual(types[i], scheduler.step(attacks[i], attacks[i + 1]))
        }
        // upstream-test: src/stream_encoder.rs::model2_block_type_emits_valid_c152_sequence
        var previous = BlockType.long
        for next in types {
            switch previous {
            case .long, .end: XCTAssertTrue(next == .long || next == .start)
            case .start: XCTAssertEqual(next, .short)
            case .short: XCTAssertTrue(next == .short || next == .end)
            }
            previous = next
        }
    }

    func testStableToneAndIntensity() throws {
        // upstream-test: src/stream_encoder.rs::model2_block_type_steady_tone_stays_long
        let mono = try encoder()
        try mono.enableModel2()
        try mono.setBlockMode(.model2)
        try mono.pushSamples((0..<4608).map { Int16(8000 * sin(Double($0) * 2 * Double.pi * 1000 / 44100)) })
        XCTAssertTrue(mono.lastWindowDecisions.allSatisfy { $0[0]?.attack == false })
        for (_, side) in try parsed(mono.finish()) {
            XCTAssertTrue(side.granules.allSatisfy { $0[0].blockType == .long && !$0[0].windowSwitchingFlag })
        }
        // upstream-test: src/stream_encoder.rs::model2_block_type_accepts_intensity_coupling
        // upstream-test: src/stream_encoder.rs::model2_intensity_emits_valid_joint_intensity_frames
        // upstream-test: src/stream_encoder.rs::auto_model2_end_to_end_encodes_decodable_frames
        var runs = [[UInt8]]()
        for _ in 0..<2 {
            let stereo = try encoder(44100, true)
            try stereo.enableIntensityStereo(startBand: 8)
            try stereo.enableModel2()
            try stereo.setBlockMode(.model2)
            let pcm = (0..<4608).flatMap { i in [sample(i), sample(i + 43)] }
            try stereo.pushSamples(pcm)
            let bytes = try stereo.finish()
            runs.append(bytes)
            let frames = try parsed(bytes)
            let decoder = MP3Decoder()
            XCTAssertGreaterThanOrEqual(frames.count, 4)
            var pos = 0
            for (h, side) in frames {
                XCTAssertEqual(h.channelMode, .jointStereo)
                XCTAssertEqual(h.modeExtension & 1, 1)
                for row in side.granules {
                    XCTAssertEqual(row[0].blockType, row[1].blockType)
                    XCTAssertEqual(row[0].windowSwitchingFlag, row[1].windowSwitchingFlag)
                    XCTAssertEqual(row[0].mixedBlockFlag, row[1].mixedBlockFlag)
                }
                let end = pos + (try XCTUnwrap(h.frameLength))
                try decoder.sendFrameBytes(Array(bytes[pos..<end]))
                guard case .audio(let audio) = try decoder.receiveFrame() else { return XCTFail() }
                XCTAssertEqual(audio.sampleCount, 1152)
                pos = end
            }
        }
        XCTAssertEqual(runs[0], runs[1])
    }

    func testSpectralAnalysisAndSynthesis() throws {
        // upstream-test: src/stream_encoder.rs::inverse_alias_roundtrip_long_block
        let original = (0..<576).map { sin(Float($0) * 0.137) * 1000 }
        var spectrum = aliasReduce(original, GranuleChannel())
        MP3Encoder.inverseAlias(&spectrum, subbands: 32)
        for (a, b) in zip(spectrum, original) { XCTAssertEqual(a, b, accuracy: 0.01) }
        // upstream-test: src/stream_encoder.rs::lossless_chain_finds_unit_gain_scale_factor
        // upstream-test: src/stream_encoder.rs::in_process_roundtrip_sine_psnr
        for quantized in [false, true] {
            let e = try encoder()
            let input = (0..<6912).map { 0.5 * sin(Float($0) * 2 * Float.pi * 440 / 44100) }
            var output = [Float]()
            var hybrid = IMDCTState()
            var synth = SynthState()
            let sf = ScaleFactors()
            for start in stride(from: 0, to: input.count, by: 576) {
                var bins = e.spectrum(Array(input[start..<start + 576]), channel: 0, block: .init())
                var gc = MP3Encoder.Block().side
                if quantized {
                    gc.globalGain = searchMagnitudeClamp(bins, gc, sf, 44100, .mpeg1).globalGain
                    bins = requantize(quantize(bins, gc, sf, 44100, .mpeg1), gc, sf, 44100, .mpeg1)
                }
                output += synthGranule(imdctGranule(aliasReduce(bins, gc), gc, &hybrid), &synth)
            }
            XCTAssertGreaterThan(output[2880...].map(abs).max()!, 0.05)
            if quantized {
                let delay = MP3Encoder.endToEndDelay
                let mse =
                    (2880..<input.count).map { pow(Double(input[$0 - delay] - output[$0]), 2) }
                    .reduce(0, +) / Double(input.count - 2880)
                XCTAssertGreaterThan(-10 * log10(mse), 20)
            }
        }
    }
}
