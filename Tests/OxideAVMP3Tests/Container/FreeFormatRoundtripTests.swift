import Foundation
import XCTest
@testable import OxideAVMP3

final class FreeFormatRoundtripTests: XCTestCase {
    private func freeFormat(_ bytes: [UInt8]) -> [UInt8] {
        var rewritten = bytes
        for frame in MP3FrameWalker(bytes) {
            rewritten[frame.offset + 2] &= 0x0f
        }
        return rewritten
    }

    private func roundtrip(_ pcm: [Int16], bitrate: Int, mode: ChannelMode, minimumFrames: Int) throws {
        let cbr = try integrationEncode(pcm, with: .init(sampleRate: 44100, bitrateKbps: bitrate, channelMode: mode))
        let free = freeFormat(cbr)
        XCTAssertEqual(try MP3Demuxer(data: Data(cbr)).sampleRate, 44100)
        let cbrPackets = try integrationPackets(cbr)
        let freePackets = try integrationPackets(free)
        XCTAssertGreaterThan(cbrPackets.count, minimumFrames)
        XCTAssertEqual(cbrPackets.count, freePackets.count)
        for (a, b) in zip(cbrPackets, freePackets) {
            XCTAssertEqual(a.data.count, b.data.count)
            XCTAssertEqual(a.pts, b.pts)
            XCTAssertTrue(try MP3FrameHeader.parse(b.data).isFreeFormat)
        }
        func decode(_ packets: [MP3Packet]) throws -> [[Int16]] {
            let decoder = try MP3Registry().makeDecoder(sampleRate: 44100, channels: mode.channels)
            return try decoderCollectedPlanes(packets.map(\.data), channels: mode.channels, decoder: decoder)
        }
        let reference = try decode(cbrPackets)
        let result = try decode(freePackets)
        XCTAssertEqual(reference.count, mode.channels)
        XCTAssertFalse(try XCTUnwrap(reference.first).isEmpty)
        XCTAssertEqual(result, reference)
    }

    // upstream-test: tests/demuxer_free_format_roundtrip.rs::demux_free_format_mono_byte_exact_against_cbr
    func testDemuxFreeFormatMonoByteExactAgainstCBR() throws {
        let pcm = integrationSine(44100 / 2, amplitude: 0.45)
        try roundtrip(pcm, bitrate: 128, mode: .mono, minimumFrames: 4)
    }

    // upstream-test: tests/demuxer_free_format_roundtrip.rs::demux_free_format_stereo_byte_exact_against_cbr
    func testDemuxFreeFormatStereoByteExactAgainstCBR() throws {
        let left = integrationSine(44100 / 4, amplitude: 0.4)
        let right = integrationSine(44100 / 4, frequencies: [660], amplitude: 0.4)
        let interleaved = zip(left, right).flatMap { [$0, $1] }
        try roundtrip(interleaved, bitrate: 192, mode: .stereo, minimumFrames: 2)
    }

    // upstream-test: tests/demuxer_free_format_roundtrip.rs::demux_free_format_reports_derived_bitrate_and_duration
    func testDemuxFreeFormatReportsDerivedBitrateAndDuration() throws {
        let rate = 48000
        let pcm = integrationSine(rate / 2, rate: rate, frequencies: [330], amplitude: 0.4)
        let cbr = try integrationEncode(pcm, with: .init(sampleRate: rate, bitrateKbps: 128, channelMode: .mono))
        let demuxer = try MP3Demuxer(data: Data(freeFormat(cbr)))
        XCTAssertEqual(demuxer.sampleRate, rate)
        XCTAssertEqual(demuxer.bitrate, 384 * 8 * rate / 1152)
        XCTAssertEqual(demuxer.bitrate, 128000)
        XCTAssertGreaterThan(demuxer.durationSamples, 0)
    }
}
