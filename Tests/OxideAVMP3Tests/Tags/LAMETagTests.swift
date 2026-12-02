import XCTest
@testable import OxideAVMP3

final class LAMETagTests: XCTestCase {
    // Reference layout relative to the Xing magic, with all four optional fields.
    private func payload(_ delay: Int, _ padding: Int, _ version: String = "LAME3.100") -> [UInt8] {
        var frame = Array("Xing".utf8) + [0,0,0,15, 0,0,0,100, 0,0,125,0]
        frame += (0..<100).map { UInt8($0 * 255 / 99) }
        frame += [0,0,0,1] + Array(version.utf8)
        frame += [16,196, 63,128,0,0, 0x12,0x34,0x56,0x78,0xA5,192]
        frame += [UInt8(delay >> 4), UInt8((delay & 15) << 4 | padding >> 8), UInt8(truncatingIfNeeded: padding)]
        frame += [7,5,0,16, 0,0,0x30,0x39, 0xAB,0xCD,0xEF,1]
        return frame
    }

    // upstream-test: src/lame_tag.rs::parse_extracts_delay_and_padding
    func test_parse_extracts_delay_and_padding() throws {
        let tag = try LAMETag(frame: payload(1729,722), offset: 120)
        XCTAssertEqual(tag.encoderVersion, Array("LAME3.100".utf8))
        XCTAssertEqual(tag.encoderDelay, 1729)
        XCTAssertEqual(tag.zeroPadding, 722)
    }

    // upstream-test: src/lame_tag.rs::parse_extracts_all_fields
    func test_parse_extracts_all_fields() throws {
        let t = try LAMETag(frame: payload(123,456,"LAME3.99r"), offset: 120)
        XCTAssertEqual(t.infoTagRevision, 1)
        XCTAssertEqual(t.vbrMethod, 0)
        XCTAssertEqual(t.lowpassHz, 19600)
        XCTAssertEqual(t.replayGainPeak, [63,128,0,0])
        XCTAssertEqual(t.radioReplayGain, 0x1234)
        XCTAssertEqual(t.audiophileReplayGain, 0x5678)
        XCTAssertEqual(t.encodingFlagsATH, 0xA5)
        XCTAssertEqual(t.bitrateByte, 192)
        XCTAssertEqual(t.encoderDelay, 123)
        XCTAssertEqual(t.zeroPadding, 456)
        XCTAssertEqual(t.misc, 7)
        XCTAssertEqual(t.mp3Gain, 5)
        XCTAssertEqual(t.presetSurround, 16)
        XCTAssertEqual(t.musicLength, 12345)
        XCTAssertEqual(t.musicCRC, 0xABCD)
        XCTAssertEqual(t.tagCRC, 0xEF01)
    }

    // upstream-test: src/lame_tag.rs::parse_doc_worked_example_byte_pattern
    func test_parse_doc_worked_example_byte_pattern() throws {
        var wire = Array("LAME".utf8) + Array(repeating: UInt8(0), count: 32)
        wire[21...23] = [0x6c,0x12,0xd2]
        let t = try LAMETag(frame: wire, offset: 0)
        XCTAssertEqual(t.encoderDelay, 1729)
        XCTAssertEqual(t.zeroPadding, 722)
    }

    // upstream-test: src/lame_tag.rs::parse_rejects_a_missing_encoder_string
    func test_parse_rejects_a_missing_encoder_string() {
        var frame = Array(repeating: UInt8(0), count: 36)
        XCTAssertThrowsError(try LAMETag(frame: frame, offset: 0)) { XCTAssertEqual($0 as? MP3TagError, .missingEncoderString) }
        frame[0..<4] = [76,65,0,69]
        XCTAssertThrowsError(try LAMETag(frame: frame, offset: 0)) { XCTAssertEqual($0 as? MP3TagError, .missingEncoderString) }
    }

    // upstream-test: src/lame_tag.rs::another_writers_encoder_string_carries_the_same_fields
    func test_another_writers_encoder_string_carries_the_same_fields() throws {
        var wire = Array("Lavc58.13".utf8) + Array(repeating: UInt8(0), count: 27)
        wire[21...23] = [0x24,0x05,0x7c]
        let t = try LAMETag(frame: wire, offset: 0)
        XCTAssertEqual(t.encoderVersion, Array("Lavc58.13".utf8))
        XCTAssertEqual(t.encoderDelay, 576)
        XCTAssertEqual(t.zeroPadding, 1404)
    }

    // upstream-test: src/lame_tag.rs::written_extension_reads_back_and_its_checksums_hold
    func test_written_extension_reads_back_and_its_checksums_hold() throws {
        var frame = Array(repeating: UInt8(0), count: 417)
        frame[0..<4] = [255,251,144,100]
        frame[36..<40] = ArraySlice("Info".utf8)
        frame[43] = 15
        let audio = (0..<2000).map { UInt8(truncatingIfNeeded: $0 * 7 + 3) }
        let musicCRC = crc16Reflected(0,audio)
        try LAMETag.write(into: &frame, offset: 156, cbr: true, bitrateKbps: 128, encoderDelay: 528,
                          zeroPadding: 1300, stereoMode: 1, sampleRate: 44100, musicLength: 2417, musicCRC: musicCRC)
        let t = try LAMETag(frame: frame, offset: 156)
        XCTAssertEqual(t.encoderVersion.prefix(4), ArraySlice("LAME".utf8))
        XCTAssertEqual(t.encoderDelay, 528)
        XCTAssertEqual(t.zeroPadding, 1300)
        XCTAssertEqual(t.vbrMethod, 1)
        XCTAssertEqual(t.bitrateByte, 128)
        XCTAssertEqual(t.musicLength, 2417)
        XCTAssertEqual(t.musicCRC, musicCRC)
        XCTAssertEqual(t.tagCRC, crc16Reflected(0,frame[..<0xBE]))
    }

    // upstream-test: src/lame_tag.rs::crc16_reflected_known_values
    func test_crc16_reflected_known_values() {
        XCTAssertEqual(crc16Reflected(0,[]), 0)
        XCTAssertEqual(crc16Reflected(0,"123456789".utf8), 0xBB3D)
    }

    // upstream-test: src/lame_tag.rs::parse_rejects_truncated_payload
    func test_parse_rejects_truncated_payload() {
        XCTAssertThrowsError(try LAMETag(frame: Array("LAME".utf8) + [0,0,0,0], offset: 0)) {
            XCTAssertEqual($0 as? MP3TagError, .truncated)
        }
    }

    // upstream-test: src/lame_tag.rs::parse_rejects_out_of_range_offset
    func test_parse_rejects_out_of_range_offset() {
        for offset in [32, Int.max, -1] {
            XCTAssertThrowsError(try LAMETag(frame: Array(repeating: 0, count: 16), offset: offset)) {
                XCTAssertEqual($0 as? MP3TagError, .truncated)
            }
        }
    }

    // upstream-test: src/lame_tag.rs::pack_unpack_covers_full_12_bit_range
    func test_pack_unpack_covers_full_12_bit_range() throws {
        let values = [0,1,2047,2048,4094,4095]
        for delay in values {
            for pad in values {
                let t = try LAMETag(frame: payload(delay,pad), offset: 120)
                XCTAssertEqual(t.encoderDelay, delay)
                XCTAssertEqual(t.zeroPadding, pad)
            }
        }
    }

    // upstream-test: src/lame_tag.rs::trimmed_samples_subtracts_delay_and_padding
    func test_trimmed_samples_subtracts_delay_and_padding() throws {
        let t = try LAMETag(frame: payload(1729,722), offset: 120)
        XCTAssertEqual(t.trimmedSamples(frames: 100,samplesPerFrame: 1152), 115200 - 2451)
    }

    // upstream-test: src/lame_tag.rs::trimmed_samples_lsf_576_per_frame
    func test_trimmed_samples_lsf_576_per_frame() throws {
        let t = try LAMETag(frame: payload(528,0), offset: 120)
        XCTAssertEqual(t.trimmedSamples(frames: 50,samplesPerFrame: 576), 28272)
    }

    // upstream-test: src/lame_tag.rs::trimmed_samples_returns_none_on_overflow_trim
    func test_trimmed_samples_returns_none_on_overflow_trim() throws {
        let t = try LAMETag(frame: payload(4095,4095), offset: 120)
        XCTAssertNil(t.trimmedSamples(frames: 5,samplesPerFrame: 1152))
        XCTAssertNil(t.trimmedSamples(frames: .max,samplesPerFrame: 1152))
    }

    // upstream-test: src/lame_tag.rs::has_gapless_trim_reflects_field_values
    func test_has_gapless_trim_reflects_field_values() throws {
        XCTAssertFalse(try LAMETag(frame: payload(0,0), offset: 120).hasGaplessTrim)
        XCTAssertTrue(try LAMETag(frame: payload(1,0), offset: 120).hasGaplessTrim)
        XCTAssertTrue(try LAMETag(frame: payload(0,1), offset: 120).hasGaplessTrim)
    }
}
