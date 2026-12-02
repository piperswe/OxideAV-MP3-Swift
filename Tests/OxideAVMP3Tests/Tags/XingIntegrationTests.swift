import XCTest
@testable import OxideAVMP3

final class XingIntegrationTests: XCTestCase {
    private func encode(_ n: Int, tag: XingTag?) throws -> [UInt8] {
        var settings = EncoderConfig(sampleRate: 44_100, bitrateKbps: 128, channelMode: .mono)
        settings.xingTag = tag
        return try integrationEncode(integrationSine(n * 1152), with: settings)
    }

    private func readTag(_ bytes: [UInt8]) throws -> XingTag {
        let first = try XCTUnwrap(MP3FrameWalker(bytes).first(where: { _ in true }))
        return try XCTUnwrap(XingTag.locate(in: Array(first.data), header: first.header)?.tag)
    }

    // upstream-test: tests/xing_info_roundtrip.rs::carrier_frame_is_first_in_stream_and_carries_xing_magic
    func test_carrier_frame_is_first_in_stream_and_carries_xing_magic() throws {
        let stream = try encode(5, tag: XingTag(id: .xing, flags: 3))
        let header = try MP3FrameHeader.parse(stream)
        XCTAssertEqual(header.layer, .layerIII)
        XCTAssertEqual(header.bitrateKbps, 128)
        XCTAssertEqual(header.sampleRate, 44_100)
        XCTAssertEqual(header.frameLength, 417)
        let start = 4 + header.sideInfoLength
        XCTAssertEqual(Array(stream[start..<(start + 4)]), Array("Xing".utf8))
    }

    // upstream-test: tests/xing_info_roundtrip.rs::carrier_frame_parse_xing_info_recovers_writer_intent
    func test_carrier_frame_parse_xing_info_recovers_writer_intent() throws {
        let tag = try readTag(encode(7, tag: XingTag(id: .info, flags: 3)))
        XCTAssertEqual(tag.id, .info)
        XCTAssertEqual(tag.flags, 3)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(tag.frames), 7)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(tag.bytes), 7 * 417)
        XCTAssertNil(tag.toc)
        XCTAssertNil(tag.quality)
    }

    // upstream-test: tests/xing_info_roundtrip.rs::xing_total_bytes_matches_actual_stream_length
    func test_xing_total_bytes_matches_actual_stream_length() throws {
        let stream = try encode(20, tag: XingTag(id: .info, flags: 3))
        let frames = Array(MP3FrameWalker(stream))
        XCTAssertEqual(frames.first?.data.count, 417)
        XCTAssertEqual(frames.reduce(0) { $0 + $1.data.count }, stream.count)
        let tag = try readTag(stream)
        XCTAssertEqual(tag.frames, UInt32(frames.count - 1))
        XCTAssertEqual(tag.bytes, UInt32(stream.count))
    }

    // upstream-test: tests/xing_info_roundtrip.rs::pre_filled_xing_template_fields_are_written_verbatim
    func test_pre_filled_xing_template_fields_are_written_verbatim() throws {
        let template = XingTag(id: .xing, frames: 0xDEAD, bytes: 0xBEEF, toc: Array(0..<100), quality: 50)
        XCTAssertEqual(try readTag(encode(3, tag: template)), template)
    }

    // upstream-test: tests/xing_info_roundtrip.rs::no_xing_template_emits_audio_only_bytestream
    func test_no_xing_template_emits_audio_only_bytestream() throws {
        let bytes = try encode(4, tag: nil)
        let header = try MP3FrameHeader.parse(bytes)
        XCTAssertNil(XingTag.locate(in: Array(bytes.prefix(try XCTUnwrap(header.frameLength))), header: header))
    }

    // upstream-test: tests/xing_info_roundtrip.rs::mp3_demuxer_consumes_carrier_frame_at_open
    func test_mp3_demuxer_consumes_carrier_frame_at_open() throws {
        let bytes = try encode(6, tag: XingTag(id: .info, flags: 3))
        let demuxer = try MP3Demuxer(data: Data(bytes))
        let tag = try XCTUnwrap(demuxer.xing)
        XCTAssertEqual(tag.id, .info)
        XCTAssertEqual(tag.flags, 3)
        XCTAssertNotNil(tag.frames)
        XCTAssertNotNil(tag.bytes)
        XCTAssertEqual(demuxer.nextPacket()?.offset, 417)
    }

    // upstream-test: tests/xing_info_roundtrip.rs::carrier_decode_to_silence_does_not_leak_into_audio
    func test_carrier_decode_to_silence_does_not_leak_into_audio() throws {
        let bytes = try encode(3, tag: XingTag(id: .xing, flags: 1))
        let header = try MP3FrameHeader.parse(bytes)
        let side = try parseSideInfo(header, Array(bytes[4..<(4 + header.sideInfoLength)]))
        for row in side.granules.prefix(side.granuleCount) {
            for channel in row.prefix(side.channels) {
                XCTAssertEqual(channel.part23Length, 0)
                XCTAssertEqual(channel.bigValues, 0)
            }
        }
    }
}
