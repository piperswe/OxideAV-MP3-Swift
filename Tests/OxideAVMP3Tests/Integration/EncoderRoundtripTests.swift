import XCTest
@testable import OxideAVMP3

final class EncoderRoundtripTests: XCTestCase {
    private let settings = EncoderConfig(sampleRate: 44100, bitrateKbps: 128, channelMode: .mono)

    // upstream-test: tests/stream_encoder_roundtrip.rs::sine_tone_one_second_self_decode_psnr
    func testOneSecondTone() throws {
        let pcm = integrationSine(44100)
        let bytes = try integrationEncode(pcm, with: settings)
        XCTAssertGreaterThan(bytes.count, 1000)
        XCTAssertTrue((38...40).contains(try integrationPackets(bytes).count))
        assertEncoderPSNR(pcm, try XCTUnwrap(integrationDecode(bytes).first), above: 20)
    }

    // upstream-test: tests/stream_encoder_roundtrip.rs::per_frame_huffman_is_buffer_roundtrips
    func testPerFrameHuffman() throws {
        let bytes = try integrationEncode(integrationSine(4 * 1152), with: settings)
        var reservoir = Reservoir()
        var nonzero = 0
        for frame in try EncodedFrame.walk(bytes).prefix(4) {
            let slot = Array(frame.frame.data.dropFirst(4 + frame.side.byteLength))
            let run = try reservoir.assemble(frame.side.mainDataBegin, slot)
            var start = 0
            for gc in frame.granules.flatMap({ $0 }) {
                var reader = MainDataReader(run, bitPosition: start)
                let lines = try decodeHuffman(&reader, gc, gc.part23Length, frame.header.sampleRate, frame.header.version)
                if lines.contains(where: { $0 != 0 }) { nonzero += 1 }
                XCTAssertLessThanOrEqual(gc.bigValues, 288)
                XCTAssertLessThanOrEqual(gc.region0Count, 15)
                XCTAssertLessThanOrEqual(gc.region1Count, 7)
                start += gc.part23Length
            }
        }
        XCTAssertGreaterThan(nonzero, 0)
    }

    // upstream-test: tests/stream_encoder_roundtrip.rs::cbr_long_block_part2_3_within_per_granule_budget
    func testCBRGranuleBudgets() throws {
        let bytes = try integrationEncode(integrationSine(8 * 1152), with: settings)
        let frameBits = (144 * 128000 / 44100 - 4 - 17) * 8
        let granules = try EncodedFrame.walk(bytes).flatMap { $0.granules.flatMap { $0 } }
        XCTAssertGreaterThanOrEqual(granules.count, 8)
        XCTAssertTrue(granules.contains { !$0.windowSwitchingFlag })
        for gc in granules {
            XCTAssertLessThanOrEqual(gc.part23Length, frameBits * 2)
            if !gc.windowSwitchingFlag {
                XCTAssertLessThanOrEqual(gc.region0Count, 15)
                XCTAssertLessThanOrEqual(gc.region1Count, 7)
            }
        }
    }

    // upstream-test: tests/stream_encoder_roundtrip.rs::silence_one_frame_decodes_to_near_zero
    func testSilence() throws {
        let bytes = try integrationEncode(Array(repeating: 0, count: 3 * 1152), with: settings)
        let plane = try XCTUnwrap(integrationDecode(bytes).first)
        let peak = plane.dropFirst(2 * 1152).map(\.magnitude).max()
        XCTAssertLessThanOrEqual(try XCTUnwrap(peak), 16)
    }

    private func registryPackets(_ chunks: [[Int16]]) throws -> [MP3Packet] {
        let encoder = try MP3Registry().makeEncoder(sampleRate: 44100, channels: 1, bitrate: 128000)
        let header = try makeSilentHeader(sampleRate: 44100, bitrateKbps: 128, mode: .mono)
        for pcm in chunks {
            try encoder.sendFrame(.audio(MP3PCMFrame(format: MP3PCMFormat(header), pts: nil, planes: [pcm])))
            XCTAssertThrowsError(try encoder.receivePacket()) { XCTAssertEqual($0 as? MP3EncoderError, .needMore) }
        }
        try encoder.flush()
        var packets: [MP3Packet] = []
        while true {
            do { packets.append(try encoder.receivePacket()) }
            catch MP3EncoderError.endOfStream { return packets }
        }
    }

    // upstream-test: tests/encoder_trait_roundtrip.rs::registry_encoder_emits_valid_mp3_frames
    func testRegistryPackets() throws {
        let pcm = integrationSine(44100 / 5)
        let half = pcm.count / 2
        let packets = try registryPackets([Array(pcm.prefix(half)), Array(pcm.dropFirst(half))])
        XCTAssertTrue((7...9).contains(packets.count))
        var previous = Int64.min
        for packet in packets {
            XCTAssertGreaterThanOrEqual(packet.data.count, 4)
            XCTAssertEqual(packet.data.prefix(1).first, 0xff)
            XCTAssertEqual(packet.data[1] & 0xe0, 0xe0)
            XCTAssertGreaterThan(packet.pts, previous)
            previous = packet.pts
            XCTAssertEqual(packet.duration, 1152)
            XCTAssertTrue(packet.isKeyframe)
        }
    }

    // upstream-test: tests/encoder_trait_roundtrip.rs::registry_encoder_self_decode_psnr
    func testRegistrySelfDecode() throws {
        let pcm = integrationSine(44100)
        let packets = try registryPackets([pcm])
        XCTAssertTrue((38...40).contains(packets.count))
        let bytes = packets.flatMap(\.data)
        XCTAssertGreaterThan(bytes.count, 1000)
        XCTAssertEqual(try integrationPackets(bytes).count, packets.count)
        assertEncoderPSNR(pcm, try XCTUnwrap(integrationDecode(bytes).first), above: 20)
    }
}
