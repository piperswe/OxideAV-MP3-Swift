import Foundation
import XCTest

@testable import OxideAVMP3

final class PacketEncoderTests: XCTestCase {
    typealias Configuration = MP3PacketEncoder.Configuration

    func testInputAndOutputParameters() throws {
        // upstream-test: src/codec_encoder.rs::make_encoder_requires_sample_rate_and_channels
        // upstream-test: src/codec_encoder.rs::make_encoder_rejects_more_than_two_channels
        // upstream-test: src/codec_encoder.rs::make_encoder_with_threshold_in_quiet_rejects_more_than_two_channels
        // upstream-test: src/codec_encoder.rs::make_encoder_with_threshold_in_quiet_offset_rejects_more_than_two_channels
        // upstream-test: src/codec_encoder.rs::make_encoder_with_threshold_in_quiet_requires_sample_rate
        // upstream-test: src/codec_encoder.rs::make_encoder_with_threshold_in_quiet_offset_requires_sample_rate
        for config: Configuration in [.standard, .thresholdInQuiet(), .thresholdInQuiet(offsetDB: -6)] {
            for (rate, channels): (Int?, Int?) in [(nil, nil), (nil, 1), (44100, nil), (44100, 3)] {
                XCTAssertThrowsError(try MP3PacketEncoder(sampleRate: rate, channels: channels, configuration: config))
            }
            // upstream-test: src/codec_encoder.rs::make_encoder_accepts_stereo
            // upstream-test: src/codec_encoder.rs::make_encoder_builds_and_reports_output_params
            // upstream-test: src/codec_encoder.rs::make_encoder_with_threshold_in_quiet_accepts_stereo
            // upstream-test: src/codec_encoder.rs::make_encoder_with_threshold_in_quiet_constructs_and_reports_params
            // upstream-test: src/codec_encoder.rs::make_encoder_with_threshold_in_quiet_offset_constructs_and_reports_params
            for channels in [1, 2] {
                let e = try MP3PacketEncoder(
                    sampleRate: 44100, channels: channels, bitrate: 128000, configuration: config)
                XCTAssertEqual(e.format.channelMode.channels, channels)
                XCTAssertEqual(e.format.sampleRate, 44100)
                XCTAssertEqual(e.format.bitrateKbps, 128)
                XCTAssertEqual(e.codecID, "mp3")
                XCTAssertEqual(e.waveFormat, 0x55)
            }
        }
        // upstream-test: src/codec_encoder.rs::make_encoder_with_outer_loop_constructs
        let outer = try MP3PacketEncoder(sampleRate: 44100, channels: 1, configuration: .outerLoop(threshold: 1e6))
        XCTAssertEqual(outer.format.outerLoopThreshold, 1e6)
        // upstream-test: src/codec_encoder.rs::default_bit_rate_follows_mpeg_version
        for rate in [8000, 11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000] {
            let e = try MP3PacketEncoder(sampleRate: rate, channels: 1)
            XCTAssertEqual(e.format.bitrateKbps, rate < 16000 ? 32 : rate < 32000 ? 64 : 128)
        }
    }

    func testRegistry() throws {
        let registry = MP3Registry()
        // upstream-test: src/codec_encoder.rs::registration_declares_encoder_input_shape
        XCTAssertEqual(MP3Registry.sampleRates, [8000, 11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000])
        XCTAssertEqual(MP3Registry.maxChannels, 2)
        // upstream-test: src/codec_encoder.rs::register_codecs_installs_encoder_factory
        XCTAssertEqual(try registry.makeEncoder(codecID: "mp3", sampleRate: 44100, channels: 1).codecID, "mp3")
        // upstream-test: src/codec_encoder.rs::register_codecs_tag_claims_resolve
        XCTAssertEqual(registry.codecID(waveFormat: 0x55), "mp3")
        XCTAssertEqual(registry.codecID(matroskaID: "A_MPEG/L3"), "mp3")
    }

    func testPacketLifecycle() throws {
        for channels in [1, 2] {
            let e = try MP3PacketEncoder(sampleRate: 44100, channels: channels)
            let header = try makeSilentHeader(
                sampleRate: 44100, bitrateKbps: 128, mode: channels == 1 ? .mono : .stereo)
            let format = MP3PCMFormat(header)
            // upstream-test: src/codec_encoder.rs::stream_params_event_is_unsupported_and_leaves_the_encoder_usable
            XCTAssertThrowsError(try e.sendFrame(.streamParameters(format))) {
                XCTAssertEqual($0 as? MP3EncoderError, .unsupportedFormatChange)
            }
            // upstream-test: src/codec_encoder.rs::stereo_send_frame_rejects_wrong_byte_count
            XCTAssertThrowsError(try e.sendPCM([0, 0, 0], sampleCount: 1152))
            let frame = MP3DecodeEvent.audio(
                .init(
                    format: format, pts: nil,
                    planes: Array(repeating: (0..<2304).map { Int16(sin(Double($0) * 0.08) * 16384) }, count: channels))
            )
            try e.sendFrame(frame)
            // upstream-test: src/codec_encoder.rs::receive_packet_before_flush_returns_need_more
            XCTAssertThrowsError(try e.receivePacket()) { XCTAssertEqual($0 as? MP3EncoderError, .needMore) }
            // upstream-test: src/codec_encoder.rs::flush_idempotent
            try e.flush()
            try e.flush()
            // upstream-test: src/codec_encoder.rs::send_frame_after_flush_errors
            XCTAssertThrowsError(try e.sendFrame(frame)) { XCTAssertEqual($0 as? MP3EncoderError, .alreadyFinished) }
            // upstream-test: src/codec_encoder.rs::flush_drains_to_complete_mp3_frames
            // upstream-test: src/codec_encoder.rs::stereo_flush_drains_to_complete_mp3_frames
            var pts: Int64 = 0
            do {
                while true {
                    let packet = try e.receivePacket()
                    let header = try MP3FrameHeader.parse(packet.data)
                    XCTAssertEqual(header.frameLength, packet.data.count)
                    XCTAssertEqual(header.channels, channels)
                    XCTAssertEqual(packet.duration, 1152)
                    XCTAssertEqual(packet.pts, pts)
                    pts += packet.duration
                }
            } catch MP3EncoderError.endOfStream {}
            XCTAssertEqual(pts, 3456)
        }
    }

    func testQuietPCMDecode() throws {
        // upstream-test: src/codec_encoder.rs::make_encoder_with_threshold_in_quiet_emits_self_decoding_stream
        // upstream-test: src/codec_encoder.rs::make_encoder_with_threshold_in_quiet_offset_emits_self_decoding_stream
        for config: Configuration in [.thresholdInQuiet(), .thresholdInQuiet(offsetDB: -6)] {
            let e = try MP3PacketEncoder(sampleRate: 44100, channels: 1, configuration: config)
            let d = MP3Decoder()
            try e.sendSamples((0..<2304).map { Int16(sin(Double($0) * 0.06) * 10000) })
            try e.flush()
            var decoded = [Int16]()
            do {
                while true {
                    try d.sendPacket(e.receivePacket())
                    guard case .audio(let frame) = try d.receiveFrame() else { return XCTFail() }
                    decoded += frame.planes[0]
                }
            } catch MP3EncoderError.endOfStream {}
            XCTAssertEqual(decoded.count, 3456)
            XCTAssertGreaterThan(decoded.max()!, 1000)
        }
    }

    func testJointStereoFactories() throws {
        // upstream-test: src/codec_encoder.rs::make_encoder_joint_stereo_auto_rejects_mono
        // upstream-test: src/codec_encoder.rs::make_encoder_joint_stereo_auto_requires_sample_rate
        // upstream-test: src/codec_encoder.rs::make_encoder_joint_stereo_ms_rejects_mono
        // upstream-test: src/codec_encoder.rs::make_encoder_joint_stereo_is_rejects_mono_and_bad_start_band
        for config: Configuration in [
            .jointStereo(.automatic()), .jointStereo(.midSide),
            .jointStereo(.independent, intensityStartBand: 10),
        ] {
            XCTAssertThrowsError(try MP3PacketEncoder(sampleRate: nil, channels: 2, configuration: config))
            XCTAssertThrowsError(try MP3PacketEncoder(sampleRate: 44100, channels: 1, configuration: config))
        }
        XCTAssertThrowsError(
            try MP3PacketEncoder(
                sampleRate: 44100, channels: 2,
                configuration: .jointStereo(.independent, intensityStartBand: 21)))
        // upstream-test: src/codec_encoder.rs::make_encoder_joint_stereo_ms_builds_and_emits_joint_frames
        // upstream-test: src/codec_encoder.rs::make_encoder_joint_stereo_is_builds_and_emits_intensity_frames
        // upstream-test: src/codec_encoder.rs::make_encoder_joint_stereo_ms_is_emits_mode_ext_11
        // upstream-test: src/codec_encoder.rs::make_encoder_joint_stereo_auto_emits_picked_mode_extension
        // upstream-test: src/codec_encoder.rs::make_encoder_joint_stereo_auto_with_threshold_threshold_zero_forces_lr
        for (mode, band, scale, bits): (MP3StereoCoding, Int?, Double, Int) in [
            (.midSide, nil, 0.6, 2), (.independent, 8, 0.6, 1), (.midSide, 8, 0.6, 3),
            (.automatic(), nil, 1, 2), (.automatic(), nil, -1, 0), (.automatic(threshold: 0), nil, 0.97, 0),
        ] {
            let e = try MP3PacketEncoder(
                sampleRate: 44100, channels: 2, configuration: .jointStereo(mode, intensityStartBand: band))
            // upstream-test: src/codec_encoder.rs::make_encoder_joint_stereo_auto_defaults_bitrate_to_192k
            XCTAssertEqual(e.format.bitrateKbps, 192)
            let pcm = (0..<2304).flatMap { i -> [Int16] in
                let x = sin(Double(i) * 0.05) * 11000
                return [Int16(x), Int16(x * scale)]
            }
            try e.sendSamples(pcm)
            try e.flush()
            for _ in 0..<2 {
                let header = try MP3FrameHeader.parse(e.receivePacket().data)
                XCTAssertEqual(header.channelMode, .jointStereo)
                XCTAssertEqual(header.modeExtension, bits)
            }
        }
        // upstream-test: src/codec_encoder.rs::make_encoder_joint_stereo_auto_with_threshold_clamps_out_of_range
        for (input, want) in [(-1.0, 0.0), (1.2, 1.0)] {
            let e = try MP3PacketEncoder(
                sampleRate: 44100, channels: 2, configuration: .jointStereo(.automatic(threshold: input)))
            XCTAssertEqual(e.format.stereo, .automatic(threshold: want))
        }
    }
}
