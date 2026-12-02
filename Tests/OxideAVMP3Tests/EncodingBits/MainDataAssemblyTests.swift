import Foundation
import XCTest

@testable import OxideAVMP3

final class MainDataAssemblyTests: XCTestCase {

    private struct Fixture {
        let header: MP3FrameHeader, side: SideInfo, factors: [[ScaleFactors]], data: [[GranuleChannelData]],
            bytes: [UInt8]
        func check(_ bytes: [UInt8]) throws {
            var reader = MainDataReader(bytes)
            for gr in 0..<side.granuleCount {
                for ch in 0..<side.channels {
                    let gc = side.granules[gr][ch]
                    let start = reader.bitPosition
                    let sf =
                        header.version == .mpeg1
                        ? readMPEG1Scalefactors(&reader, gc, side.scfsi[ch], gr, nil)
                        : readLSFScalefactors(&reader, gc, false)
                    XCTAssertEqual(sf, factors[gr][ch])
                    let part3 = gc.part23Length - (reader.bitPosition - start)
                    XCTAssertEqual(
                        try decodeHuffman(&reader, gc, part3, header.sampleRate, header.version),
                        data[gr][ch].lines)
                    XCTAssertEqual(reader.bitPosition - start, gc.part23Length)
                }
            }
            XCTAssertEqual((reader.bitPosition + 7) / 8, bytes.count)
        }
    }
    private func fixture(_ channels: Int, _ granules: Int, pairs: Int = 2, lsf: Bool = false, short: Bool = false)
        throws -> Fixture
    {
        let header = try MP3FrameHeader(rawValue: (lsf ? 0xfff3_8400 : 0xfffb_9000) | (channels == 1 ? 0xc0 : 0))
        var side = SideInfo(channels: channels, granuleCount: granules)
        var factors = Array(repeating: [ScaleFactors(), ScaleFactors()], count: 2)
        var data = Array(repeating: [GranuleChannelData(), GranuleChannelData()], count: 2)
        for gr in 0..<granules {
            for ch in 0..<channels {
                var gc = quantizationTemplate(windows: short ? [0, 0, 0] : nil)
                gc.bigValues = pairs
                gc.tableSelect = [1, 1, 1]
                gc.scalefacCompress = lsf ? 200 : short ? 5 : 13
                var sf = ScaleFactors()
                if short {
                    sf.short = (0..<12).map { b in (0..<3).map { (b + $0) % 2 } }
                } else if lsf {
                    let params = lsfScaleParams(200, .long, false, false)
                    var i = 0
                    for p in 0..<4 {
                        for _ in 0..<params.nrOfSfb[p] {
                            sf.long[i] = i % (1 << params.slen[p])
                            i += 1
                        }
                    }
                } else {
                    sf.long = (0..<21).map { ($0 + gr * 2 + ch) % 8 }
                }
                side.granules[gr][ch] = gc
                factors[gr][ch] = sf
                data[gr][ch].bigPairs = pairs
                data[gr][ch].count1Quads = pairs == 0 ? 0 : 1
                let tail = pairs == 0 ? [] : [1, -1, 0, 1]
                data[gr][ch].lines = paddedLines((0..<pairs * 2).map { ($0 + gr + ch) % 3 - 1 } + tail)
            }
        }
        let assembled = try assembleMainData(header, &side, factors, data)
        XCTAssertEqual(assembled.totalBits, assembled.part23Lengths.joined().reduce(0, +))
        XCTAssertEqual(side.mainDataBegin, 0)
        return .init(header: header, side: side, factors: factors, data: data, bytes: assembled.bytes)
    }
    private func frame(_ data: [UInt8], _ slot: Int, _ lsf: Bool = false) -> ReservoirFrame {
        .init(mainData: data, slotBytes: slot, lsf: lsf)
    }
    private func reconstruct(_ frames: [ReservoirFrame]) throws -> [[UInt8]] {
        var sides = Array(repeating: SideInfo(channels: 1, granuleCount: 2), count: frames.count)
        let scheduled = try scheduleReservoir(frames, sideInfos: &sides)
        let stream = scheduled.flatMap(\.slot)
        var offset = 0
        return frames.indices.map { i in
            let start = offset - sides[i].mainDataBegin
            offset += frames[i].slotBytes
            return Array(stream[start..<start + frames[i].mainData.count])
        }
    }

    // upstream-test: src/main_data_tests.rs::mpeg1_long_single_granule_two_channels_roundtrip
    func test_mpeg1_long_single_granule_two_channels_roundtrip() throws {
        let f = try fixture(2, 1)
        try f.check(f.bytes)
    }

    // upstream-test: src/main_data_tests.rs::mpeg1_two_granules_mono_roundtrip
    func test_mpeg1_two_granules_mono_roundtrip() throws {
        let f = try fixture(1, 2)
        try f.check(f.bytes)
    }

    // upstream-test: src/main_data_tests.rs::first_granule_part2_matches_decode_scalefactors
    func test_first_granule_part2_matches_decode_scalefactors() throws {
        let f = try fixture(1, 1, pairs: 0)
        let sf = try decodeScalefactors(f.header, f.side, f.bytes)
        XCTAssertEqual(sf.granules[0][0].long, f.factors[0][0].long)
    }

    // upstream-test: src/main_data_tests.rs::lsf_long_single_granule_roundtrip
    func test_lsf_long_single_granule_roundtrip() throws {
        let f = try fixture(1, 1, lsf: true)
        try f.check(f.bytes)
    }

    // upstream-test: src/main_data_tests.rs::schedule_single_quiet_frame_self_contained
    func test_schedule_single_quiet_frame_self_contained() throws {
        let f = frame(Array(1...10), 20)
        let s = try scheduleReservoir([f])
        XCTAssertEqual(s, [ScheduledFrame(slot: f.mainData + Array(repeating: 0, count: 10), mainDataBegin: 0)])
    }

    // upstream-test: src/main_data_tests.rs::schedule_three_frame_busy_middle_via_prior_quiet
    func test_schedule_three_frame_busy_middle_via_prior_quiet() throws {
        let frames = [frame(Array(1...10), 30), frame(Array(100...149), 30), frame(Array(200...209), 30)]
        let bytes = try reconstruct(frames)
        XCTAssertEqual(bytes, frames.map(\.mainData))
    }

    // upstream-test: src/main_data_tests.rs::reservoir_scheduler_builder_matches_one_shot
    func test_reservoir_scheduler_builder_matches_one_shot() throws {
        let frames = [frame(Array(1...10), 30), frame(Array(100...149), 30), frame(Array(200...209), 30)]
        var builder = ReservoirScheduler()
        var sides = Array(repeating: SideInfo(channels: 1, granuleCount: 2), count: 3)
        for f in frames { builder.push(f) }
        XCTAssertEqual(try builder.finish(sideInfos: &sides), try scheduleReservoir(frames))
        XCTAssertEqual(sides.map(\.mainDataBegin), [0, 20, 0])
    }

    // upstream-test: src/main_data_tests.rs::schedule_busy_frame_with_no_prior_reservoir_underflows
    func test_schedule_busy_frame_with_no_prior_reservoir_underflows() throws {
        XCTAssertThrowsError(try scheduleReservoir([frame(Array(repeating: 0xaa, count: 700), 100)])) {
            XCTAssertEqual(
                $0 as? ReservoirError,
                .slotUnderflow(frame: 0, mainDataLength: 700, slotBytes: 100, priorReservoir: 0))
        }
    }

    // upstream-test: src/main_data_tests.rs::schedule_reservoir_cap_mpeg1_511
    func test_schedule_reservoir_cap_mpeg1_511() throws {
        let frames = [frame([], 600, false), frame([1, 2, 3, 4, 5], 30, false)]
        XCTAssertThrowsError(try scheduleReservoir(frames)) {
            XCTAssertEqual($0 as? ReservoirError, .reservoirOverflow(frame: 1, attempted: 600, cap: 511))
        }
    }

    // upstream-test: src/main_data_tests.rs::schedule_reservoir_cap_lsf_255
    func test_schedule_reservoir_cap_lsf_255() throws {
        let frames = [frame([], 300, true), frame([1, 2, 3, 4, 5], 30, true)]
        XCTAssertThrowsError(try scheduleReservoir(frames)) {
            XCTAssertEqual($0 as? ReservoirError, .reservoirOverflow(frame: 1, attempted: 300, cap: 255))
        }
    }

    // upstream-test: src/main_data_tests.rs::reservoir_cap_constants_match_spec_bit_widths
    func test_reservoir_cap_constants_match_spec_bit_widths() throws {
        XCTAssertEqual(mpeg1ReservoirCapacity, 511)
        XCTAssertEqual(lsfReservoirCapacity, 255)
    }

    // upstream-test: src/main_data_tests.rs::three_frame_pipeline_round_trip_with_real_main_data
    func test_three_frame_pipeline_round_trip_with_real_main_data() throws {
        let fixtures = try [fixture(1, 2, pairs: 1), fixture(1, 2, pairs: 48), fixture(1, 2, pairs: 1)]
        let mid = fixtures[1].bytes.count
        let frames = [
            frame(fixtures[0].bytes, fixtures[0].bytes.count + 10), frame(fixtures[1].bytes, mid - 10),
            frame(fixtures[2].bytes, fixtures[2].bytes.count),
        ]
        let bytes = try reconstruct(frames)
        for (f, data) in zip(fixtures, bytes) { try f.check(data) }
    }

    // upstream-test: src/main_data_tests.rs::mpeg1_short_block_roundtrip
    func test_mpeg1_short_block_roundtrip() throws {
        let f = try fixture(1, 1, short: true)
        try f.check(f.bytes)
    }
}
