import Foundation
import XCTest
@testable import OxideAVMP3

final class JointStereoCodingTests: XCTestCase {
    private typealias P = JointStereoProbe

    private func signal(_ n: Int, _ stereo: MP3StereoCoding) -> [Int16] {
        P.signal(n) { _, t in
            let a = P.tone(t, 440)
            return stereo == .independent ? (a * 0.5, P.tone(t, 880) * 0.5) : (a * 0.7, a * 0.3)
        }
    }

    private func checkTone(_ stereo: MP3StereoCoding) throws {
        let pcm = signal(P.rate, stereo)
        let bytes = try P.encode(pcm, stereo: stereo)
        let frames = try EncodedFrame.walk(bytes)
        XCTAssertGreaterThan(bytes.count, 2000)
        XCTAssertTrue((38...40).contains(frames.count))
        for f in frames { P.checkHeader(f, mode: stereo == .independent ? .stereo : .jointStereo, bits: stereo == .midSide ? 2 : 0) }
        let channels = try integrationDecode(bytes)
        for value in try P.psnr(pcm, channels) { XCTAssertGreaterThan(value, 20) }
        if stereo == .independent {
            let n = min(channels[0].count - P.head, pcm.count / 2 - P.warmup)
            for ch in 0..<2 {
                let samples = channels[ch][P.head..<P.head + n]
                let primary = P.power(samples, ch == 0 ? 440 : 880)
                let leak = P.power(samples, ch == 0 ? 880 : 440)
                XCTAssertGreaterThan(sqrt(primary), 4 * sqrt(leak))
            }
        }
    }

    private func checkSilence(_ stereo: MP3StereoCoding) throws {
        let bytes = try P.encode(Array(repeating: 0, count: 3 * 1152 * 2), stereo: stereo)
        if stereo == .midSide {
            for frame in try EncodedFrame.walk(bytes) { P.checkHeader(frame, bits: 2) }
        }
        for channel in try integrationDecode(bytes) {
            XCTAssertLessThanOrEqual(channel.dropFirst(2 * 1152).map(\.magnitude).max() ?? 0, 16)
        }
    }

    private func checkLayout(_ stereo: MP3StereoCoding) throws {
        let bytes = try P.encode(signal(2304, stereo), stereo: stereo)
        let frame = try XCTUnwrap(EncodedFrame.walk(bytes).first)
        XCTAssertEqual(bytes[0], 0xff)
        XCTAssertEqual(bytes[1] & 0xe0, 0xe0)
        P.checkHeader(frame, mode: stereo == .independent ? .stereo : .jointStereo, bits: stereo == .midSide ? 2 : 0)
    }

    // upstream-test: tests/stereo_encoder_roundtrip.rs::stereo_one_second_self_decode_per_channel_psnr
    func testStereoOneSecondSelfDecodePerChannelPsnr() throws { try checkTone(.independent) }
    // upstream-test: tests/stereo_encoder_roundtrip.rs::stereo_silence_decodes_to_near_zero_both_channels
    func testStereoSilenceDecodesToNearZeroBothChannels() throws { try checkSilence(.independent) }
    // upstream-test: tests/stereo_encoder_roundtrip.rs::stereo_mono_first_frame_byte_layout
    func testStereoMonoFirstFrameByteLayout() throws { try checkLayout(.independent) }
    // upstream-test: tests/joint_stereo_ms_roundtrip.rs::joint_stereo_ms_one_second_self_decode_psnr
    func testJointStereoMsOneSecondSelfDecodePsnr() throws { try checkTone(.midSide) }
    // upstream-test: tests/joint_stereo_ms_roundtrip.rs::joint_stereo_ms_silence_decodes_to_near_zero_both_channels
    func testJointStereoMsSilenceDecodesToNearZeroBothChannels() throws { try checkSilence(.midSide) }
    // upstream-test: tests/joint_stereo_ms_roundtrip.rs::joint_stereo_ms_first_frame_byte_layout
    func testJointStereoMsFirstFrameByteLayout() throws { try checkLayout(.midSide) }

    // upstream-test: tests/joint_stereo_ms_roundtrip.rs::joint_stereo_ms_recovers_l_minus_r_pan
    func testJointStereoMsRecoversLMinusRPan() throws {
        let pcm = P.signal(P.rate / 2) { _, t in (P.tone(t, 440) * 0.9, P.tone(t, 440) * 0.1) }
        let audio = try integrationDecode(P.encode(pcm, stereo: .midSide))
        XCTAssertGreaterThan(audio[0].count, P.head + 4096)
        let sums = audio.map { $0[P.head..<P.head + 4096].reduce(0) { $0 + Int($1.magnitude) } }
        XCTAssertGreaterThan(sums[0], 3 * sums[1])
    }

    // upstream-test: tests/joint_stereo_auto_roundtrip.rs::auto_picker_correlated_one_second_self_decode_psnr
    func testAutoPickerCorrelatedOneSecondSelfDecodePsnr() throws {
        let pcm = signal(P.rate, .automatic())
        let bytes = try P.encode(pcm, stereo: .automatic())
        let frames = try EncodedFrame.walk(bytes)
        XCTAssertGreaterThan(frames.count, 30)
        for frame in frames.dropFirst() { P.checkHeader(frame, bits: 2) }
        for value in try P.psnr(pcm, integrationDecode(bytes)) { XCTAssertGreaterThan(value, 20) }
    }

    // upstream-test: tests/joint_stereo_auto_roundtrip.rs::auto_picker_anticorrelated_steady_state_picks_lr
    func testAutoPickerAnticorrelatedSteadyStatePicksLr() throws {
        let pcm = P.signal(P.rate / 2) { _, t in (0.5 * P.tone(t, 440), -0.5 * P.tone(t, 440)) }
        let frames = try EncodedFrame.walk(P.encode(pcm, stereo: .automatic()))
        XCTAssertGreaterThan(frames.count, 10)
        for frame in frames.dropFirst(2) { P.checkHeader(frame, bits: 0) }
    }

    // upstream-test: tests/joint_stereo_auto_roundtrip.rs::auto_picker_mixed_stream_flips_mode_extension_mid_stream
    func testAutoPickerMixedStreamFlipsModeExtensionMidStream() throws {
        let pcm = P.signal(P.rate) { i, t in
            let a = 0.5 * P.tone(t, 440)
            return (a, i < P.rate / 2 ? a : -a)
        }
        let frames = try EncodedFrame.walk(P.encode(pcm, stereo: .automatic()))
        XCTAssertEqual(Set(frames.map { $0.header.modeExtension }), [0, 2])
    }

    // upstream-test: tests/joint_stereo_auto_roundtrip.rs::auto_picker_silence_does_not_panic
    func testAutoPickerSilenceDoesNotPanic() throws {
        let bytes = try P.encode(Array(repeating: 0, count: 4 * 1152 * 2), stereo: .automatic())
        let frames = try EncodedFrame.walk(bytes)
        XCTAssertFalse(bytes.isEmpty)
        XCTAssertFalse(frames.isEmpty)
        for frame in frames { P.checkHeader(frame, bits: 2) }
    }
}
