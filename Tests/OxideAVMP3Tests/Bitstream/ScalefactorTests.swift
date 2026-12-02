import XCTest
@testable import OxideAVMP3

private let noReuse = [false, false, false, false]

/// Each entry contains one transmitted field and its bit width. The bit budget
/// for each granule is taken from the fixture, independent of the decoder.
private func scaleFrame(_ compress: Int, lsf: Bool = false, short: Bool = false, mixed: Bool = false,
                        scfsi: [Bool] = noReuse, fields: [[(Int, Int)]]) throws -> FrameScaleFactors {
    let header = try MP3FrameHeader(rawValue: lsf ? 0xfff390c4 : 0xfffb90c4)
    var side = SideInfo(channels: 1, granuleCount: lsf ? 1 : 2)
    side.scfsi[0] = scfsi
    var data = MainDataWriter()
    for (gr, entries) in fields.enumerated() {
        let start = data.bitPosition
        for (value, width) in entries { data.write(value, width) }
        side.granules[gr][0] = GranuleChannel(part23Length: data.bitPosition - start, scalefacCompress: compress,
                                              windowSwitchingFlag: short, blockType: short ? .short : .long,
                                              mixedBlockFlag: mixed)
    }
    return try decodeScalefactors(header, side, data.finish())
}

private func checkParams(_ compress: Int, _ block: BlockType, mixed: Bool = false, intensity: Bool = false,
                         widths: [Int], counts: [Int], preflag: Bool = false, intensityScale: Bool = false,
                         file: StaticString = #filePath, line: UInt = #line) {
    let params = lsfScaleParams(compress, block, mixed, intensity)
    XCTAssertEqual(params.slen, widths, file: file, line: line)
    XCTAssertEqual(params.nrOfSfb, counts, file: file, line: line)
    XCTAssertEqual(params.preflag, preflag, file: file, line: line)
    XCTAssertEqual(params.intensityScale, intensityScale, file: file, line: line)
}

final class ScalefactorTests: XCTestCase {
    // upstream-test: src/scalefactors.rs::reservoir_self_contained_frame
    func testReservoirSelfContainedFrame() throws {
        var reservoir = Reservoir()
        let frame: [UInt8] = [1,2,3,4]
        XCTAssertEqual(try reservoir.assemble(0, frame), frame)
        XCTAssertEqual(reservoir.count, 4)
    }

    // upstream-test: src/scalefactors.rs::reservoir_back_reference
    func testReservoirBackReference() throws {
        var reservoir = Reservoir()
        _ = try reservoir.assemble(0, [10,11,12,13,14])
        XCTAssertEqual(try reservoir.assemble(3, [20,21]), [12,13,14,20,21])
    }

    // upstream-test: src/scalefactors.rs::reservoir_underflow
    func testReservoirUnderflow() throws {
        var reservoir = Reservoir()
        _ = try reservoir.assemble(0, [1,2])
        XCTAssertThrowsError(try reservoir.assemble(5, [3])) { XCTAssertEqual($0 as? ScaleFactorError, .reservoirUnderflow) }
        XCTAssertEqual(reservoir.count, 3)
    }

    // upstream-test: src/scalefactors.rs::reservoir_trims_to_window
    func testReservoirTrimsToWindow() throws {
        var reservoir = Reservoir()
        for _ in 0..<10 { _ = try reservoir.assemble(0, Array(repeating: 0, count: 100)) }
        XCTAssertEqual(reservoir.count, 512)
    }

    // upstream-test: src/scalefactors.rs::reader_msb_first
    func testReaderMsbFirst() throws {
        var r = MainDataReader([0b1011_0010, 0b1100_0000])
        XCTAssertEqual(r.read(1), 1)
        XCTAssertEqual(r.read(3), 0b011)
        XCTAssertEqual(r.read(4), 0b0010)
        XCTAssertEqual(r.read(2), 0b11)
        XCTAssertTrue(!r.exhausted)
    }

    // upstream-test: src/scalefactors.rs::reader_exhaustion
    func testReaderExhaustion() throws {
        var r = MainDataReader([0xFF])
        XCTAssertEqual(r.read(8), 0xFF)
        XCTAssertTrue(!r.exhausted)
        _ = r.read(1)
        XCTAssertTrue(r.exhausted)
    }

    // upstream-test: src/scalefactors.rs::mpeg1_slen_table_matches_spec
    func testMpeg1SlenTableMatchesSpec() throws {
        for (index, first, second) in [(0,0,0), (4,3,0), (5,1,1), (13,3,3), (14,4,2), (15,4,3)] {
            XCTAssertEqual(mpeg1Slen[index].0, first)
            XCTAssertEqual(mpeg1Slen[index].1, second)
        }
    }

    // upstream-test: src/scalefactors.rs::mpeg1_long_no_scfsi_reads_both_granules
    func testMpeg1LongNoScfsiReadsBothGranules() throws {
        let values = (0..<21).map { $0 % 2 }
        let fields = values.map { ($0, 1) }
        let frame = try scaleFrame(5, fields: [fields, fields])
        XCTAssertEqual(frame.granuleCount, 2)
        XCTAssertEqual(frame.channels, 1)
        for gr in 0..<2 { XCTAssertEqual(frame.granules[gr][0].long, values) }
    }

    // upstream-test: src/scalefactors.rs::mpeg1_long_scfsi_reuse_granule1
    func testMpeg1LongScfsiReuseGranule1() throws {
        let frame = try scaleFrame(5, scfsi: [true,false,true,false], fields: [
            Array(repeating: (1,1), count: 21), Array(repeating: (0,1), count: 10)])
        XCTAssertEqual(frame.granules[0][0].long, Array(repeating: 1, count: 21))
        XCTAssertEqual(frame.granules[1][0].long, (0..<21).map { $0 < 6 || (11..<16).contains($0) ? 1 : 0 })
    }

    // upstream-test: src/scalefactors.rs::mpeg1_long_slen_widths_distinguish_band_groups
    func testMpeg1LongSlenWidthsDistinguishBandGroups() throws {
        let fields = Array(repeating: (1,1), count: 11) + Array(repeating: (5,3), count: 10)
        let frame = try scaleFrame(7, fields: [fields, fields])
        for gr in 0..<2 { XCTAssertEqual(frame.granules[gr][0].long, fields.map { $0.0 }) }
    }

    // upstream-test: src/scalefactors.rs::mpeg1_short_block_no_mixed
    func testMpeg1ShortBlockNoMixed() throws {
        let fields = (0..<36).map { $0 < 18 ? ($0 % 3 & 1, 1) : ($0 % 3 + 2, 3) }
        let frame = try scaleFrame(7, short: true, fields: [fields, fields])
        for gr in 0..<2 {
            let sf = frame.granules[gr][0]
            XCTAssertEqual(sf.long, Array(repeating: 0, count: 21))
            XCTAssertFalse(sf.preflag)
            for band in 0..<12 { XCTAssertEqual(sf.short[band], band < 6 ? [0,1,0] : [2,3,4]) }
        }
    }

    // upstream-test: src/scalefactors.rs::mpeg1_short_block_mixed
    func testMpeg1ShortBlockMixed() throws {
        let fields = Array(repeating: (1,1), count: 8) + (3..<12).flatMap { band in (0..<3).map { ((band + $0) & 1, 1) } }
        let frame = try scaleFrame(5, short: true, mixed: true, fields: [fields, fields])
        for gr in 0..<2 {
            let sf = frame.granules[gr][0]
            XCTAssertEqual(sf.long, (0..<21).map { $0 < 8 ? 1 : 0 })
            for band in 0..<12 {
                XCTAssertEqual(sf.short[band], (0..<3).map { band < 3 ? 0 : (band + $0) & 1 })
            }
        }
    }

    // upstream-test: src/scalefactors.rs::lsf_params_range0_long
    func testLsfParamsRange0Long() throws {
        checkParams(0, .long, widths: [0,0,0,0], counts: [6,5,5,5])
        checkParams(69, .long, widths: [0,4,1,1], counts: [6,5,5,5])
    }

    // upstream-test: src/scalefactors.rs::lsf_params_range0_short_rows
    func testLsfParamsRange0ShortRows() throws {
        checkParams(0, .short, widths: [0,0,0,0], counts: [9,9,9,9])
        checkParams(0, .short, mixed: true, widths: [0,0,0,0], counts: [6,9,9,9])
    }

    // upstream-test: src/scalefactors.rs::lsf_params_range1
    func testLsfParamsRange1() throws {
        checkParams(400, .long, widths: [0,0,0,0], counts: [6,5,7,3])
        checkParams(499, .long, widths: [4,4,3,0], counts: [6,5,7,3])
    }

    // upstream-test: src/scalefactors.rs::lsf_params_range2_sets_preflag
    func testLsfParamsRange2SetsPreflag() throws {
        checkParams(500, .long, widths: [0,0,0,0], counts: [11,10,0,0], preflag: true)
        checkParams(500, .short, widths: [0,0,0,0], counts: [18,18,0,0], preflag: true)
        checkParams(500, .short, mixed: true, widths: [0,0,0,0], counts: [15,18,0,0], preflag: true)
        checkParams(511, .long, widths: [3,2,0,0], counts: [11,10,0,0], preflag: true)
    }

    // upstream-test: src/scalefactors.rs::lsf_params_intensity_right_channel
    func testLsfParamsIntensityRightChannel() throws {
        checkParams(361, .long, intensity: true, widths: [0,0,0,0], counts: [6,6,6,3], intensityScale: true)
        checkParams(0, .long, intensity: true, widths: [0,0,0,0], counts: [7,7,7,0])
        checkParams(489, .long, intensity: true, widths: [0,0,0,0], counts: [8,8,5,0], intensityScale: true)
    }

    // upstream-test: src/scalefactors.rs::lsf_long_reads_four_partitions
    func testLsfLongReadsFourPartitions() throws {
        let fields = Array(repeating: (1,1), count: 6) + Array(repeating: (0,1), count: 5)
                   + Array(repeating: (5,3), count: 5) + Array(repeating: (3,2), count: 5)
        let frame = try scaleFrame(110, lsf: true, fields: [fields])
        XCTAssertEqual(frame.granuleCount, 1)
        XCTAssertEqual(frame.granules[0][0].long, fields.map { $0.0 })
        XCTAssertFalse(frame.granules[0][0].preflag)
    }

    // upstream-test: src/scalefactors.rs::lsf_long_preflag_range
    func testLsfLongPreflagRange() throws {
        let fields = Array(repeating: (7,3), count: 11) + Array(repeating: (2,2), count: 10)
        let frame = try scaleFrame(511, lsf: true, fields: [fields])
        XCTAssertTrue(frame.granules[0][0].preflag)
        XCTAssertEqual(frame.granules[0][0].long, fields.map { $0.0 })
    }

    // upstream-test: src/scalefactors.rs::lsf_intensity_right_channel_decode
    func testLsfIntensityRightChannelDecode() throws {
        let header = try MP3FrameHeader(rawValue: 0xfff39054)
        var side = SideInfo(channels: 2, granuleCount: 1)
        for compress in [0, 361] {
            side.granules[0][1].scalefacCompress = compress
            let frame = try decodeScalefactors(header, side, [0,0,0,0])
            XCTAssertEqual(frame.channels, 2)
            for ch in 0..<2 {
                XCTAssertEqual(frame.granules[0][ch].long, Array(repeating: 0, count: 21))
                XCTAssertEqual(frame.granules[0][ch].intensityScale, ch == 1 && compress == 361)
            }
        }
    }

    // upstream-test: src/scalefactors.rs::lsf_short_pure_block
    func testLsfShortPureBlock() throws {
        let fields = [(1,1), (0,1), (5,3), (3,2)].flatMap { Array(repeating: $0, count: 9) }
        let frame = try scaleFrame(110, lsf: true, short: true, fields: [fields])
        XCTAssertEqual(frame.granules[0][0].long, Array(repeating: 0, count: 21))
        XCTAssertEqual(frame.granules[0][0].short.flatMap { $0 }, fields.map { $0.0 })
    }

    // upstream-test: src/scalefactors.rs::out_of_data_error
    func testOutOfDataError() throws {
        let header = try MP3FrameHeader(rawValue: 0xfffb90c4)
        var side = SideInfo(channels: 1, granuleCount: 2)
        for gr in 0..<2 { side.granules[gr][0] = GranuleChannel(part23Length: 63, scalefacCompress: 13) }
        XCTAssertThrowsError(try decodeScalefactors(header, side, [0xff])) { XCTAssertEqual($0 as? ScaleFactorError, .outOfData) }
    }

    // upstream-test: src/scalefactors.rs::lsf_part2_length_matches_formula
    func testLsfPart2LengthMatchesFormula() throws {
        let params = lsfScaleParams(110, .long, false, false)
        let expected = zip(params.slen, params.nrOfSfb).map(*).reduce(0, +)
        XCTAssertEqual(expected, 36)
        var reader = MainDataReader(Array(repeating: 0xff, count: 5))
        _ = readLSFScalefactors(&reader, GranuleChannel(scalefacCompress: 110), false)
        XCTAssertEqual(reader.bitPosition, expected)
    }

    // upstream-test: src/scalefactors.rs::mpeg1_part2_length_matches_formula
    func testMpeg1Part2LengthMatchesFormula() throws {
        var reader = MainDataReader(Array(repeating: 0xff, count: 6))
        _ = readMPEG1Scalefactors(&reader, GranuleChannel(scalefacCompress: 7), noReuse, 0, nil)
        XCTAssertEqual(reader.bitPosition, 11 * 1 + 10 * 3)
    }

}
