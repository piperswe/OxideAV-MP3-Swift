import XCTest
@testable import OxideAVMP3

final class MP3MuxerTests: XCTestCase {
    private func muxed(samples: Int) throws -> (Data, [[UInt8]]) {
        let pcm = (0..<(samples * 2)).map { Int16(sin(Float($0) * 0.05) * 8000) }
        let settings = EncoderConfig(sampleRate: 44_100, bitrateKbps: 128, channelMode: .stereo)
        let frames = try MP3FrameWalker(integrationEncode(pcm, with: settings)).map { Array($0.data) }
        let muxer = try MP3Muxer(streamCodecs: ["mp3"])
        try muxer.writeHeader()
        for frame in frames { try muxer.writePacket(MP3Packet(data: frame)) }
        return (try muxer.finish(), frames)
    }

    // upstream-test: src/muxer.rs::rejects_non_mpeg_codecs_and_multiple_streams
    func test_rejects_non_mpeg_codecs_and_multiple_streams() {
        XCTAssertThrowsError(try MP3Muxer(streamCodecs: ["opus"]))
        XCTAssertThrowsError(try MP3Muxer(streamCodecs: ["mp3", "mp3"]))
    }

    // upstream-test: src/muxer.rs::writes_info_frame_then_verbatim_frames
    func test_writes_info_frame_then_verbatim_frames() throws {
        let (data, frames) = try muxed(samples: 22_050)
        XCTAssertGreaterThan(frames.count, 5)
        let header = try MP3FrameHeader.parse(data)
        let length = try XCTUnwrap(header.frameLength)
        let tag = try XCTUnwrap(XingTag.locate(in: Array(data.prefix(length)), header: header)?.tag)
        XCTAssertEqual(tag.id, .info)
        XCTAssertEqual(tag.frames, UInt32(frames.count))
        XCTAssertEqual(tag.bytes, UInt32(data.count))
        XCTAssertEqual(Array(data.dropFirst(length)), Array(frames.joined()))
        let toc = try XCTUnwrap(tag.toc)
        XCTAssertEqual(toc.first, 0)
        XCTAssertTrue(toc.dropFirst().allSatisfy { Int($0) >= length * 256 / data.count })
        XCTAssertEqual(toc, toc.sorted())
    }

    // upstream-test: src/muxer.rs::round_trips_through_the_demuxer
    func test_round_trips_through_the_demuxer() throws {
        let (data, frames) = try muxed(samples: 44_100)
        let demuxer = try MP3Demuxer(data: data)
        for frame in frames { XCTAssertEqual(demuxer.nextPacket()?.data, frame) }
        XCTAssertNil(demuxer.nextPacket())
    }

    // upstream-test: src/muxer.rs::seek_table_is_monotone_and_scaled
    func test_seek_table_is_monotone_and_scaled() {
        let toc = MP3Muxer.seekTable(offsets: (0..<1000).map { $0 * 100 }, total: 100_000)
        XCTAssertEqual(toc[0], 0)
        XCTAssertEqual(toc[50], 128)
        XCTAssertEqual(toc, toc.sorted())
    }

    func testSeekableStreamPatchesCarrierAfterExistingPrefix() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let prefix = Data([1, 2, 3, 4])
        try prefix.write(to: url)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        let muxer = try MP3StreamMuxer(output: handle)
        try muxer.writeHeader()
        for rate in [128, 160] {
            let header = try makeSilentHeader(sampleRate: 44_100, bitrateKbps: rate, mode: .stereo)
            try muxer.writeFrame(encodeSilentFrame(header))
        }
        try muxer.writeTrailer()
        let data = try Data(contentsOf: url)
        XCTAssertEqual(try handle.offset(), UInt64(data.count))
        XCTAssertEqual(data.prefix(prefix.count), prefix)
        let demux = try MP3Demuxer(data: Data(data.dropFirst(prefix.count)))
        XCTAssertEqual(demux.xing?.id, .xing)
        XCTAssertEqual(demux.xing?.frames, 2)
        XCTAssertEqual(demux.xing?.bytes, UInt32(data.count - prefix.count))
    }

    #if os(macOS) || os(Linux)
    func testPipeLeavesPlaceholderAndWritesAudio() async throws {
        let pipe = Pipe()
        let writer = pipe.fileHandleForWriting
        let reader = pipe.fileHandleForReading
        let contents = Task.detached { reader.readDataToEndOfFile() }
        defer { try? writer.close() }
        let muxer = try MP3StreamMuxer(output: writer)
        try muxer.writeHeader()
        let header = try makeSilentHeader(sampleRate: 44_100, bitrateKbps: 128, mode: .stereo)
        let frame = try encodeSilentFrame(header)
        try muxer.writeFrame(frame)
        try muxer.writeTrailer()
        try writer.close()
        let data = await contents.value
        XCTAssertEqual(data.count, frame.count * 2)
        XCTAssertEqual(Array(data.dropFirst(frame.count)), frame)
        let tag = try XCTUnwrap(XingTag.locate(in: Array(data.prefix(frame.count)), header: header)?.tag)
        XCTAssertEqual(tag.frames, 0)
        XCTAssertEqual(tag.bytes, 0)
    }
    #endif
}
