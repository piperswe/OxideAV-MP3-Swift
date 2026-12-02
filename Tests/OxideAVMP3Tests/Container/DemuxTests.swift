import Foundation
import XCTest
@testable import OxideAVMP3

final class DemuxTests: XCTestCase {
    private let normal: UInt32 = 0xfffb9004

    private func bytes(_ word: UInt32) -> [UInt8] {
        [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: word >> $0) }
    }

    private func stream(_ word: UInt32, count: Int, length: Int? = nil) throws -> Data {
        let h = try MP3FrameHeader(rawValue: word)
        let frameLength = try XCTUnwrap(length ?? h.frameLength)
        var frame = Data(bytes(word))
        frame.append(Data(count: frameLength - 4))
        return (0..<count).reduce(into: Data()) { out, _ in out.append(frame) }
    }

    private func packets(_ d: MP3Demuxer) -> [MP3Packet] {
        var list: [MP3Packet] = []
        while let packet = d.nextPacket() { list.append(packet) }
        XCTAssertNil(d.nextPacket())
        return list
    }

    private func tagLength(_ header: [UInt8]) -> Int? {
        MPEGFraming(data: Data(header), end: header.count).id3Length(at: 0)
    }

    // upstream-test: src/demuxer.rs::rejects_truncated_input
    // upstream-test: src/demuxer.rs::rejects_free_format_frame_shorter_than_header
    // upstream-test: src/demuxer.rs::free_format_single_frame_is_rejected
    func testRejectedStreams() throws {
        XCTAssertThrowsError(try MP3Demuxer(data: Data()))
        XCTAssertThrowsError(try MP3Demuxer(data: Data([255])))
        XCTAssertThrowsError(try MP3Demuxer(data: Data([255,255,1,255,255,0,255])))
        XCTAssertThrowsError(try MP3Demuxer(data: stream(0xfffb0004, count: 1, length: 521)))
    }

    // upstream-test: src/demuxer.rs::synchsafe_decode_matches_spec_examples
    // upstream-test: src/demuxer.rs::id3v2_total_len_includes_header_and_footer
    func testTagLengths() {
        let prefix = Array("ID3".utf8) + [3, 0, 0]
        for (size, expected) in [([0,0,0,0],0), ([0,0,0,127],127), ([0,0,1,0],128),
                                 ([0,0,0,75],75), ([127,127,127,127],0x0fffffff)] {
            XCTAssertEqual(tagLength(prefix + size.map(UInt8.init)), 10 + expected)
        }
        XCTAssertEqual(tagLength(Array("ID3".utf8) + [4,0,16,0,0,0,75]), 95)
        XCTAssertNil(tagLength(Array("XYZ".utf8) + [0,0,0,0,0,0,0]))
    }

    // upstream-test: src/demuxer.rs::cbr_emits_n_packets_with_monotonic_pts
    // upstream-test: src/demuxer.rs::free_format_unpadded_emits_n_packets
    // upstream-test: src/demuxer.rs::duration_micros_for_cbr
    func testConstantRateTimeline() throws {
        for (word, count, length, bps) in [(normal,8,417,128000), (0xfffb0004,6,521,521*8*44100/1152)] {
            let d = try MP3Demuxer(data: stream(word, count: count, length: length))
            XCTAssertEqual(d.sampleRate, 44100)
            XCTAssertEqual(d.channels, 2)
            XCTAssertEqual(d.bitrate, bps)
            XCTAssertEqual(d.audioFrameCount, count)
            XCTAssertEqual(d.durationSamples, Int64(count * 1152))
            if word == normal { XCTAssertEqual(d.durationMicroseconds, 208979) }
            let all = packets(d)
            XCTAssertEqual(all.count, count)
            for (index, packet) in all.enumerated() {
                XCTAssertEqual(packet.pts, Int64(index * 1152))
                XCTAssertEqual(packet.data.count, length)
                XCTAssertEqual(packet.duration, 1152)
                XCTAssertTrue(packet.isKeyframe)
            }
        }
    }

    // upstream-test: src/demuxer.rs::free_format_mixed_padding_lengths
    func testFreeFormatPadding() throws {
        let lengths = [522,521,522,521]
        var input = Data()
        for length in lengths { input += try stream(length == 522 ? 0xfffb0204 : 0xfffb0004, count: 1, length: length) }
        let d = try MP3Demuxer(data: input)
        XCTAssertEqual(d.bitrate, 521 * 8 * 44100 / 1152)
        XCTAssertEqual(packets(d).map { $0.data.count }, lengths)
    }

    // upstream-test: src/demuxer.rs::skips_id3v2_header_and_id3v1_trailer
    func testLeadingAndTrailingID3() throws {
        let head = Data("ID3".utf8) + Data([3,0,0,0,0,0,75]) + Data(count: 75)
        let tail = Data("TAG".utf8) + Data(count: 125)
        let d = try MP3Demuxer(data: head + stream(normal, count: 3) + tail)
        XCTAssertTrue(d.tags.id3v2Present && d.tags.id3v1Present)
        XCTAssertEqual(d.tags.id3v2Size, 85)
        XCTAssertEqual(d.firstAudioFrameOffset, 85)
        XCTAssertEqual(packets(d).count, 3)
    }

    // upstream-test: src/demuxer.rs::side_info_len_matrix
    func testSideInformationLengths() throws {
        for (raw, length): (UInt32, Int) in [(0xfffb90c0,17),(0xfffb9000,32),(0xfff380c0,9),(0xfff38000,17)] {
            XCTAssertEqual(try MP3FrameHeader(rawValue: raw).sideInfoLength, length)
        }
    }

    // upstream-test: src/demuxer.rs::keyframe_flag_tracks_main_data_begin
    // upstream-test: src/demuxer.rs::frame_main_data_begin_matches_side_info_parser
    func testReservoirBackPointer() throws {
        let word = normal | 0xc0
        let h = try MP3FrameHeader(rawValue: word)
        XCTAssertEqual(h.channelMode, .mono)
        for pointer in [0,1,7,9,255,256,300,511] {
            var input = try stream(word, count: 3)
            for offset in stride(from: 0, to: input.count, by: 417) {
                input[offset + 4] = UInt8(pointer >> 1)
                input[offset + 5] = UInt8((pointer & 1) << 7)
            }
            XCTAssertEqual(try parseSideInfo(h, Array(input[4..<21])).mainDataBegin, pointer)
            XCTAssertEqual(try MP3Demuxer(data: input).nextPacket()?.isKeyframe, pointer == 0)
        }
    }

    // upstream-test: src/demuxer.rs::seek_to_returns_pts_for_cbr
    // upstream-test: src/demuxer.rs::seek_lands_on_frame_aligned_pts_and_stays_monotone
    func testSeekToFrame() throws {
        let d = try MP3Demuxer(data: stream(normal, count: 16))
        let landed = try d.seek(to: 5760)
        XCTAssertLessThanOrEqual(abs(landed - 5760), 1152)
        XCTAssertEqual(landed % 1152, 0)
        XCTAssertEqual(d.nextPacket()?.pts, landed)
        let longer = try MP3Demuxer(data: stream(normal, count: 32))
        XCTAssertEqual(try longer.seek(to: 8564), 7 * 1152)
        for i in 7..<11 { XCTAssertEqual(longer.nextPacket()?.pts, Int64(i * 1152)) }
        XCTAssertThrowsError(try longer.seek(to: -1))
    }

    private func packed(_ version: Int, _ layer: Int, _ bitrate: Int, _ rate: Int, _ mode: Int) -> UInt32 {
        let fields = [(version,19), (layer,17), (bitrate,12), (rate,10), (mode,6)]
        return fields.reduce(0xffe10000) { $0 | UInt32($1.0) << $1.1 }
    }

    // upstream-test: src/demuxer.rs::codec_id_tag_and_timing_follow_the_layer
    func testLayerIdentificationAndTiming() throws {
        typealias Row = (Int, Int, Int, Int, Int, String, UInt16, Int, Int, Int)
        let table: [Row] = [
            (3,3,6,0,0,"mp1",0x50,384,44100,208), (3,3,14,1,3,"mp1",0x50,384,48000,448),
            (2,3,8,1,0,"mp1",0x50,384,24000,256), (0,3,4,2,3,"mp1",0x50,384,8000,384),
            (3,2,10,1,0,"mp2",0x50,1152,48000,576), (3,2,4,2,3,"mp2",0x50,1152,32000,288),
            (2,2,8,0,0,"mp2",0x50,1152,22050,417), (2,2,4,2,3,"mp2",0x50,1152,16000,288),
            (0,2,4,1,3,"mp2",0x50,1152,12000,384), (3,1,9,0,0,"mp3",0x55,1152,44100,417),
            (2,1,8,1,0,"mp3",0x55,576,24000,192), (0,1,4,2,3,"mp3",0x55,576,8000,288),
        ]
        for (v,l,b,r,m,id,tag,spf,rate,length) in table {
            let word = packed(v,l,b,r,m)
            let header = try MP3FrameHeader(rawValue: word)
            let input = try stream(word, count: 40)
            let d = try MP3Demuxer(data: input)
            XCTAssertEqual(input.count, length * 40)
            XCTAssertEqual(MP3Demuxer.probe(input), 75)
            XCTAssertEqual(d.layer, header.layer)
            XCTAssertNil(d.layerChangeOffset)
            XCTAssertNil(d.xing)
            XCTAssertEqual(d.layer.codecID, id)
            XCTAssertEqual(d.layer.waveFormat, tag)
            XCTAssertEqual(d.sampleRate, rate)
            XCTAssertEqual(d.channels, m == 3 ? 1 : 2)
            XCTAssertEqual(d.bitrate, try XCTUnwrap(header.bitrateKbps) * 1000)
            XCTAssertEqual(d.durationSamples, Int64(spf * 40))
            XCTAssertEqual(d.audioFrameCount, 40)
            XCTAssertEqual(d.durationMicroseconds, Int64(spf * 40 * 1000000 / rate))
            for i in 0..<40 {
                let p = try XCTUnwrap(d.nextPacket())
                XCTAssertEqual(p.data.count, length)
                XCTAssertEqual(p.pts, Int64(i * spf))
                XCTAssertEqual(p.duration, Int64(spf))
                XCTAssertEqual(p.timeBaseDenominator, rate)
                XCTAssertTrue(p.isKeyframe)
            }
            XCTAssertNil(d.nextPacket())
            XCTAssertEqual(try d.seek(to: Int64(35 * spf + 7)), Int64(35 * spf))
            XCTAssertEqual(d.nextPacket()?.pts, Int64(35 * spf))
        }
    }

    // upstream-test: src/demuxer.rs::layer_change_ends_the_stream
    func testLayerChange() throws {
        let one = try stream(packed(3,3,6,1,0), count: 5)
        let two = try stream(packed(3,2,10,1,0), count: 6)
        let three = try stream(packed(3,1,9,1,0), count: 7)
        for (a,b,id,n,spf) in [(two,three,"mp2",6,1152),(three,two,"mp3",7,1152),(one,two,"mp1",5,384),(three,one,"mp3",7,1152)] {
            let d = try MP3Demuxer(data: a + b + a)
            XCTAssertEqual(d.layer.codecID, id)
            XCTAssertEqual(d.durationSamples, Int64(n*spf))
            XCTAssertEqual(d.audioFrameCount, n)
            XCTAssertEqual(d.framingSwitchCount, 0)
            XCTAssertEqual(d.layerChangeOffset, a.count)
            XCTAssertEqual(d.audioEndOffset, a.count)
            XCTAssertEqual(Data(packets(d).flatMap { $0.data }), a)
            XCTAssertEqual(try d.seek(to: Int64(n * spf - 1)), Int64((n - 1) * spf))
            XCTAssertEqual(d.nextPacket()?.pts, Int64((n - 1) * spf))
            XCTAssertNil(d.nextPacket())
        }
    }

    // upstream-test: src/demuxer.rs::probe_layer_one_and_two
    // upstream-test: src/demuxer.rs::probe_scoring
    func testProbe() throws {
        let tag = Data("ID3".utf8) + Data([3,0,0,0,0,0,0])
        for layer in [3, 2] {
            let word = packed(3,layer,6,1,0)
            var s = try stream(word, count: 2)
            for (ext,score): (String?,Int) in [(nil,75),("mp2",100),("mp1",100)] {
                XCTAssertEqual(MP3Demuxer.probe(s, fileExtension: ext), score)
                XCTAssertEqual(MP3Demuxer.probe(s.prefix(4), fileExtension: ext), score)
            }
            XCTAssertEqual(MP3Demuxer.probe(tag + s), 100)
            s[s.count / 2] = 0
            XCTAssertEqual(MP3Demuxer.probe(s, fileExtension: "mp2"), 0)
        }
        let h = Data(bytes(normal))
        XCTAssertEqual(MP3Demuxer.probe(h), 75)
        XCTAssertEqual(MP3Demuxer.probe(h, fileExtension: "mp3"), 100)
        XCTAssertEqual(MP3Demuxer.probe(tag + h), 100)
        XCTAssertEqual(MP3Demuxer.probe(Data(count: 10)), 0)
    }
}

extension DemuxTests {
    private func carrier(id: String = "Xing", flags: UInt32 = 15, mono: Bool = false,
                         frames: UInt32 = 4, totalBytes: UInt32 = 1668, quality: UInt32 = 0,
                         delay: Int? = nil, padding: Int = 0) throws -> Data {
        var frame = try stream(mono ? normal | 0xc0 : normal, count: 1)
        let offset = mono ? 21 : 36
        var payload = Array(id.utf8) + bytes(flags)
        if flags & 1 != 0 { payload += bytes(frames) }
        if flags & 2 != 0 { payload += bytes(totalBytes) }
        if flags & 4 != 0 { payload += (0..<100).map { UInt8($0 * 255 / 99) } }
        if flags & 8 != 0 { payload += bytes(quality) }
        if let delay {
            var ext = Array(repeating: UInt8(0), count: 36)
            ext[0..<9] = ArraySlice("LAME3.100".utf8)
            ext[9] = 0x10
            ext[10] = 196
            ext[11..<15] = ArraySlice(bytes(0x3f800000))
            ext[20] = 128
            ext[21] = UInt8(delay >> 4)
            ext[22] = UInt8((delay & 15) << 4 | padding >> 8)
            ext[23] = UInt8(truncatingIfNeeded: padding)
            payload += ext
        }
        frame.replaceSubrange(offset..<(offset + payload.count), with: payload)
        return frame
    }

    // upstream-test: src/demuxer.rs::parses_xing_frame_with_all_four_flags
    // upstream-test: src/demuxer.rs::parses_info_frame_distinct_from_xing
    // upstream-test: src/demuxer.rs::xing_offset_respects_mono_side_info_length
    // upstream-test: src/demuxer.rs::parses_returns_none_on_missing_magic
    func testXingFields() throws {
        let all = try MP3Demuxer(data: carrier(frames: 100, totalBytes: 50000, quality: 75))
        let tag = try XCTUnwrap(all.xing)
        XCTAssertTrue(all.isVBR)
        XCTAssertEqual(tag.id, .xing)
        XCTAssertEqual(tag.flags, 15)
        XCTAssertEqual(tag.frames, 100)
        XCTAssertEqual(tag.bytes, 50000)
        XCTAssertEqual(tag.toc?.first, 0)
        XCTAssertEqual(tag.toc?.last, 255)
        XCTAssertEqual(tag.quality, 75)
        let info = try XCTUnwrap(MP3Demuxer(data: carrier(id: "Info", flags: 1, frames: 7)).xing)
        XCTAssertEqual(info.id, .info)
        XCTAssertEqual(info.frames, 7)
        XCTAssertNil(info.bytes)
        XCTAssertNil(info.toc)
        XCTAssertNil(info.quality)
        let mono = try XCTUnwrap(MP3Demuxer(data: carrier(flags: 0, mono: true)).xing)
        XCTAssertEqual(mono.id, .xing)
        XCTAssertEqual(mono.flags, 0)
        XCTAssertNil(mono.frames)
        XCTAssertNil(try MP3Demuxer(data: stream(normal, count: 1)).xing)
    }

    // upstream-test: src/demuxer.rs::lame_magic_offset_matches_staged_doc_table
    func testLAMEOffset() throws {
        for (raw,flags,expected): (UInt32,UInt32,Int) in [
            (normal,15,156),(normal|0xc0,15,141),(0xfff38000,15,141),(0xfff380c0,15,133),
            (normal,7,152),(normal,14,152),(normal,1,48),
        ] {
            let h = try MP3FrameHeader(rawValue: raw)
            XCTAssertEqual(4 + h.sideInfoLength + XingTag(id: .xing, flags: flags).encodedLength, expected)
        }
    }

    // upstream-test: src/demuxer.rs::lame_tag_parsed_via_open_with_full_xing_flags
    // upstream-test: src/demuxer.rs::trimmed_duration_subtracts_gapless_field
    // upstream-test: src/demuxer.rs::trimmed_duration_equals_gross_without_lame_tag
    // upstream-test: src/demuxer.rs::trimmed_duration_equals_gross_for_zero_delay_padding
    func testGaplessDurations() throws {
        let audio = try stream(normal, count: 4)
        let d = try MP3Demuxer(data: carrier(delay: 1729, padding: 722) + audio)
        let tag = try XCTUnwrap(d.lame)
        XCTAssertEqual(tag.encoderDelay, 1729)
        XCTAssertEqual(tag.zeroPadding, 722)
        XCTAssertEqual(String(decoding: tag.encoderVersion, as: UTF8.self), "LAME3.100")
        XCTAssertEqual(d.encoderDelaySamples, 1729)
        XCTAssertEqual(d.zeroPaddingSamples, 722)
        XCTAssertEqual(d.durationSamples, 4608)
        XCTAssertEqual(d.trimmedDurationSamples, 2157)
        XCTAssertEqual(d.durationMicroseconds, 2157 * 1000000 / 44100)
        let bare = try MP3Demuxer(data: stream(normal, count: 6))
        XCTAssertNil(bare.xing)
        XCTAssertNil(bare.lame)
        XCTAssertEqual(bare.trimmedDurationSamples, bare.durationSamples)
        let zero = try MP3Demuxer(data: carrier(delay: 0) + audio)
        XCTAssertEqual(zero.lame?.hasGaplessTrim, false)
        XCTAssertEqual(zero.trimmedDurationSamples, zero.durationSamples)
    }

    // upstream-test: src/demuxer.rs::doc_worked_example_propagates_through_demuxer
    // upstream-test: src/demuxer.rs::no_encoder_string_yields_no_lame_tag
    func testGaplessWorkedExample() throws {
        var frame = try carrier(frames: 1, totalBytes: 417)
        let audio = try stream(normal, count: 1)
        let bare = try MP3Demuxer(data: frame + audio)
        XCTAssertNotNil(bare.xing)
        XCTAssertNil(bare.lame)
        XCTAssertEqual(bare.trimmedDurationSamples, bare.durationSamples)
        frame.replaceSubrange(156..<160, with: "LAME".utf8)
        frame.replaceSubrange(177..<180, with: [0x6c,0x12,0xd2])
        let tag = try XCTUnwrap(MP3Demuxer(data: frame + audio).lame)
        XCTAssertEqual(tag.encoderDelay, 1729)
        XCTAssertEqual(tag.zeroPadding, 722)
    }
}
