import XCTest
@testable import OxideAVMP3

final class FrameWriterTests: XCTestCase {
    private func header(_ sr: Int = 44100, _ br: Int = 128, _ mode: ChannelMode = .stereo) throws -> MP3FrameHeader {
        try makeSilentHeader(sampleRate: sr, bitrateKbps: br, mode: mode)
    }

    // upstream-test: src/encoder.rs::header_writer_is_parse_inverse_mpeg1
    func test_header_writer_is_parse_inverse_mpeg1() throws {
        let h = try header()
        XCTAssertEqual(try MP3FrameHeader.parse(writeHeader(h)),h)
    }

    // upstream-test: src/encoder.rs::header_writer_is_parse_inverse_lsf
    func test_header_writer_is_parse_inverse_lsf() throws {
        let h = try header(22050,64,.mono)
        XCTAssertEqual(try MP3FrameHeader.parse(writeHeader(h)),h)
        XCTAssertEqual(h.version,.mpeg2)
    }

    // upstream-test: src/encoder.rs::header_writer_is_parse_inverse_mpeg25
    func test_header_writer_is_parse_inverse_mpeg25() throws {
        let h = try header(11025,32,.mono)
        let bytes = writeHeader(h)
        XCTAssertEqual(bytes[0],255)
        XCTAssertEqual(bytes[1] & 0xf0,0xe0)
        let parsed = try MP3FrameHeader.parse(bytes)
        XCTAssertEqual(parsed,h)
        XCTAssertEqual(parsed.version,.mpeg25)
        XCTAssertEqual(parsed.sampleRate,11025)
        XCTAssertEqual(parsed.bitrateKbps,32)
        XCTAssertEqual(parsed.samplesPerFrame,576)
        XCTAssertEqual(parsed.frameLength,208)
    }

    // upstream-test: src/encoder.rs::header_writer_mpeg25_all_three_sample_rates
    func test_header_writer_mpeg25_all_three_sample_rates() throws {
        for (i,rate) in [11025,12000,8000].enumerated() {
            let parsed = try MP3FrameHeader.parse(writeHeader(header(rate,32,.mono)))
            XCTAssertEqual(parsed.samplingFrequencyIndex,i)
            XCTAssertEqual(parsed.sampleRate,rate)
            XCTAssertEqual(parsed.version,.mpeg25)
        }
    }

    // upstream-test: src/encoder.rs::header_writer_preserves_all_fields
    func test_header_writer_preserves_all_fields() throws {
        let h = try MP3FrameHeader(rawValue: 0xFFFA577B)
        XCTAssertEqual(try MP3FrameHeader.parse(writeHeader(h)),h)
    }

    // upstream-test: src/encoder.rs::header_writer_protection_bit_sense
    func test_header_writer_protection_bit_sense() throws {
        let h = try header()
        let protected = try MP3FrameHeader(rawValue: h.rawValue & ~0x10000)
        XCTAssertEqual(writeHeader(protected)[1] & 1,0)
        XCTAssertEqual(writeHeader(h)[1] & 1,1)
    }

    private func silentSideRoundTrip(_ h: MP3FrameHeader, bytes count: Int) throws {
        let side = silentSideInfo(h)
        let bytes = try writeSideInfo(side,version: h.version,channels: h.channels)
        XCTAssertEqual(bytes.count,count)
        XCTAssertEqual(try parseSideInfo(h,bytes),side)
    }

    // upstream-test: src/encoder.rs::side_info_writer_is_parse_inverse_mpeg1_stereo
    func test_side_info_writer_is_parse_inverse_mpeg1_stereo() throws { try silentSideRoundTrip(header(),bytes: 32) }
    // upstream-test: src/encoder.rs::side_info_writer_is_parse_inverse_mpeg1_mono
    func test_side_info_writer_is_parse_inverse_mpeg1_mono() throws { try silentSideRoundTrip(header(44100,128,.mono),bytes: 17) }
    // upstream-test: src/encoder.rs::side_info_writer_is_parse_inverse_lsf_stereo
    func test_side_info_writer_is_parse_inverse_lsf_stereo() throws { try silentSideRoundTrip(header(22050,64),bytes: 17) }
    // upstream-test: src/encoder.rs::side_info_writer_is_parse_inverse_lsf_mono
    func test_side_info_writer_is_parse_inverse_lsf_mono() throws { try silentSideRoundTrip(header(22050,64,.mono),bytes: 9) }

    // upstream-test: src/encoder.rs::side_info_writer_roundtrips_nonzero_fields
    func test_side_info_writer_roundtrips_nonzero_fields() throws {
        let h = try header(48000,192)
        var si = silentSideInfo(h)
        si.mainDataBegin = 257
        si.privateBits = 5
        si.scfsi = [[true,false,true,false],[false,true,false,true]]
        si.granules[0][0] = GranuleChannel(part23Length: 1234,bigValues: 200,globalGain: 210,scalefacCompress: 9,
            tableSelect: [10,5,16],region0Count: 7,region1Count: 3,preflag: true,scalefacScale: true,count1tableSelect: true)
        si.granules[1][1] = GranuleChannel(part23Length: 500,bigValues: 50,globalGain: 180,scalefacCompress: 4,
            windowSwitchingFlag: true,blockType: .short,tableSelect: [12,7,0],subblockGain: [1,2,3],region0Count: 8,
            region1Count: 63,count1tableSelect: true)
        XCTAssertEqual(try parseSideInfo(h,writeSideInfo(si,version: h.version,channels: h.channels)),si)
    }

    // upstream-test: src/encoder.rs::silent_frame_length_matches_header
    func test_silent_frame_length_matches_header() throws {
        let h = try header()
        let f = try encodeSilentFrame(h)
        XCTAssertEqual(f.count,h.frameLength)
        XCTAssertEqual(f.count,417)
    }

    // upstream-test: src/encoder.rs::silent_frame_roundtrips_through_parsers
    func test_silent_frame_roundtrips_through_parsers() throws {
        for (br,sr,mode): (Int,Int,ChannelMode) in [(128,44100,.stereo),(320,48000,.stereo),(32,32000,.mono),
                                                    (64,22050,.mono),(160,24000,.stereo)] {
            let frame = try encodeSilentFrame(header(sr,br,mode))
            let h = try MP3FrameHeader.parse(frame)
            XCTAssertEqual(h.bitrateKbps,br)
            XCTAssertEqual(h.sampleRate,sr)
            XCTAssertFalse(h.crcProtected)
            let side = try parseSideInfo(h,Array(frame.dropFirst(4)))
            XCTAssertEqual(side.mainDataBegin,0)
            for row in side.granules {
                for gc in row.prefix(side.channels) {
                    XCTAssertEqual(gc.part23Length,0)
                    XCTAssertEqual(gc.bigValues,0)
                }
            }
        }
    }

    // upstream-test: src/encoder.rs::silent_frame_walker_finds_one_frame
    func test_silent_frame_walker_finds_one_frame() throws {
        let frame = try encodeSilentFrame(header())
        let parsed = Array(MP3FrameWalker(frame))
        XCTAssertEqual(parsed.count,1)
        XCTAssertEqual(parsed.first?.data.count,frame.count)
    }

    // upstream-test: src/encoder.rs::encode_rejects_free_format
    func test_encode_rejects_free_format() throws {
        let h = try MP3FrameHeader(rawValue: header().rawValue & ~0xf000)
        XCTAssertThrowsError(try encodeSilentFrame(h)) { XCTAssertEqual($0 as? MP3FrameEncodingError,.freeFormat) }
    }

    // upstream-test: src/encoder.rs::encode_rejects_non_layer3
    func test_encode_rejects_non_layer3() throws {
        let h = try MP3FrameHeader(rawValue: 0xfffd9000)
        XCTAssertThrowsError(try encodeSilentFrame(h)) { XCTAssertEqual($0 as? MP3FrameEncodingError,.notLayerIII) }
    }

    // upstream-test: src/encoder.rs::make_silent_header_rejects_bad_bitrate
    func test_make_silent_header_rejects_bad_bitrate() {
        XCTAssertThrowsError(try header(44100,130)) { XCTAssertEqual($0 as? MP3FrameEncodingError,.freeFormat) }
    }

    // upstream-test: src/encoder.rs::make_silent_header_rejects_bad_sample_rate
    func test_make_silent_header_rejects_bad_sample_rate() {
        XCTAssertThrowsError(try header(7350)) { XCTAssertEqual($0 as? MP3FrameEncodingError,.freeFormat) }
    }

    // upstream-test: src/encoder.rs::make_silent_header_accepts_mpeg25_rates
    func test_make_silent_header_accepts_mpeg25_rates() throws {
        for rate in [8000,11025,12000] {
            let h = try header(rate,32,.mono)
            XCTAssertEqual(h.version,.mpeg25)
            XCTAssertEqual(h.sampleRate,rate)
        }
    }

    // upstream-test: src/encoder.rs::make_silent_header_infers_version
    func test_make_silent_header_infers_version() throws {
        XCTAssertEqual(try header().version,.mpeg1)
        XCTAssertEqual(try header(16000,64).version,.mpeg2)
    }

    // upstream-test: src/encoder.rs::lsf_silent_frame_has_one_granule
    func test_lsf_silent_frame_has_one_granule() throws {
        let side = silentSideInfo(try header(22050,64))
        XCTAssertEqual(side.granuleCount,1)
        XCTAssertTrue(side.lsf)
    }
}
