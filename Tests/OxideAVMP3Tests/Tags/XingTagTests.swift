import XCTest
@testable import OxideAVMP3

final class XingTagTests: XCTestCase {
    private let all = XingTag(id: .xing, flags: 15, frames: 32, bytes: 6114, toc: Array(repeating: 7,count: 100), quality: 0)

    private func header() throws -> MP3FrameHeader {
        try makeSilentHeader(sampleRate: 44100, bitrateKbps: 128, mode: .mono)
    }

    // upstream-test: src/xing_info.rs::builders_match_struct_literal
    func test_builders_match_struct_literal() {
        let inferred = XingTag(id: .xing, frames: 32, bytes: 6114, toc: Array(repeating: 7,count: 100), quality: 0)
        XCTAssertEqual(inferred, all)
        let auto = XingTag(id: .info,flags: 1)
        XCTAssertEqual(auto.flags, 1)
        XCTAssertNil(auto.frames)
    }

    // upstream-test: src/xing_info.rs::payload_layout_all_four_fields
    func test_payload_layout_all_four_fields() throws {
        let p = try all.encoded()
        XCTAssertEqual(p.count, 120)
        XCTAssertEqual(Array(p[0..<16]), Array("Xing".utf8) + [0,0,0,15,0,0,0,32,0,0,23,226])
        XCTAssertEqual(Array(p[16..<116]), Array(repeating: 7,count: 100))
        XCTAssertEqual(Array(p[116...]), [0,0,0,0])
    }

    // upstream-test: src/xing_info.rs::payload_layout_info_magic
    func test_payload_layout_info_magic() throws {
        var tag = all
        tag.id = .info
        XCTAssertEqual(try tag.encoded().prefix(4), ArraySlice("Info".utf8))
    }

    // upstream-test: src/xing_info.rs::payload_layout_frames_only
    func test_payload_layout_frames_only() throws {
        let p = try XingTag(id: .xing,frames: 0x12345678).encoded()
        XCTAssertEqual(p.count,12)
        XCTAssertEqual(Array(p[8...]),[0x12,0x34,0x56,0x78])
    }

    // upstream-test: src/xing_info.rs::payload_layout_frames_and_bytes
    func test_payload_layout_frames_and_bytes() throws {
        let p = try XingTag(id: .xing,frames: 100,bytes: 200000).encoded()
        XCTAssertEqual(p.count,16)
        XCTAssertEqual(Array(p[8...]),[0,0,0,100,0,3,13,64])
    }

    // upstream-test: src/xing_info.rs::payload_flag_field_mismatch_rejected_flag_without_field
    func test_payload_flag_field_mismatch_rejected_flag_without_field() {
        XCTAssertThrowsError(try XingTag(id: .xing,flags: 1).encoded()) {
            XCTAssertEqual($0 as? MP3TagError,.flagFieldMismatch)
        }
    }

    // upstream-test: src/xing_info.rs::payload_flag_field_mismatch_rejected_field_without_flag
    func test_payload_flag_field_mismatch_rejected_field_without_flag() {
        XCTAssertThrowsError(try XingTag(id: .xing,flags: 0,frames: 7).encoded()) {
            XCTAssertEqual($0 as? MP3TagError,.flagFieldMismatch)
        }
    }

    // upstream-test: src/xing_info.rs::carrier_frame_is_complete_mp3_frame_at_expected_size
    func test_carrier_frame_is_complete_mp3_frame_at_expected_size() throws {
        let h = try header()
        let frame = try all.buildInfoFrame(header: h)
        XCTAssertEqual(frame.count,h.frameLength)
        XCTAssertEqual(try MP3FrameHeader.parse(frame),h)
        XCTAssertFalse(h.crcProtected)
    }

    // upstream-test: src/xing_info.rs::carrier_frame_parse_xing_info_recovers_spec
    func test_carrier_frame_parse_xing_info_recovers_spec() throws {
        let h = try header()
        XCTAssertEqual(XingTag.locate(in: try all.buildInfoFrame(header: h),header: h)?.tag,all)
    }

    // upstream-test: src/xing_info.rs::carrier_frame_roundtrip_info_magic
    func test_carrier_frame_roundtrip_info_magic() throws {
        let h = try header()
        var t = all
        t.id = .info
        XCTAssertEqual(XingTag.locate(in: try t.buildInfoFrame(header: h),header: h)?.tag,t)
    }

    // upstream-test: src/xing_info.rs::carrier_frame_roundtrip_frames_only_spec
    func test_carrier_frame_roundtrip_frames_only_spec() throws {
        let h = try header()
        let t = XingTag(id: .xing,frames: 99)
        XCTAssertEqual(XingTag.locate(in: try t.buildInfoFrame(header: h),header: h)?.tag,t)
    }

    // upstream-test: src/xing_info.rs::carrier_frame_silent_main_data_decodes_to_zero_audio
    func test_carrier_frame_silent_main_data_decodes_to_zero_audio() throws {
        let h = try header()
        let frame = try all.buildInfoFrame(header: h)
        let si = try parseSideInfo(h, Array(frame.dropFirst(4)))
        for row in si.granules.prefix(si.granuleCount) {
            for cell in row.prefix(si.channels) {
                XCTAssertEqual(cell.part23Length,0)
                XCTAssertEqual(cell.bigValues,0)
            }
        }
    }

    // upstream-test: src/xing_info.rs::payload_too_large_at_8kbps_mono_8khz_short_slot
    func test_payload_too_large_at_8kbps_mono_8khz_short_slot() throws {
        let h = try makeSilentHeader(sampleRate: 48000, bitrateKbps: 32, mode: .mono)
        XCTAssertLessThan(try XCTUnwrap(h.frameLength),4 + 17 + 120)
        XCTAssertThrowsError(try all.buildInfoFrame(header: h)) { XCTAssertEqual($0 as? MP3TagError,.payloadTooLarge) }
    }

    // upstream-test: src/xing_info.rs::payload_fits_smallest_fully_flagged_slot
    func test_payload_fits_smallest_fully_flagged_slot() throws {
        let h = try header()
        let frame = try all.buildInfoFrame(header: h)
        XCTAssertTrue(frame[(4 + 17 + 120)...].allSatisfy { $0 == 0 })
    }
}
