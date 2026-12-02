import Foundation
import XCTest

@testable import OxideAVMP3

final class HuffmanEncodingTests: XCTestCase {

    private func roundTrip(
        _ values: [Int], _ pairs: Int, _ tables: [Int], _ quads: Int,
        _ tableB: Bool = false, _ region0: Int = 0, _ region1: Int = 0
    ) throws {
        var gc = GranuleChannel()
        gc.bigValues = pairs
        gc.tableSelect = tables
        gc.count1tableSelect = tableB
        gc.region0Count = region0
        gc.region1Count = region1
        let ends = encoderRegionBoundaries(gc, pairs, 44100, .mpeg1)
        let lines = paddedLines(values)
        let encoded = try encodeHuffman(lines, pairs, ends, tables, quads, tableB)
        var reader = MainDataReader(encoded.bytes)
        XCTAssertEqual(try decodeHuffman(&reader, gc, encoded.bitLength, 44100, .mpeg1), lines)
        XCTAssertEqual(reader.bitPosition, encoded.bitLength)
        XCTAssertEqual(countHuffmanBits(lines, pairs, ends, tables, quads, tableB), reader.bitPosition)
    }

    // upstream-test: src/huffman_tests.rs::count_matches_decoder_consumption_big_and_count1
    func test_count_matches_decoder_consumption_big_and_count1() throws {
        // Table 1 pairs 01|0 and 000|11, then table A quad 000001|1111.
        var reader = MainDataReader([0b01000011, 0b00000111, 0b11000000])
        var gc = GranuleChannel()
        gc.bigValues = 2
        gc.tableSelect = [1, 0, 0]
        let lines = try decodeHuffman(&reader, gc, 18, 44100, .mpeg1)
        XCTAssertEqual(lines, paddedLines([1, 0, -1, -1, -1, -1, -1, -1]))
        XCTAssertEqual(reader.bitPosition, 18)
        XCTAssertEqual(countHuffmanBits(lines, 2, (4, 4), gc.tableSelect, 1, false), reader.bitPosition)
    }

    // upstream-test: src/huffman_tests.rs::count_matches_decoder_consumption_linbits
    func test_count_matches_decoder_consumption_linbits() throws {
        let code = try XCTUnwrap(HuffmanBook.books[16]).entries[15 * 16]
        var writer = MainDataWriter()
        writer.write(code.bits, code.length)
        writer.write(1, 1)  // One escape bit raises the magnitude to 16.
        writer.write(0, 1)
        var reader = MainDataReader(writer.finish())
        var gc = GranuleChannel()
        gc.bigValues = 1
        gc.tableSelect = [16, 0, 0]
        let lines = try decodeHuffman(&reader, gc, code.length + 2, 44100, .mpeg1)
        XCTAssertEqual(lines, paddedLines([16, 0]))
        XCTAssertEqual(reader.bitPosition, code.length + 2)
        XCTAssertEqual(countHuffmanBits(lines, 1, (2, 2), gc.tableSelect, 0, false), reader.bitPosition)
    }

    // upstream-test: src/huffman_tests.rs::encode_roundtrip_big_and_count1
    func test_encode_roundtrip_big_and_count1() throws {
        try roundTrip([1, 0, -1, -1, -1, -1, -1, -1], 2, [1, 0, 0], 1)
    }

    // upstream-test: src/huffman_tests.rs::encode_roundtrip_linbits_escape
    func test_encode_roundtrip_linbits_escape() throws {
        try roundTrip([16, 0], 1, [16, 0, 0], 0)
    }

    // upstream-test: src/huffman_tests.rs::encode_roundtrip_linbits_negative_table24
    func test_encode_roundtrip_linbits_negative_table24() throws {
        try roundTrip([-20, 3], 1, [24, 0, 0], 0)
    }

    // upstream-test: src/huffman_tests.rs::encode_roundtrip_count1_table_b
    func test_encode_roundtrip_count1_table_b() throws {
        try roundTrip([1, -1, 0, 1], 0, [0, 0, 0], 1, true)
    }

    // upstream-test: src/huffman_tests.rs::encode_roundtrip_three_regions
    func test_encode_roundtrip_three_regions() throws {
        let lines =
            Array(repeating: 1, count: 16) + Array(repeating: 2, count: 14) + Array(repeating: 5, count: 10)
        try roundTrip(lines, 20, [1, 2, 7], 0, false, 3, 2)
    }

    // upstream-test: src/huffman_tests.rs::encode_roundtrip_full_pipeline_derived_params
    func test_encode_roundtrip_full_pipeline_derived_params() throws {
        var rng: UInt32 = 0x1234_5678
        let lines = paddedLines(
            (0..<96).map { i in
                Int(encoderRandom(&rng) % (i < 64 ? 13 : 2)) * (encoderRandom(&rng) & 1 == 0 ? 1 : -1)
            })
        let count = try XCTUnwrap(exactBitCountBandAligned(lines, GranuleChannel(), 44100, .mpeg1))
        let split = subdivideBands(44100, .mpeg1, count.split.bigPairs)
        try roundTrip(
            lines, count.split.bigPairs, count.tableSelect, count.split.count1Quads, count.count1tableB,
            split.region0Count, split.region1Count)
    }

    // upstream-test: src/huffman_tests.rs::encode_rejects_uncodable_pair
    func test_encode_rejects_uncodable_pair() throws {
        XCTAssertThrowsError(try encodeHuffman([7, 0], 1, (2, 2), [1, 0, 0], 0, false)) {
            XCTAssertEqual($0 as? HuffmanEncodeError, .pairNotCodable(1))
        }
    }

    // upstream-test: src/huffman_tests.rs::encode_rejects_unused_table
    func test_encode_rejects_unused_table() throws {
        XCTAssertThrowsError(try encodeHuffman([0, 0], 1, (2, 2), [4, 0, 0], 0, false)) {
            XCTAssertEqual($0 as? HuffmanEncodeError, .unusedTable(4))
        }
    }

    // upstream-test: src/huffman_tests.rs::encode_rejects_oversized_big_values
    func test_encode_rejects_oversized_big_values() throws {
        XCTAssertThrowsError(try encodeHuffman(paddedLines([]), 289, (0, 0), [0, 0, 0], 0, false)) {
            XCTAssertEqual($0 as? HuffmanEncodeError, .bigValuesTooLarge)
        }
    }

    // upstream-test: src/huffman_tests.rs::big_table_reach_matches_spec_for_every_selectable_table
    func test_big_table_reach_matches_spec_for_every_selectable_table() throws {
        XCTAssertEqual(
            (0..<32).map(bigTableReach),
            [
                0, 1, 2, 2, 0, 3, 3, 5, 5, 5, 7, 7, 7, 15, 0, 15, 16, 18, 22, 30, 78, 270, 1038, 8206, 30, 46, 78,
                142, 270, 526, 2062, 8206,
            ])
    }

    // upstream-test: src/huffman_tests.rs::chooser_filters_esc_tables_whose_linbits_truncates
    func test_chooser_filters_esc_tables_whose_linbits_truncates() throws {
        let table = try XCTUnwrap(chooseBestTableForRegion([100, 0], 0, 2)).0
        XCTAssertGreaterThanOrEqual(bigTableReach(table), 100)
        try roundTrip([100, 0], 1, [table, 0, 0], 0)
    }

    // upstream-test: src/huffman_tests.rs::chooser_reach_boundary_at_magnitude_16
    func test_chooser_reach_boundary_at_magnitude_16() throws {
        let table = try XCTUnwrap(chooseBestTableForRegion([16, 0], 0, 2)).0
        XCTAssertGreaterThanOrEqual(bigTableReach(table), 16)
        try roundTrip([16, 0], 1, [table, 0, 0], 0)
    }

    // upstream-test: src/huffman_tests.rs::chooser_reach_boundary_at_magnitude_15
    func test_chooser_reach_boundary_at_magnitude_15() throws {
        let table = try XCTUnwrap(chooseBestTableForRegion([15, 0], 0, 2)).0
        XCTAssertGreaterThanOrEqual(bigTableReach(table), 15)
        try roundTrip([15, 0], 1, [table, 0, 0], 0)
    }

    // upstream-test: src/huffman_tests.rs::chooser_picks_only_reach_8191_at_clamp
    func test_chooser_picks_only_reach_8191_at_clamp() throws {
        let table = try XCTUnwrap(chooseBestTableForRegion([8191, 0], 0, 2)).0
        XCTAssertGreaterThanOrEqual(bigTableReach(table), 8191)
        try roundTrip([8191, 0], 1, [table, 0, 0], 0)
    }

    // upstream-test: src/huffman_tests.rs::chooser_returns_none_when_no_table_in_reach
    func test_chooser_returns_none_when_no_table_in_reach() throws {
        XCTAssertNil(chooseBestTableForRegion([9000, 0], 0, 2))
    }

    // upstream-test: src/huffman_tests.rs::chooser_zero_range_picks_table_zero
    func test_chooser_zero_range_picks_table_zero() throws {
        XCTAssertTrue(chooseBestTableForRegion(paddedLines([]), 0, 100)! == (0, 0))
    }

    // upstream-test: src/huffman_tests.rs::chooser_empty_range_remains_table_zero
    func test_chooser_empty_range_remains_table_zero() throws {
        XCTAssertTrue(chooseBestTableForRegion([20, 0], 1, 1)! == (0, 0))
    }

    // upstream-test: src/huffman_tests.rs::single_pass_chooser_matches_per_table_reference
    func test_single_pass_chooser_matches_per_table_reference() throws {
        var rng: UInt32 = 0x7ab1_e409
        for _ in 0..<64 {
            let lines = (0..<576).map { _ -> Int in
                let r = encoderRandom(&rng)
                switch r % 8 {
                case 0, 1: return 0
                case 2: return max(-1, min(1, Int(Int32(bitPattern: r) >> 28)))
                case 3: return Int((r >> 8) % 3) - 1
                case 4: return Int((r >> 8) % 30) - 15
                case 5: return Int((r >> 8) % 500) - 250
                case 6: return Int((r >> 8) % 16000) - 8000
                default: return Int((r >> 8) % 40000) - 20000
                }
            }
            for (start, end) in [
                (0, 0), (0, 2), (0, 100), (1, 99), (3, 8), (0, 575), (100, 101), (200, 576), (0, 576), (500, 600),
            ] {
                let peak = lines[start..<min(end, 576)].map { abs($0) }.max() ?? 0
                let costs = selectableBigTables.filter { bigTableReach($0) >= peak }.compactMap { t in
                    regionBitsWithTable(lines, start, end, t).map { (t, $0) }
                }
                let ref = costs.min { $0.1 < $1.1 }
                let chosen = chooseBestTableForRegion(lines, start, end)
                XCTAssertEqual(chosen?.0, ref?.0)
                XCTAssertEqual(chosen?.1, ref?.1)
            }
            let quads = (0..<576).map { _ in Int((encoderRandom(&rng) >> 4) % 3) - 1 }
            for (start, end) in [(0, 0), (0, 4), (0, 128), (4, 576), (100, 104)] {
                let a = count1Bits(quads, start, end, false)
                let b = count1Bits(quads, start, end, true)
                XCTAssertTrue(chooseBestCount1Table(quads, start, end) == (b < a, min(a, b)))
            }
        }
    }

    // upstream-test: src/huffman_tests.rs::partition_split_backward_scan_matches_forward_reference
    func test_partition_split_backward_scan_matches_forward_reference() throws {
        var rng: UInt32 = 0x409
        for tail in 0...576 {
            let lines = paddedLines((0..<tail).map { i in Int(encoderRandom(&rng) % (i < tail / 2 ? 8 : 2)) })
            var bigEnd = 0
            var end = 0
            for i in lines.indices where lines[i] != 0 {
                end = (i / 4 + 1) * 4
                if abs(lines[i]) > 1 { bigEnd = end }
            }
            XCTAssertEqual(
                partitionSplit(lines), PartitionSplit(bigPairs: bigEnd / 2, count1Quads: (end - bigEnd) / 4))
        }
    }
}
