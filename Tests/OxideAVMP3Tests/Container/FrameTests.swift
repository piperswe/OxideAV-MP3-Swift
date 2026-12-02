import XCTest
@testable import OxideAVMP3

final class FrameTests: XCTestCase {
    private func header(_ version: Int, _ layer: Int, _ protection: Int, _ bitrate: Int,
                        _ rate: Int, _ padding: Int, _ privateBit: Int, _ mode: Int,
                        _ ext: Int, _ copyright: Int, _ original: Int, _ emphasis: Int) -> [UInt8] {
        let fields = [(version, 19), (layer, 17), (protection, 16), (bitrate, 12), (rate, 10),
                      (padding, 9), (privateBit, 8), (mode, 6), (ext, 4),
                      (copyright, 3), (original, 2), (emphasis, 0)]
        let raw = fields.reduce(UInt32(0xffe00000)) { $0 | (UInt32($1.0) << $1.1) }
        return [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: raw >> $0) }
    }

    // upstream-test: src/frame.rs::parses_mpeg1_layer3_128k_44100_stereo
    func test_parses_mpeg1_layer3_128k_44100_stereo() throws {
        let h = header(3, 0b01, 1, 0b1001, 0b00, 0, 0, 0b00, 0, 0, 1, 0)
        let hdr = try MP3FrameHeader.parse(h)
        XCTAssertEqual(hdr.version, MPEGVersion.mpeg1)
        XCTAssertEqual(hdr.layer, MPEGLayer.layerIII)
        XCTAssertTrue(!hdr.crcProtected)
        XCTAssertEqual(hdr.bitrateKbps, 128)
        XCTAssertEqual(hdr.sampleRate, 44_100)
        XCTAssertEqual(hdr.channelMode, ChannelMode.stereo)
        XCTAssertEqual(hdr.channels, 2)
        XCTAssertEqual(hdr.samplesPerFrame, 1152)
        XCTAssertEqual(hdr.frameLength, 417)
    }

    // upstream-test: src/frame.rs::padding_adds_one_byte_for_layer3
    func test_padding_adds_one_byte_for_layer3() throws {
        let h = header(3, 0b01, 1, 0b1001, 0b00, 1, 0, 0b00, 0, 0, 1, 0)
        let hdr = try MP3FrameHeader.parse(h)
        XCTAssertTrue(hdr.padding)
        XCTAssertEqual(hdr.frameLength, 418)
    }

    // upstream-test: src/frame.rs::frame_len_320k_48000
    func test_frame_len_320k_48000() throws {
        let h = header(3, 0b01, 1, 0b1110, 0b01, 0, 0, 0b00, 0, 0, 1, 0)
        let hdr = try MP3FrameHeader.parse(h)
        XCTAssertEqual(hdr.bitrateKbps, 320)
        XCTAssertEqual(hdr.sampleRate, 48_000)
        XCTAssertEqual(hdr.frameLength, 960)
    }

    // upstream-test: src/frame.rs::frame_len_32k_32000
    func test_frame_len_32k_32000() throws {
        let h = header(3, 0b01, 1, 0b0001, 0b10, 0, 0, 0b11, 0, 0, 1, 0)
        let hdr = try MP3FrameHeader.parse(h)
        XCTAssertEqual(hdr.bitrateKbps, 32)
        XCTAssertEqual(hdr.sampleRate, 32_000)
        XCTAssertEqual(hdr.frameLength, 144)
    }

    // upstream-test: src/frame.rs::parses_mpeg2_lsf_layer3
    func test_parses_mpeg2_lsf_layer3() throws {
        let h = header(2, 0b01, 1, 0b1000, 0b00, 0, 0, 0b00, 0, 0, 1, 0)
        let hdr = try MP3FrameHeader.parse(h)
        XCTAssertEqual(hdr.version, MPEGVersion.mpeg2)
        XCTAssertEqual(hdr.layer, MPEGLayer.layerIII)
        XCTAssertEqual(hdr.bitrateKbps, 64)
        XCTAssertEqual(hdr.sampleRate, 22_050)
        XCTAssertEqual(hdr.samplesPerFrame, 576)
        XCTAssertEqual(hdr.frameLength, 208)
    }

    // upstream-test: src/frame.rs::mpeg2_lsf_sample_rate_table
    func test_mpeg2_lsf_sample_rate_table() throws {
        for (idx, expect) in [(0b00, 22_050), (0b01, 24_000), (0b10, 16_000)] {
            let h = header(2, 0b01, 1, 0b1000, idx, 0, 0, 0b11, 0, 0, 1, 0)
            XCTAssertEqual(try MP3FrameHeader.parse(h).sampleRate, expect)
        }
    }

    // upstream-test: src/frame.rs::parses_mpeg25_layer3_32k_11025
    func test_parses_mpeg25_layer3_32k_11025() throws {
        let h = header(0, 0b01, 1, 0b0100, 0b00, 0, 0, 0b11, 0, 0, 1, 0)
        let hdr = try MP3FrameHeader.parse(h)
        XCTAssertEqual(hdr.version, MPEGVersion.mpeg25)
        XCTAssertEqual(hdr.layer, MPEGLayer.layerIII)
        XCTAssertEqual(hdr.bitrateKbps, 32)
        XCTAssertEqual(hdr.sampleRate, 11_025)
        XCTAssertEqual(hdr.samplesPerFrame, 576)
        XCTAssertEqual(hdr.frameLength, 208)
        XCTAssertTrue(hdr.version.isLSF)
    }

    // upstream-test: src/frame.rs::mpeg25_sample_rate_table
    func test_mpeg25_sample_rate_table() throws {
        for (idx, expect) in [(0b00, 11_025), (0b01, 12_000), (0b10, 8_000)] {
            let h = header(0, 0b01, 1, 0b0100, idx, 0, 0, 0b11, 0, 0, 1, 0)
            XCTAssertEqual(try MP3FrameHeader.parse(h).sampleRate, expect)
        }
    }

    // upstream-test: src/frame.rs::mpeg25_uses_v2_bitrate_ladder
    func test_mpeg25_uses_v2_bitrate_ladder() throws {
        let lo = header(0, 0b01, 1, 0b0001, 0b10, 0, 0, 0b11, 0, 0, 1, 0)
        XCTAssertEqual(try MP3FrameHeader.parse(lo).bitrateKbps, 8)
        let hi = header(0, 0b01, 1, 0b1110, 0b10, 0, 0, 0b11, 0, 0, 1, 0)
        XCTAssertEqual(try MP3FrameHeader.parse(hi).bitrateKbps, 160)
    }

    // upstream-test: src/frame.rs::mpeg25_frame_len_8khz_8kbps_with_padding
    func test_mpeg25_frame_len_8khz_8kbps_with_padding() throws {
        let h = header(0, 0b01, 1, 0b0001, 0b10, 1, 0, 0b11, 0, 0, 1, 0)
        let hdr = try MP3FrameHeader.parse(h)
        XCTAssertTrue(hdr.padding)
        XCTAssertEqual(hdr.sampleRate, 8_000)
        XCTAssertEqual(hdr.bitrateKbps, 8)
        XCTAssertEqual(hdr.frameLength, 73)
    }

    // upstream-test: src/frame.rs::rejects_reserved_version_field
    func test_rejects_reserved_version_field() throws {
        let h = header(0b01, 0b01, 1, 0b1001, 0b00, 0, 0, 0b11, 0, 0, 1, 0)
        XCTAssertThrowsError(try MP3FrameHeader.parse(h)) { XCTAssertEqual($0 as? MP3HeaderError, .reservedVersion) }
    }

    // upstream-test: src/frame.rs::mpeg25_wire_first_two_bytes_are_ffe_dispatched
    func test_mpeg25_wire_first_two_bytes_are_ffe_dispatched() throws {
        let h = header(0, 0b01, 1, 0b0100, 0b00, 0, 0, 0b11, 0, 0, 1, 0)
        XCTAssertEqual(h[0], 0xFF)
        XCTAssertEqual(h[1] & 0xE0, 0xE0)
        XCTAssertEqual(h[1] & 0x10, 0x00)
    }

    // upstream-test: src/frame.rs::walker_iterates_mpeg25_frames
    func test_walker_iterates_mpeg25_frames() throws {
        let hb = header(0, 0b01, 1, 0b0100, 0b00, 0, 0, 0b11, 0, 0, 1, 0)
        let len = try MP3FrameHeader.parse(hb).frameLength!
        XCTAssertEqual(len, 208)
        var buf = [UInt8]()
        for _ in 0..<2 {
            buf.append(contentsOf: hb)
            buf.append(contentsOf: repeatElement(UInt8(0), count: len - 4))
        }
        let frames = Array(MP3FrameWalker(buf))
        XCTAssertEqual(frames.count, 2)
        XCTAssertEqual(frames[0].header.version, MPEGVersion.mpeg25)
        XCTAssertEqual(frames[0].offset, 0)
        XCTAssertEqual(frames[0].data.count, 208)
        XCTAssertEqual(frames[1].offset, 208)
    }

    // upstream-test: src/frame.rs::walker_mixed_mpeg1_and_mpeg25_resyncs
    func test_walker_mixed_mpeg1_and_mpeg25_resyncs() throws {
        let h_v1 = header(3, 0b01, 1, 0b1001, 0b00, 0, 0, 0b00, 0, 0, 1, 0)
        let len_v1 = try MP3FrameHeader.parse(h_v1).frameLength!
        let h_v25 = header(0, 0b01, 1, 0b0100, 0b00, 0, 0, 0b11, 0, 0, 1, 0)
        let len_v25 = try MP3FrameHeader.parse(h_v25).frameLength!
        var buf = [UInt8]()
        buf.append(contentsOf: h_v1)
        buf.append(contentsOf: repeatElement(UInt8(0), count: len_v1 - 4))
        let second_start = buf.count
        buf.append(contentsOf: h_v25)
        buf.append(contentsOf: repeatElement(UInt8(0), count: len_v25 - 4))
        let frames = Array(MP3FrameWalker(buf))
        XCTAssertEqual(frames.count, 2)
        XCTAssertEqual(frames[0].header.version, MPEGVersion.mpeg1)
        XCTAssertEqual(frames[1].header.version, MPEGVersion.mpeg25)
        XCTAssertEqual(frames[1].offset, second_start)
    }

    // upstream-test: src/frame.rs::is_lsf_groups_mpeg2_and_mpeg25
    func test_is_lsf_groups_mpeg2_and_mpeg25() throws {
        XCTAssertTrue(!MPEGVersion.mpeg1.isLSF)
        XCTAssertTrue(MPEGVersion.mpeg2.isLSF)
        XCTAssertTrue(MPEGVersion.mpeg25.isLSF)
    }

    // upstream-test: src/frame.rs::mpeg1_sample_rate_table
    func test_mpeg1_sample_rate_table() throws {
        for (idx, expect) in [(0b00, 44_100), (0b01, 48_000), (0b10, 32_000)] {
            let h = header(3, 0b01, 1, 0b1001, idx, 0, 0, 0b11, 0, 0, 1, 0)
            XCTAssertEqual(try MP3FrameHeader.parse(h).sampleRate, expect)
        }
    }

    // upstream-test: src/frame.rs::layer1_and_layer2_frame_lengths
    func test_layer1_and_layer2_frame_lengths() throws {
        let l1 = header(3, 0b11, 1, 0b0100, 0b00, 0, 0, 0b00, 0, 0, 1, 0)
        let h1 = try MP3FrameHeader.parse(l1)
        XCTAssertEqual(h1.layer, MPEGLayer.layerI)
        XCTAssertEqual(h1.samplesPerFrame, 384)
        XCTAssertEqual(h1.frameLength, 136)
        let l2 = header(3, 0b10, 1, 0b1000, 0b00, 0, 0, 0b00, 0, 0, 1, 0)
        let h2 = try MP3FrameHeader.parse(l2)
        XCTAssertEqual(h2.layer, MPEGLayer.layerII)
        XCTAssertEqual(h2.samplesPerFrame, 1152)
        XCTAssertEqual(h2.frameLength, 417)
    }

    // upstream-test: src/frame.rs::all_field_decoding
    func test_all_field_decoding() throws {
        let h = header(3, 0b10, 0, 0b0101, 0b01, 1, 1, 0b01, 0b11, 1, 0, 0b11)
        let hdr = try MP3FrameHeader.parse(h)
        XCTAssertTrue(hdr.crcProtected)
        XCTAssertTrue(hdr.padding)
        XCTAssertTrue(hdr.privateBit)
        XCTAssertEqual(hdr.channelMode, ChannelMode.jointStereo)
        XCTAssertTrue(hdr.modeExtension & 1 != 0)
        XCTAssertTrue(hdr.modeExtension & 2 != 0)
        XCTAssertEqual(hdr.modeExtension, 0b11)
        XCTAssertTrue(hdr.copyright)
        XCTAssertTrue(!hdr.original)
        XCTAssertEqual(hdr.emphasis, .ccittJ17)
    }

    // upstream-test: src/frame.rs::mode_decoding_all_four
    func test_mode_decoding_all_four() throws {
        for (bits, expect) in [
            (0b00, ChannelMode.stereo),
            (0b01, ChannelMode.jointStereo),
            (0b10, ChannelMode.dualChannel),
            (0b11, ChannelMode.mono),
        ] {
            let h = header(3, 0b01, 1, 0b1001, 0b00, 0, 0, bits, 0, 0, 1, 0)
            XCTAssertEqual(try MP3FrameHeader.parse(h).channelMode, expect)
        }
        let mono = header(3, 0b01, 1, 0b1001, 0b00, 0, 0, 0b11, 0, 0, 1, 0)
        XCTAssertEqual(try MP3FrameHeader.parse(mono).channels, 1)
    }

    // upstream-test: src/frame.rs::layer_decoding_all_three
    func test_layer_decoding_all_three() throws {
        for (bits, expect) in [
            (0b11, MPEGLayer.layerI),
            (0b10, MPEGLayer.layerII),
            (0b01, MPEGLayer.layerIII),
        ] {
            let h = header(3, bits, 1, 0b0100, 0b00, 0, 0, 0b00, 0, 0, 1, 0)
            XCTAssertEqual(try MP3FrameHeader.parse(h).layer, expect)
        }
    }

    // upstream-test: src/frame.rs::free_format_has_no_length
    func test_free_format_has_no_length() throws {
        let h = header(3, 0b01, 1, 0b0000, 0b00, 0, 0, 0b00, 0, 0, 1, 0)
        let hdr = try MP3FrameHeader.parse(h)
        XCTAssertTrue(hdr.isFreeFormat)
        XCTAssertEqual(hdr.bitrateKbps, nil)
        XCTAssertEqual(hdr.frameLength, nil)
    }

    // upstream-test: src/frame.rs::free_format_length_from_measured_base
    func test_free_format_length_from_measured_base() throws {
        let h0 = header(3, 0b01, 1, 0b0000, 0b00, 0, 0, 0b00, 0, 0, 1, 0)
        let hdr0 = try MP3FrameHeader.parse(h0)
        XCTAssertTrue(hdr0.isFreeFormat)
        XCTAssertEqual(hdr0.slotBytes, 1)
        XCTAssertEqual(hdr0.frameLength(freeFormatBase: 836), 836)
        let h1 = header(3, 0b01, 1, 0b0000, 0b00, 1, 0, 0b00, 0, 0, 1, 0)
        let hdr1 = try MP3FrameHeader.parse(h1)
        XCTAssertTrue(hdr1.padding)
        XCTAssertEqual(hdr1.frameLength(freeFormatBase: 836), 837)
    }

    // upstream-test: src/frame.rs::free_format_length_layer1_slot_is_four_bytes
    func test_free_format_length_layer1_slot_is_four_bytes() throws {
        let h = header(3, 0b11, 1, 0b0000, 0b00, 1, 0, 0b00, 0, 0, 1, 0)
        let hdr = try MP3FrameHeader.parse(h)
        XCTAssertEqual(hdr.layer, MPEGLayer.layerI)
        XCTAssertEqual(hdr.slotBytes, 4)
        XCTAssertEqual(hdr.frameLength(freeFormatBase: 1660), 1664)
    }

    // upstream-test: src/frame.rs::frame_len_free_format_none_for_normal_bitrate
    func test_frame_len_free_format_none_for_normal_bitrate() throws {
        let h = header(3, 0b01, 1, 0b1001, 0b00, 0, 0, 0b00, 0, 0, 1, 0)
        let hdr = try MP3FrameHeader.parse(h)
        XCTAssertTrue(!hdr.isFreeFormat)
        XCTAssertEqual(hdr.frameLength(freeFormatBase: 836), nil)
    }

    // upstream-test: src/frame.rs::rejects_too_short
    func test_rejects_too_short() throws {
        XCTAssertThrowsError(try MP3FrameHeader.parse([0xFF, 0xFB, 0x90])) { XCTAssertEqual($0 as? MP3HeaderError, .tooShort) }
    }

    // upstream-test: src/frame.rs::rejects_bad_sync
    func test_rejects_bad_sync() throws {
        XCTAssertThrowsError(try MP3FrameHeader.parse([0xFF, 0x1B, 0x90, 0x00])) { XCTAssertEqual($0 as? MP3HeaderError, .badSync) }
    }

    // upstream-test: src/frame.rs::rejects_reserved_layer
    func test_rejects_reserved_layer() throws {
        let h = header(3, 0b00, 1, 0b1001, 0b00, 0, 0, 0b00, 0, 0, 1, 0)
        XCTAssertThrowsError(try MP3FrameHeader.parse(h)) { XCTAssertEqual($0 as? MP3HeaderError, .reservedLayer) }
    }

    // upstream-test: src/frame.rs::rejects_forbidden_bitrate
    func test_rejects_forbidden_bitrate() throws {
        let h = header(3, 0b01, 1, 0b1111, 0b00, 0, 0, 0b00, 0, 0, 1, 0)
        XCTAssertThrowsError(try MP3FrameHeader.parse(h)) { XCTAssertEqual($0 as? MP3HeaderError, .forbiddenBitrate) }
    }

    // upstream-test: src/frame.rs::rejects_reserved_sample_rate
    func test_rejects_reserved_sample_rate() throws {
        let h = header(3, 0b01, 1, 0b1001, 0b11, 0, 0, 0b00, 0, 0, 1, 0)
        XCTAssertThrowsError(try MP3FrameHeader.parse(h)) { XCTAssertEqual($0 as? MP3HeaderError, .reservedSampleRate) }
    }

    // upstream-test: src/frame.rs::walker_iterates_consecutive_frames
    func test_walker_iterates_consecutive_frames() throws {
        let hb = header(3, 0b01, 1, 0b1001, 0b00, 0, 0, 0b00, 0, 0, 1, 0)
        let len = try MP3FrameHeader.parse(hb).frameLength!
        XCTAssertEqual(len, 417)
        var buf = [UInt8]()
        for _ in 0..<2 {
            buf.append(contentsOf: hb)
            buf.append(contentsOf: repeatElement(UInt8(0), count: len - 4))
        }
        let frames = Array(MP3FrameWalker(buf))
        XCTAssertEqual(frames.count, 2)
        XCTAssertEqual(frames[0].offset, 0)
        XCTAssertEqual(frames[0].data.count, 417)
        XCTAssertEqual(frames[1].offset, 417)
        XCTAssertEqual(frames[1].data.count, 417)
    }

    // upstream-test: src/frame.rs::walker_resyncs_over_garbage_prefix
    func test_walker_resyncs_over_garbage_prefix() throws {
        let hb = header(3, 0b01, 1, 0b1001, 0b00, 0, 0, 0b00, 0, 0, 1, 0)
        let len = try MP3FrameHeader.parse(hb).frameLength!
        var buf: [UInt8] = [0x13, 0x37, 0xFF, 0x00, 0xAB] // 5 junk bytes
        let frame_start = buf.count
        buf.append(contentsOf: hb)
        buf.append(contentsOf: repeatElement(UInt8(0), count: len - 4))
        let frames = Array(MP3FrameWalker(buf))
        XCTAssertEqual(frames.count, 1)
        XCTAssertEqual(frames[0].offset, frame_start)
    }

    // upstream-test: src/frame.rs::walker_resyncs_mid_stream
    func test_walker_resyncs_mid_stream() throws {
        let hb = header(3, 0b01, 1, 0b1001, 0b00, 0, 0, 0b00, 0, 0, 1, 0)
        let len = try MP3FrameHeader.parse(hb).frameLength!
        var buf = [UInt8]()
        buf.append(contentsOf: hb)
        buf.append(contentsOf: repeatElement(UInt8(0), count: len - 4))
        buf.append(contentsOf: [0x00, 0x11, 0x22, 0x33, 0x44, 0x55])
        let second_start = buf.count
        buf.append(contentsOf: hb)
        buf.append(contentsOf: repeatElement(UInt8(0), count: len - 4))
        let frames = Array(MP3FrameWalker(buf))
        XCTAssertEqual(frames.count, 2)
        XCTAssertEqual(frames[0].offset, 0)
        XCTAssertEqual(frames[1].offset, second_start)
    }

    // upstream-test: src/frame.rs::walker_skips_truncated_trailing_frame
    func test_walker_skips_truncated_trailing_frame() throws {
        let hb = header(3, 0b01, 1, 0b1001, 0b00, 0, 0, 0b00, 0, 0, 1, 0)
        let buf = hb
        let frames = Array(MP3FrameWalker(buf))
        XCTAssertTrue(frames.isEmpty)
    }

    // upstream-test: src/frame.rs::walker_empty_and_short_inputs
    func test_walker_empty_and_short_inputs() throws {
        XCTAssertTrue(Array(MP3FrameWalker([])).isEmpty)
        XCTAssertTrue(Array(MP3FrameWalker([0xFF, 0xFB])).isEmpty)
    }
}
