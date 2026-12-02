import XCTest
@testable import OxideAVMP3

final class CRCIntegrationTests: XCTestCase {
    private func silence(_ n: Int, protected: Bool) throws -> [UInt8] {
        var settings = EncoderConfig(sampleRate: 44_100, bitrateKbps: 128, channelMode: .mono)
        settings.crcEnabled = protected
        return try integrationEncode(Array(repeating: 0, count: 1152 * n), with: settings)
    }

    // upstream-test: tests/crc_roundtrip.rs::crc_enabled_stream_has_valid_per_frame_crc16
    func test_crc_enabled_stream_has_valid_per_frame_crc16() throws {
        let frames = try Array(MP3FrameWalker(silence(4, protected: true)))
        XCTAssertFalse(frames.isEmpty)
        for frame in frames {
            let bytes = Array(frame.data)
            let header = try MP3FrameHeader.parse(bytes)
            XCTAssertTrue(header.crcProtected)
            let side = Array(bytes[6..<23])
            let stored = UInt16(bytes[4]) << 8 | UInt16(bytes[5])
            XCTAssertEqual(stored, crc16Layer3(header: Array(bytes[..<4]), sideInfo: side))
            XCTAssertNoThrow(try parseSideInfo(header, side))
        }
    }

    // upstream-test: tests/crc_roundtrip.rs::crc_enabled_and_disabled_streams_have_same_per_frame_length
    func test_crc_enabled_and_disabled_streams_have_same_per_frame_length() throws {
        let protected = try silence(6, protected: true)
        let plain = try silence(6, protected: false)
        XCTAssertEqual(protected.count, plain.count)
        XCTAssertEqual(MP3FrameWalker(protected).map { $0.data.count }, MP3FrameWalker(plain).map { $0.data.count })
    }

    // upstream-test: tests/crc_roundtrip.rs::crc_enabled_stream_decodes_via_existing_decoder
    func test_crc_enabled_stream_decodes_via_existing_decoder() throws {
        let samples = try integrationDecode(silence(4, protected: true)).flatMap { $0 }
        XCTAssertFalse(samples.isEmpty)
        XCTAssertTrue(samples.allSatisfy { $0.magnitude < 8000 })
    }
}
