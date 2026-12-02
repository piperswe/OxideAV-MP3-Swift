import Foundation
import XCTest
@testable import OxideAVMP3

func decoderTonePackets(rate: Int = 44_100, bitrate: Int = 128, divisor: Int = 4,
                        frequencies: [Float] = [440], amplitude: Float = 0.5,
                        midSide: Bool = false, short: Bool = false) throws -> [[UInt8]] {
    var settings = MP3Encoder.Settings(sampleRate: rate, bitrateKbps: bitrate,
                                       channelMode: frequencies.count == 1 ? .mono : .stereo)
    if midSide { settings.stereo = .midSide }
    if short { settings.blockMode = .short }
    var samples = [Int16]()
    for i in 0..<(rate / divisor) {
        let t = Float(i) / Float(rate)
        for f in frequencies {
            samples.append(Int16((sin((2 * Float.pi) * f * t) * (amplitude * 32767)).rounded()))
        }
    }
    let encoder = try MP3Encoder(settings: settings)
    try encoder.pushSamples(samples)
    let wire = try encoder.finish()
    XCTAssertGreaterThan(wire.count, frequencies.count * 100)
    return try decoderPackets(Data(wire))
}

/// Reference chain drives each primitive directly, independently positioning its bit reader
/// and keeping its own channel/filter memories. Returns unrounded PCM when comparing WAVs.
func decoderDirectPlanes(_ packets: [[UInt8]], channels: Int, skipInfoCarrier: Bool = false) throws -> [[Float]] {
    var reservoir = Reservoir()
    var synthesis = [SynthState(), SynthState()]
    var imdct = [IMDCTState(), IMDCTState()]
    var output = Array(repeating: [Float](), count: channels)
    for (index, packet) in packets.enumerated() {
        let h = try MP3FrameHeader.parse(packet)
        let start = h.crcProtected ? 6 : 4
        let side = try parseSideInfo(h, Array(packet.dropFirst(start)))
        let slot = Array(packet.dropFirst(start + side.byteLength))
        let carrier = skipInfoCarrier && index == 0 && XingTag.locate(in: packet, header: h) != nil
        if carrier && h.version == .mpeg2 { continue }
        guard let run = try? reservoir.assemble(side.mainDataBegin, slot) else { continue }
        if carrier { continue }
        let sf = try decodeScalefactors(h, side, run)
        var cursor = MainDataReader(run)
        for gr in 0..<side.granuleCount {
            var spectra = [[Float]]()
            for ch in 0..<side.channels {
                let g = side.granules[gr][ch]
                let part2 = sf.part2Bits[gr][ch]
                var codes = cursor
                codes.skipAvailable(part2)
                let quantized = try decodeHuffman(&codes, g, max(0, g.part23Length - part2), h.sampleRate, h.version)
                let spectrum = requantize(quantized, g, sf.granules[gr][ch], h.sampleRate, h.version)
                spectra.append(reorder(spectrum, g, h.sampleRate, h.version))
                cursor.skipAvailable(g.part23Length)
            }
            if h.channelMode == .jointStereo {
                var left = spectra[0]
                var right = spectra[1]
                processStereo(&left, &right, sf.granules[gr][1], side.granules[gr][1],
                              h.modeExtension, h.sampleRate, h.version)
                spectra = [left, right]
            }
            for (ch, xr) in spectra.enumerated() {
                let gc = side.granules[gr][ch]
                let xrAlias = aliasReduce(xr, gc)
                let bands = imdctGranule(xrAlias, gc, &imdct[ch])
                output[ch] += synthGranule(bands, &synthesis[ch])
            }
        }
    }
    return output
}

func decoderCollectedPlanes(_ packets: [[UInt8]], channels: Int, decoder: MP3Decoder = MP3Decoder()) throws -> [[Int16]] {
    var planes = Array(repeating: [Int16](), count: channels)
    for packet in packets {
        try decoder.sendFrameBytes(packet)
        for entry in try decoderDrain(decoder) {
            guard case let .audio(frame) = entry.event else { throw MP3DecoderError.unsupportedLayer }
            XCTAssertEqual(frame.planes.count, channels)
            for ch in 0..<channels { planes[ch] += frame.planes[ch] }
        }
    }
    decoder.flush()
    XCTAssertTrue(try decoderDrain(decoder).isEmpty)
    return planes
}

final class CodecDecoderTests: XCTestCase {
    // upstream-test: src/codec_decoder.rs::make_decoder_accepts_mono_and_stereo
    func testMonoStereoConstructors() throws {
        XCTAssertEqual(try MP3Decoder(channels: 1).codecID, "mp3")
        XCTAssertEqual(try MP3Decoder(channels: 2).codecID, "mp3")
    }

    // upstream-test: src/codec_decoder.rs::make_decoder_rejects_unsupported_channel_count
    func testRejectsUnsupportedChannels() {
        for count in [0, 3] {
            XCTAssertThrowsError(try MP3Decoder(channels: count)) {
                XCTAssertEqual($0 as? MP3DecoderError, .invalidChannelCount)
            }
        }
    }

    // upstream-test: src/codec_decoder.rs::make_decoder_builds_and_reports_output_params
    func testUnresolvedOutputParameters() throws {
        let d = try MP3Decoder(sampleRate: 44100, channels: 1)
        XCTAssertEqual(d.codecID, "mp3")
        XCTAssertNil(d.outputParameters)
    }

    // upstream-test: src/codec_decoder.rs::channel_mode_layouts
    func testChannelModes() throws {
        for (mode, layout) in [(0, MP3ChannelLayout.stereo), (1,.stereo), (2,.dualChannel), (3,.mono)] {
            let header = try MP3FrameHeader(rawValue: 0xfffb9000 | UInt32(mode << 6))
            XCTAssertEqual(MP3PCMFormat(header).layout, layout)
        }
    }

    // upstream-test: src/codec_decoder.rs::receive_frame_before_send_returns_need_more
    func testReceiveBeforeInput() {
        XCTAssertThrowsError(try MP3Decoder().receiveFrame()) { XCTAssertEqual($0 as? MP3DecoderError, .needMore) }
    }

    // upstream-test: src/codec_decoder.rs::receive_frame_after_flush_returns_eof_once_drained
    func testFlushDrainsToEOF() {
        let d = MP3Decoder()
        d.flush()
        d.flush()
        XCTAssertThrowsError(try d.receiveFrame()) { XCTAssertEqual($0 as? MP3DecoderError, .endOfStream) }
    }

    // upstream-test: src/codec_decoder.rs::send_packet_after_flush_errors
    func testInputAfterFlushFails() {
        let d = MP3Decoder()
        d.flush()
        XCTAssertThrowsError(try d.sendFrameBytes([])) { XCTAssertEqual($0 as? MP3DecoderError, .alreadyFlushed) }
    }

    // upstream-test: src/codec_decoder.rs::reset_clears_state_so_first_subsequent_packet_is_decodable
    func testResetGivesCleanRestart() throws {
        let packets = try decoderTonePackets(divisor: 10)
        let d = MP3Decoder()
        for p in packets.prefix(2) { try d.sendFrameBytes(p); _ = try decoderDrain(d) }
        d.reset()
        let restarted = try decoderCollectedPlanes(packets, channels: 1, decoder: d)
        XCTAssertEqual(restarted, try decoderCollectedPlanes(packets, channels: 1))
    }

    // upstream-test: src/codec_decoder.rs::send_packet_accepts_mpeg25_8khz_header_through_the_guard
    // upstream-test: src/codec_decoder.rs::send_packet_accepts_mpeg25_12khz_header_through_the_guard
    // upstream-test: src/codec_decoder.rs::send_packet_accepts_mpeg2_lsf_header_through_the_guard
    func testLowRateSilentFrames() throws {
        for (bits, rate, version) in [(UInt32(0xffe338c0), 8000, MPEGVersion.mpeg25),
                                      (0xffe344c0,12000,.mpeg25),(0xfff380c0,22050,.mpeg2)] {
            let h = try MP3FrameHeader(rawValue: bits)
            XCTAssertEqual(h.version, version)
            XCTAssertEqual(h.sampleRate, rate)
            let packet = try encodeSilentFrame(h)
            let frame = try decoderCollectedPlanes([packet], channels: 1)
            XCTAssertEqual(frame[0], Array(repeating: 0, count: 576))
        }
    }

    // upstream-test: src/codec_decoder.rs::trait_decode_mpeg25_8khz_byte_exact_with_direct_chain
    // upstream-test: src/codec_decoder.rs::trait_decode_mpeg25_11025_byte_exact_with_direct_chain
    // upstream-test: src/codec_decoder.rs::trait_decode_matches_direct_chain_byte_exact
    func testDirectChainMatchesPacketDecoder() throws {
        for (rate, bitrate, divisor, frequency) in [(8000,24,2,220), (11025,32,2,220), (44100,128,4,440)] {
            let packets = try decoderTonePackets(rate: rate, bitrate: bitrate, divisor: divisor, frequencies: [Float(frequency)])
            let h = try MP3FrameHeader.parse(XCTUnwrap(packets.first))
            XCTAssertEqual(h.sampleRate, rate)
            if rate != 44100 { XCTAssertEqual(h.version, .mpeg25); XCTAssertEqual(h.samplesPerFrame, 576) }
            let trait = try decoderCollectedPlanes(packets, channels: 1)
            let direct = try decoderDirectPlanes(packets, channels: 1).map { $0.map(pcmFloatToInt16) }
            XCTAssertEqual(trait, direct)
            XCTAssertTrue(trait[0].contains { abs(Int($0)) > 64 })
        }
    }

    // upstream-test: src/codec_decoder.rs::trait_decode_short_block_runs_reorder_and_is_not_silent
    func testForcedShortWithReorder() throws {
        let packets = try decoderTonePackets(bitrate: 192, short: true)
        let granules = try packets.flatMap { packet -> [GranuleChannel] in
            let h = try MP3FrameHeader.parse(packet)
            let side = try parseSideInfo(h, Array(packet.dropFirst(h.crcProtected ? 6 : 4)))
            return side.granules.prefix(side.granuleCount).map { $0[0] }
        }
        XCTAssertTrue(granules.contains { $0.shortBlock })
        let samples = try decoderCollectedPlanes(packets, channels: 1)[0]
        XCTAssertEqual(samples, try decoderDirectPlanes(packets, channels: 1)[0].map(pcmFloatToInt16))
        let energy = samples.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(max(1, samples.count))
        XCTAssertTrue(energy.isFinite && energy > 0)
        XCTAssertGreaterThan(zip(samples, samples.dropFirst()).filter { ($0 >= 0) != ($1 >= 0) }.count, 10)
    }

    // upstream-test: tests/decoder_trait_free_format_roundtrip.rs::free_format_header_has_no_derivable_length
    // upstream-test: tests/decoder_trait_free_format_roundtrip.rs::free_format_bare_sync_is_rejected
    func testFreeFormatHeader() throws {
        let packet = try XCTUnwrap(decoderTonePackets(divisor: 8).first)
        let cbr = try MP3FrameHeader.parse(packet)
        XCTAssertEqual(cbr.bitrateIndex, 9)
        XCTAssertNotNil(cbr.frameLength)
        var bytes = Array(packet.prefix(4))
        bytes[2] &= 0xf
        let free = try MP3FrameHeader.parse(bytes)
        XCTAssertTrue(free.isFreeFormat)
        XCTAssertEqual(free.bitrateIndex, 0)
        XCTAssertNil(free.frameLength)
        XCTAssertEqual(free.version, cbr.version)
        XCTAssertEqual(free.layer, cbr.layer)
        XCTAssertEqual(free.sampleRate, cbr.sampleRate)
        XCTAssertEqual(free.channels, cbr.channels)
        XCTAssertThrowsError(try MP3Decoder().sendFrameBytes(bytes)) {
            XCTAssertEqual($0 as? MP3DecoderError, .truncatedPacket)
        }
    }

    // upstream-test: tests/decoder_trait_free_format_roundtrip.rs::free_format_decode_byte_exact_against_cbr
    // upstream-test: tests/decoder_trait_free_format_roundtrip.rs::free_format_decode_stereo_byte_exact
    func testFreeFormatDecodesExactlyLikeCBR() throws {
        for channels in 1...2 {
            let stereo = channels == 2
            let cbr = try decoderTonePackets(bitrate: stereo ? 192 : 128, divisor: stereo ? 4 : 2,
                                             frequencies: stereo ? [440,660] : [440], amplitude: stereo ? 0.4 : 0.45)
            XCTAssertGreaterThan(cbr.count, stereo ? 2 : 4)
            let free = cbr.map { value in
                var p = value
                p[2] &= 0xf
                return p
            }
            XCTAssertTrue(try free.allSatisfy { try MP3FrameHeader.parse($0).isFreeFormat })
            let a = try decoderCollectedPlanes(cbr, channels: channels)
            XCTAssertFalse(a[0].isEmpty)
            XCTAssertEqual(try decoderCollectedPlanes(free, channels: channels), a)
        }
    }

    // upstream-test: tests/decoder_trait_stereo_roundtrip.rs::trait_decode_independent_stereo_matches_direct_chain_byte_exact
    // upstream-test: tests/decoder_trait_stereo_roundtrip.rs::trait_decode_joint_ms_stereo_matches_direct_chain_byte_exact
    func testStereoDirectChain() throws {
        for ms in [false, true] {
            let packets = try decoderTonePackets(bitrate: 192, frequencies: [440, ms ? 0 : 880], midSide: ms)
            if ms {
                let h = try MP3FrameHeader.parse(XCTUnwrap(packets.first))
                XCTAssertEqual(h.channelMode, .jointStereo)
                XCTAssertEqual(h.modeExtension, 2)
            }
            let result = try decoderCollectedPlanes(packets, channels: 2)
            let direct = try decoderDirectPlanes(packets, channels: 2).map { $0.map(pcmFloatToInt16) }
            XCTAssertEqual(result, direct)
        }
    }

    // upstream-test: tests/decoder_trait_stereo_roundtrip.rs::trait_decode_stereo_emits_planar_audioframes_with_correct_sample_count
    func testStereoPlanarFrames() throws {
        let packets = try decoderTonePackets(bitrate: 192, divisor: 8, frequencies: [220, 660], amplitude: 0.4)
        let records = try decoderTrace(packets)
        XCTAssertFalse(records.isEmpty)
        for record in records {
            guard case let .audio(f) = record.event else { return XCTFail("unexpected format switch") }
            XCTAssertEqual(f.sampleCount, 1152)
            XCTAssertEqual(f.planes.map(\.count), [1152, 1152])
        }
    }

    func testEmptyTruncatedAndRepeatedFlush() throws {
        let d = MP3Decoder()
        for bytes: [UInt8] in [[], [255], [255, 251], [255, 251, 144, 192]] {
            XCTAssertThrowsError(try d.sendFrameBytes(bytes))
        }
        let packet = try encodeSilentFrame(MP3FrameHeader(rawValue: 0xfffb90c0))
        XCTAssertThrowsError(try d.sendFrameBytes(Array(packet.dropLast())))
        try d.sendFrameBytes(packet, pts: 19)
        d.flush()
        d.flush()
        guard case let .audio(f) = try d.receiveFrame() else { return XCTFail("expected audio") }
        XCTAssertEqual(f.pts, 19)
        XCTAssertThrowsError(try d.receiveFrame()) { XCTAssertEqual($0 as? MP3DecoderError, .endOfStream) }
        d.reset()
        try d.sendFrameBytes(packet, pts: -4)
        guard case let .audio(afterReset) = try d.receiveFrame() else { return XCTFail("expected audio") }
        XCTAssertEqual(afterReset.pts, -4)
    }
}

extension CodecDecoderTests {
    // upstream-test: tests/decoder_trait_roundtrip.rs::registry_decoder_emits_audio_frames_with_monotonic_pts
    func testRegisteredPacketDecoderTimestamps() throws {
        let packets = try decoderTonePackets()
        let decoder = try MP3Registry().makeDecoder(sampleRate: 44100, channels: 1)
        var timestamps = [Int64]()
        for (index, bytes) in packets.enumerated() {
            try decoder.sendPacket(.init(data: bytes, pts: Int64(index * 1152), duration: 1152))
            for observation in try decoderDrain(decoder) {
                guard case let .audio(frame) = observation.event else { return XCTFail("Expected audio") }
                XCTAssertEqual(frame.sampleCount, 1152)
                XCTAssertEqual(frame.planes.map(\.count), [1152])
                timestamps.append(try XCTUnwrap(frame.pts))
            }
        }
        decoder.flush()
        XCTAssertFalse(timestamps.isEmpty)
        XCTAssertEqual(timestamps, packets.indices.map { Int64($0 * 1152) })
    }

    // upstream-test: tests/decoder_trait_roundtrip.rs::registry_decoder_byte_exact_against_direct_chain
    func testRegisteredPacketDecoderExactPCM() throws {
        let packets = try decoderTonePackets(divisor: 2)
        let registered = try MP3Registry().makeDecoder(sampleRate: 44100, channels: 1)
        XCTAssertEqual(try decoderCollectedPlanes(packets, channels: 1, decoder: registered),
                       try decoderDirectPlanes(packets, channels: 1).map { $0.map(pcmFloatToInt16) })
    }

    // upstream-test: tests/decoder_trait_stereo_roundtrip.rs::registry_built_decoder_handles_stereo_packets
    func testRegisteredStereoDecoderExactPCM() throws {
        let packets = try decoderTonePackets(bitrate: 192, divisor: 8, frequencies: [440, 880], amplitude: 0.4)
        let registered = try MP3Registry().makeDecoder(sampleRate: 44100, channels: 2)
        XCTAssertEqual(try decoderCollectedPlanes(packets, channels: 2, decoder: registered),
                       try decoderDirectPlanes(packets, channels: 2).map { $0.map(pcmFloatToInt16) })
    }

    // upstream-test: src/codec_decoder.rs::register_codecs_installs_both_factories
    // upstream-test: tests/decoder_trait_roundtrip.rs::registry_installs_both_encoder_and_decoder_factories
    func testRegisteredFactories() throws {
        let registry = MP3Registry()
        XCTAssertEqual(try registry.makeDecoder(codecID: "mp3").codecID, "mp3")
        let settings = MP3Encoder.Settings(sampleRate: 44100, bitrateKbps: 128, channelMode: .mono)
        _ = try registry.makeEncoder(codecID: "mp3", settings: settings)
    }
}
