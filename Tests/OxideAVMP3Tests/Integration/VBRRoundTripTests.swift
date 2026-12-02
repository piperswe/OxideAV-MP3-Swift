import XCTest
@testable import OxideAVMP3

final class VBRRoundTripTests: XCTestCase {
    private func encoder(_ bitrate: Int = 320) throws -> MP3Encoder {
        try MP3Encoder(sampleRate: 44_100, bitrateKbps: bitrate, channelMode: .mono)
    }

    private func mixed(_ n: Int) -> [Int16] {
        integrationSine(n * 1152, frequencies: [220], amplitude: 0.02) +
        integrationSine(n * 1152, frequencies: [2000], amplitude: 0.85)
    }

    private func stream(_ pcm: [Int16], range: ClosedRange<Int>, nominal: Int = 320, tagged: Bool = false) throws -> [UInt8] {
        var config = EncoderConfig(sampleRate: 44_100, bitrateKbps: nominal, channelMode: .mono)
        config.vbr = range
        if tagged { config.xingTag = XingTag(id: .xing, flags: 7) }
        return try integrationEncode(pcm, with: config)
    }

    // upstream-test: tests/vbr_roundtrip.rs::enable_vbr_off_ladder_min_rejected
    func test_enable_vbr_off_ladder_min_rejected() throws {
        let enc = try encoder()
        XCTAssertThrowsError(try enc.enableVBR(minimum: 35, maximum: 128))
    }

    // upstream-test: tests/vbr_roundtrip.rs::enable_vbr_off_ladder_max_rejected
    func test_enable_vbr_off_ladder_max_rejected() throws {
        let enc = try encoder()
        XCTAssertThrowsError(try enc.enableVBR(minimum: 32, maximum: 200))
    }

    // upstream-test: tests/vbr_roundtrip.rs::enable_vbr_min_greater_than_max_rejected
    func test_enable_vbr_min_greater_than_max_rejected() throws {
        let enc = try encoder()
        XCTAssertThrowsError(try enc.enableVBR(minimum: 192, maximum: 64))
    }

    // upstream-test: tests/vbr_roundtrip.rs::enable_vbr_max_above_ctor_rejected
    func test_enable_vbr_max_above_ctor_rejected() throws {
        let enc = try encoder(128)
        XCTAssertThrowsError(try enc.enableVBR(minimum: 64, maximum: 192))
    }

    // upstream-test: tests/vbr_roundtrip.rs::enable_vbr_min_equals_max_succeeds
    func test_enable_vbr_min_equals_max_succeeds() throws {
        try encoder().enableVBR(minimum: 128, maximum: 128)
    }

    // upstream-test: tests/vbr_roundtrip.rs::vbr_silence_stream_picks_min_index
    func test_vbr_silence_stream_picks_min_index() throws {
        let bytes = try stream(Array(repeating: 0, count: 1152 * 8), range: 32...320)
        let headers = MP3FrameWalker(bytes).map(\.header)
        XCTAssertGreaterThanOrEqual(headers.count, 8)
        XCTAssertTrue(headers.allSatisfy { $0.layer == .layerIII && $0.bitrateKbps == 32 })
    }

    // upstream-test: tests/vbr_roundtrip.rs::vbr_emits_mixed_bitrate_indices_for_mixed_content
    func test_vbr_emits_mixed_bitrate_indices_for_mixed_content() throws {
        let bytes = try stream(mixed(10), range: 32...320)
        let rates = MP3FrameWalker(bytes).compactMap { $0.header.bitrateKbps }
        XCTAssertGreaterThanOrEqual(rates.count, 20)
        XCTAssertGreaterThanOrEqual(Set(rates).count, 2)
    }

    // upstream-test: tests/vbr_roundtrip.rs::vbr_stream_walks_with_frame_walker
    func test_vbr_stream_walks_with_frame_walker() throws {
        let bytes = try stream(mixed(5), range: 64...192)
        let frames = Array(MP3FrameWalker(bytes))
        XCTAssertGreaterThanOrEqual(frames.count, 10)
        XCTAssertTrue(frames.allSatisfy { $0.data.count == $0.header.frameLength })
        XCTAssertEqual(frames.reduce(0) { $0 + $1.data.count }, bytes.count)
    }

    // upstream-test: tests/vbr_roundtrip.rs::vbr_demuxer_consumes_stream_without_error
    func test_vbr_demuxer_consumes_stream_without_error() throws {
        XCTAssertGreaterThanOrEqual(try integrationPackets(stream(mixed(8), range: 64...256)).count, 16)
    }

    // upstream-test: tests/vbr_roundtrip.rs::vbr_with_xing_toc_auto_fills_seek_table
    func test_vbr_with_xing_toc_auto_fills_seek_table() throws {
        let bytes = try stream(mixed(10), range: 64...192, tagged: true)
        let tag = try XCTUnwrap(MP3Demuxer(data: Data(bytes)).xing)
        XCTAssertEqual(tag.id, .xing)
        XCTAssertEqual(tag.flags, 7)
        let toc = try XCTUnwrap(tag.toc)
        XCTAssertEqual(toc[0], 0)
        XCTAssertEqual(toc, toc.sorted())
        XCTAssertGreaterThanOrEqual(toc[99], 200)
    }

    // upstream-test: tests/vbr_roundtrip.rs::vbr_xing_toc_bytes_field_matches_audio_region
    func test_vbr_xing_toc_bytes_field_matches_audio_region() throws {
        let bytes = try stream(mixed(8), range: 64...192, nominal: 256, tagged: true)
        let tag = try XCTUnwrap(MP3Demuxer(data: Data(bytes)).xing)
        let frames = Array(MP3FrameWalker(bytes))
        XCTAssertEqual(tag.frames, UInt32(frames.count - 1))
        XCTAssertEqual(tag.bytes, UInt32(frames.reduce(0) { $0 + $1.data.count }))
    }

    // upstream-test: tests/vbr_roundtrip.rs::vbr_xing_toc_seeks_via_demuxer
    func test_vbr_xing_toc_seeks_via_demuxer() throws {
        let bytes = try stream(mixed(10), range: 64...192, tagged: true)
        let demux = try MP3Demuxer(data: Data(bytes))
        let tag = try XCTUnwrap(demux.xing)
        XCTAssertNotNil(tag.toc)
        XCTAssertEqual(tag.flags & 4, 4)
        let landed = try demux.seek(to: demux.durationSamples / 2)
        XCTAssertEqual(landed % 1152, 0)
        XCTAssertGreaterThan(landed, 0)
        XCTAssertLessThan(landed, demux.durationSamples)
        XCTAssertEqual(demux.nextPacket()?.pts, landed)
        XCTAssertEqual(demux.nextPacket()?.pts, landed + 1152)
    }

    // upstream-test: tests/vbr_roundtrip.rs::vbr_with_only_min_index_matches_cbr_at_that_index
    func test_vbr_with_only_min_index_matches_cbr_at_that_index() throws {
        let pcm = integrationSine(5 * 1152)
        let cbr = try encoder(128)
        try cbr.pushSamples(pcm)
        for bytes in try [cbr.finish(), stream(pcm, range: 128...128, nominal: 128)] {
            XCTAssertTrue(MP3FrameWalker(bytes).allSatisfy { $0.header.bitrateKbps == 128 })
        }
    }
}
