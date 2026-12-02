import XCTest
@testable import OxideAVMP3

final class SilentFrameIntegrationTests: XCTestCase {
    private func stream(_ n: Int, bitrate: Int = 128, rate: Int = 44_100,
                        mode: ChannelMode = .stereo) throws -> [UInt8] {
        let header = try makeSilentHeader(sampleRate: rate, bitrateKbps: bitrate, mode: mode)
        let frame = try encodeSilentFrame(header)
        return Array(repeating: frame, count: n).flatMap { $0 }
    }

    // upstream-test: tests/encoder_silent_frame.rs::single_frame_self_roundtrip
    func test_single_frame_self_roundtrip() throws {
        let data = try stream(1)
        let header = try MP3FrameHeader.parse(data)
        XCTAssertEqual(header.bitrateKbps, 128)
        XCTAssertEqual(header.sampleRate, 44_100)
        XCTAssertEqual(header.channels, 2)
        XCTAssertFalse(header.crcProtected)
        let side = try parseSideInfo(header, Array(data.dropFirst(4)))
        XCTAssertEqual(side.mainDataBegin, 0)
        XCTAssertEqual(side.granuleCount, 2)
        XCTAssertEqual(side.channels, 2)
        for row in side.granules {
            for granule in row {
                XCTAssertEqual(granule.part23Length, 0)
                XCTAssertEqual(granule.bigValues, 0)
            }
        }
        XCTAssertEqual(MP3FrameWalker(data).map { Array($0.data) }, [data])
    }

    // upstream-test: tests/encoder_silent_frame.rs::multi_frame_walker_roundtrip
    func test_multi_frame_walker_roundtrip() throws {
        let cases: [(Int, Int, ChannelMode, Int)] = [(128, 44_100, .stereo, 10), (320, 48_000, .stereo, 5),
            (32, 32_000, .mono, 8), (64, 22_050, .mono, 6), (160, 24_000, .stereo, 4)]
        for (bitrate, rate, mode, n) in cases {
            let frames = try Array(MP3FrameWalker(stream(n, bitrate: bitrate, rate: rate, mode: mode)))
            XCTAssertEqual(frames.count, n)
            for frame in frames {
                XCTAssertEqual(frame.header.sampleRate, rate)
                XCTAssertEqual(frame.header.bitrateKbps, bitrate)
            }
        }
    }

    // upstream-test: tests/encoder_silent_frame.rs::demuxer_surfaces_silent_frames
    func test_demuxer_surfaces_silent_frames() throws {
        XCTAssertEqual(try integrationPackets(stream(20)).count, 20)
    }

    // upstream-test: tests/encoder_silent_frame.rs::lsf_silent_frame_roundtrip
    func test_lsf_silent_frame_roundtrip() throws {
        let frame = try stream(1, bitrate: 64, rate: 16_000, mode: .mono)
        let header = try MP3FrameHeader.parse(frame)
        XCTAssertEqual(header.version, .mpeg2)
        XCTAssertEqual(header.samplesPerFrame, 576)
        let side = try parseSideInfo(header, Array(frame.dropFirst(4)))
        XCTAssertTrue(side.lsf)
        XCTAssertEqual(side.granuleCount, 1)
    }

    // upstream-test: tests/encoder_silent_frame.rs::ffmpeg_accepts_and_decodes_to_silence
    func test_ffmpeg_accepts_and_decodes_to_silence() throws {
        #if os(macOS) || os(Linux)
        let tools = try BlackBoxTools(requiredPrograms: ["ffmpeg"])
        defer { try? tools.cleanup() }
        let input = tools.file("input.mp3")
        try Data(stream(50)).write(to: input)
        let output = try tools.run("ffmpeg", ["-v", "error", "-nostdin", "-i", input.path, "-f", "s16le", "-"])
        XCTAssertEqual(output.status, 0, output.diagnostic)
        let pcm = output.data
        XCTAssertFalse(pcm.isEmpty)
        XCTAssertTrue(pcm.count.isMultiple(of: 2))
        XCTAssertTrue(pcm.allSatisfy { $0 == 0 })
        #else
        throw XCTSkip("This platform cannot launch FFmpeg")
        #endif
    }
}
