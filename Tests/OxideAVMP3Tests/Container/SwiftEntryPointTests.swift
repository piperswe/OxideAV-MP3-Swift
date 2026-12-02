import Foundation
import XCTest
import OxideAVMP3

final class SwiftEntryPointTests: XCTestCase {
    func testNonzeroDataIndicesAndFileRoundtrip() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "raw_44100", withExtension: "mp3",
                                                   subdirectory: "Fixtures/splice"))
        let bytes = try Data(contentsOf: url)
        let prefix = Data(repeating: 0x7f, count: 9)
        let slice = (prefix + bytes).dropFirst(prefix.count)
        XCTAssertEqual(slice.startIndex, 9)
        XCTAssertEqual(try MP3FrameHeader.parse(slice), try MP3FrameHeader.parse(bytes))
        XCTAssertEqual(MP3Demuxer.probe(slice), MP3Demuxer.probe(bytes))
        let file = try MP3Demuxer(contentsOf: url)
        let memory = try MP3Demuxer(data: slice)
        for _ in 0..<file.audioFrameCount { XCTAssertEqual(file.nextPacket(), memory.nextPacket()) }
        XCTAssertNil(memory.nextPacket())
        // 2,304 ticks at 88.2 kHz land exactly on frame 1 at 44.1 kHz.
        let landed = try file.seek(to: MP3Timestamp(ticks: 2304, timeBaseDenominator: 88200))
        XCTAssertEqual(landed, MP3Timestamp(ticks: 1152, timeBaseDenominator: 44100))
        XCTAssertEqual(file.nextPacket()?.timestamp, landed)
        XCTAssertEqual(try file.seek(to: MP3Timestamp(ticks: .max, timeBaseDenominator: 1)).ticks, file.durationSamples)
        XCTAssertThrowsError(try file.seek(to: MP3Timestamp(ticks: 0, timeBaseDenominator: 0)))
        XCTAssertEqual(try MP3Decoder.decode(contentsOf: url), try MP3Decoder.decode(data: slice))
    }

    func testInterleavedChunkBoundariesAndFileOutput() throws {
        let pcm = (0..<10000).map { Int16(($0 * 71) % 1023 - 511) }
        var options = MP3Encoder.Settings(sampleRate: 44100, bitrateKbps: 128, channelMode: .stereo)
        options.infoFrameEnabled = true
        let whole = try MP3Encoder(settings: options)
        try whole.pushSamples(pcm)
        let expected = try whole.finish()
        let split = try MP3Encoder(settings: options)
        try split.pushSamples([Int16]())
        let sizes = [2,126,2302,8,1154]
        var index = 0
        var chunk = 0
        while index < pcm.count {
            let end = min(index + sizes[chunk % sizes.count], pcm.count)
            try split.pushSamples(pcm[index..<end])
            index = end
            chunk += 1
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp3")
        defer { try? FileManager.default.removeItem(at: url) }
        try split.finish(to: url)
        XCTAssertEqual(try Data(contentsOf: url), Data(expected))
        XCTAssertEqual(try MP3Demuxer(contentsOf: url).trimmedDurationSamples, Int64(pcm.count / 2))
    }

    func testRegistryResolvesCodecAndContainerIndependently() throws {
        let registry = MP3Registry()
        XCTAssertEqual(registry.codecID(matroskaID: "A_MPEG/L3"), "mp3")
        XCTAssertEqual(registry.codecID(waveFormat: 0x55), "mp3")
        XCTAssertNil(registry.codecID(waveFormat: 0x50))
        XCTAssertEqual(registry.formatName(fileExtension: "mp2"), "mp3")
        XCTAssertThrowsError(try registry.makeDecoder(codecID: "mp2"))
        XCTAssertThrowsError(try registry.makeEncoder(codecID: "mp1"))
        XCTAssertThrowsError(try registry.makeMuxer(streamCodecs: ["flac"]))
        XCTAssertThrowsError(try registry.openDemuxer(format: "wav", data: Data()))
    }

    func testPacketEncoderAcceptsPublicPlanarPCM() throws {
        let registry = MP3Registry()
        let planar = try registry.makeEncoder(sampleRate: 22050, channels: 2, bitrate: 64000)
        let packed = try registry.makeEncoder(sampleRate: 22050, channels: 2, bitrate: 64000)
        let left = (0..<720).map { Int16($0 * 29 - 10000) }
        let right = left.map { -$0 }
        let format = MP3PCMFormat(sampleRate: 22050, layout: .stereo)
        try planar.sendFrame(.audio(MP3PCMFrame(format: format, planes: [left, right])))
        try packed.sendSamples(zip(left, right).flatMap { [$0.0, $0.1] })
        try planar.flush()
        try packed.flush()
        var count = 0
        while let packet = try? packed.receivePacket() {
            XCTAssertEqual(try planar.receivePacket(), packet)
            count += 1
        }
        XCTAssertGreaterThan(count, 0)
        XCTAssertThrowsError(try planar.receivePacket()) {
            XCTAssertEqual($0 as? MP3EncoderError, .endOfStream)
        }
    }
}
