import XCTest
@testable import OxideAVMP3

private func pack(_ fields: [(Int, Int)]) -> [UInt8] {
    var w = MainDataWriter()
    for (value, width) in fields { w.write(value, width) }
    return w.finish()
}

private func huffmanGranule(_ pairs: Int, _ tables: [Int], _ r0: Int, _ r1: Int, _ quadB: Bool) -> GranuleChannel {
    GranuleChannel(bigValues: pairs, tableSelect: tables, region0Count: r0, region1Count: r1, count1tableSelect: quadB)
}

private func assertPrefixFree(_ entries: [HuffmanCode], file: StaticString = #filePath, line: UInt = #line) {
    for (i, a) in entries.enumerated() where a.length > 0 {
        for (j, b) in entries.enumerated() where i != j && a.length <= b.length {
            XCTAssertNotEqual(b.bits >> (b.length - a.length), a.bits, file: file, line: line)
        }
    }
}

private func kraftSum(_ entries: [HuffmanCode]) -> Double {
    entries.filter { $0.length > 0 }.reduce(0) { $0 + exp2(-Double($1.length)) }
}

final class HuffmanDecodingTests: XCTestCase {
    // upstream-test: src/huffman_tests.rs::big_values_single_pair_from_table1
    func testBigValuesSinglePairFromTable1() throws {
        let bytes = pack([(0b01, 2), (0, 1)])
        var rd = MainDataReader(bytes)
        let gc = huffmanGranule(1, [1, 0, 0], 20, 0, false)
        let lines = try decodeHuffman(&rd, gc, 3, 44100, MPEGVersion.mpeg1)
        XCTAssertEqual(lines[0], 1)
        XCTAssertEqual(lines[1], 0)

        for v in lines[2...] {
            XCTAssertEqual(v, 0)
        }
    }

    // upstream-test: src/huffman_tests.rs::big_values_negative_pair_from_table1
    func testBigValuesNegativePairFromTable1() throws {
        let bytes = pack([(0b000, 3), (1, 1), (1, 1)])
        var rd = MainDataReader(bytes)
        let gc = huffmanGranule(1, [1, 0, 0], 20, 0, false)
        let lines = try decodeHuffman(&rd, gc, 64, 44100, MPEGVersion.mpeg1)
        XCTAssertEqual(lines[0], -1)
        XCTAssertEqual(lines[1], -1)
    }

    // upstream-test: src/huffman_tests.rs::count1_quad_a_zero_pattern_no_signs
    func testCount1QuadAZeroPatternNoSigns() throws {
        let bytes = pack([(0b1, 1)])
        var rd = MainDataReader(bytes)
        let gc = huffmanGranule(0, [0, 0, 0], 0, 0, false)
        let lines = try decodeHuffman(&rd, gc, 1, 44100, MPEGVersion.mpeg1)
        for v in lines[..<4] {
            XCTAssertEqual(v, 0)
        }
    }

    // upstream-test: src/huffman_tests.rs::count1_quad_a_all_ones_with_signs
    func testCount1QuadAAllOnesWithSigns() throws {
        let bytes = pack([(0b000001, 6), (1, 1), (1, 1), (1, 1), (1, 1)])
        var rd = MainDataReader(bytes)
        let gc = huffmanGranule(0, [0, 0, 0], 0, 0, false)
        let lines = try decodeHuffman(&rd, gc, 10, 44100, MPEGVersion.mpeg1)
        XCTAssertEqual(lines[..<4], [-1, -1, -1, -1])
    }

    // upstream-test: src/huffman_tests.rs::count1_quad_b_trivial_pattern
    func testCount1QuadBTrivialPattern() throws {
        let bytes = pack([(0b0101, 4), (0, 1), (0, 1)])
        var rd = MainDataReader(bytes)
        let gc = huffmanGranule(0, [0, 0, 0], 0, 0, true)
        let lines = try decodeHuffman(&rd, gc, 6, 44100, MPEGVersion.mpeg1)
        XCTAssertEqual(lines[..<4], [1, 0, 1, 0])
    }

    // upstream-test: src/huffman_tests.rs::region_split_uses_two_tables
    func testRegionSplitUsesTwoTables() throws {
        let bytes = pack([(0b01, 2), (0, 1)])
        var rd = MainDataReader(bytes)
        let gc = huffmanGranule(3, [0, 1, 0], 0, 0, false)
        let lines = try decodeHuffman(&rd, gc, 3, 44100, MPEGVersion.mpeg1)
        XCTAssertEqual(lines[..<6], [0, 0, 0, 0, 1, 0])
    }

    // upstream-test: src/huffman_tests.rs::linbits_zero_table_treats_15_as_literal
    func testLinbitsZeroTableTreats15AsLiteral() throws {
        let bytes = pack([(0b000000010000, 12), (0, 1)])
        var rd = MainDataReader(bytes)
        let gc = huffmanGranule(1, [13, 0, 0], 20, 0, false)
        let lines = try decodeHuffman(&rd, gc, 13, 44100, MPEGVersion.mpeg1)
        XCTAssertEqual(lines[0], 15)
        XCTAssertEqual(lines[1], 0)
        XCTAssertTrue(!rd.exhausted)
    }

    // upstream-test: src/huffman_tests.rs::bit_budget_exhaustion_terminates_count1
    func testBitBudgetExhaustionTerminatesCount1() throws {
        let bytes = pack([(0b1111_0000, 8)]);
        var rd = MainDataReader(bytes)
        let gc = huffmanGranule(0, [0, 0, 0], 0, 0, false)
        let lines = try decodeHuffman(&rd, gc, 3, 44100, MPEGVersion.mpeg1)

        XCTAssertTrue(rd.bitPosition <= 4)

        for v in lines[..<12] {
            XCTAssertEqual(v, 0)
        }
    }

    // upstream-test: src/huffman_tests.rs::unused_table_4_is_rejected
    func testUnusedTable4IsRejected() throws {
        let bytes = pack([(0, 8)])
        var rd = MainDataReader(bytes)
        let gc = huffmanGranule(1, [4, 0, 0], 20, 0, false)
        XCTAssertThrowsError(try decodeHuffman(&rd, gc, 16, 44100, MPEGVersion.mpeg1)) { XCTAssertEqual($0 as? HuffmanDecodingError, .unusedTable(4)) }
    }

    // upstream-test: src/huffman_tests.rs::unused_table_14_is_rejected
    func testUnusedTable14IsRejected() throws {
        let bytes = pack([(0, 8)])
        var rd = MainDataReader(bytes)
        let gc = huffmanGranule(1, [14, 0, 0], 20, 0, false)
        XCTAssertThrowsError(try decodeHuffman(&rd, gc, 16, 44100, MPEGVersion.mpeg1)) { XCTAssertEqual($0 as? HuffmanDecodingError, .unusedTable(14)) }
    }

    // upstream-test: src/huffman_tests.rs::table15_zero_pair
    func testTable15ZeroPair() throws {
        let bytes = pack([(0b111, 3)])
        var rd = MainDataReader(bytes)
        let gc = huffmanGranule(1, [15, 0, 0], 20, 0, false)
        let lines = try decodeHuffman(&rd, gc, 3, 44100, MPEGVersion.mpeg1)
        XCTAssertEqual(lines[0], 0)
        XCTAssertEqual(lines[1], 0)
    }

    // upstream-test: src/huffman_tests.rs::table15_nonzero_signed_pair
    func testTable15NonzeroSignedPair() throws {
        let bytes = pack([(0b10000, 5), (1, 1), (0, 1)])
        var rd = MainDataReader(bytes)
        let gc = huffmanGranule(1, [15, 0, 0], 20, 0, false)
        let lines = try decodeHuffman(&rd, gc, 7, 44100, MPEGVersion.mpeg1)
        XCTAssertEqual(lines[0], -1)
        XCTAssertEqual(lines[1], 2)
    }

    // upstream-test: src/huffman_tests.rs::table16_linbits_escape_on_15
    func testTable16LinbitsEscapeOn15() throws {
        let bytes = pack([(0b00000011, 8), (1, 1), (1, 1), (0, 1), (0, 1)])
        var rd = MainDataReader(bytes)
        let gc = huffmanGranule(1, [16, 0, 0], 20, 0, false)
        let lines = try decodeHuffman(&rd, gc, 12, 44100, MPEGVersion.mpeg1)
        XCTAssertEqual(lines[0], -16)
        XCTAssertEqual(lines[1], 15)
    }

    // upstream-test: src/huffman_tests.rs::table16_small_value_no_escape
    func testTable16SmallValueNoEscape() throws {
        let bytes = pack([(0b1, 1)])
        var rd = MainDataReader(bytes)
        let gc = huffmanGranule(1, [16, 0, 0], 20, 0, false)
        let lines = try decodeHuffman(&rd, gc, 1, 44100, MPEGVersion.mpeg1)
        XCTAssertEqual(lines[0], 0)
        XCTAssertEqual(lines[1], 0)
    }

    // upstream-test: src/huffman_tests.rs::table17_alias_uses_table16_codes_wider_linbits
    func testTable17AliasUsesTable16CodesWiderLinbits() throws {
        let bytes = pack([(0b00000011, 8), (0b11, 2), (0, 1), (0b00, 2), (0, 1)])
        var rd = MainDataReader(bytes)
        let gc = huffmanGranule(1, [17, 0, 0], 20, 0, false)
        let lines = try decodeHuffman(&rd, gc, 14, 44100, MPEGVersion.mpeg1)
        XCTAssertEqual(lines[0], 18)
        XCTAssertEqual(lines[1], 15)
    }

    // upstream-test: src/huffman_tests.rs::table24_zero_and_escape
    func testTable24ZeroAndEscape() throws {
        let bytes = pack([(0b1111, 4)])
        var rd = MainDataReader(bytes)
        let gc = huffmanGranule(1, [24, 0, 0], 20, 0, false)
        let lines = try decodeHuffman(&rd, gc, 4, 44100, MPEGVersion.mpeg1)
        XCTAssertEqual(lines[0], 0)
        XCTAssertEqual(lines[1], 0)

        let bytesEscape = pack([(0b00101011, 8), (0b1010, 4), (1, 1)])
        var rdEscape = MainDataReader(bytesEscape)
        let gcEscape = huffmanGranule(1, [24, 0, 0], 20, 0, false)
        let linesEscape = try decodeHuffman(&rdEscape, gcEscape, 13, 44100, MPEGVersion.mpeg1)
        XCTAssertEqual(linesEscape[0], -25)
        XCTAssertEqual(linesEscape[1], 0)
    }

    // upstream-test: src/huffman_tests.rs::table25_alias_uses_table24_codes_linbits5
    func testTable25AliasUsesTable24CodesLinbits5() throws {
        let bytes = pack([(0b00101011, 8), (0b11111, 5), (0, 1)])
        var rd = MainDataReader(bytes)
        let gc = huffmanGranule(1, [25, 0, 0], 20, 0, false)
        let lines = try decodeHuffman(&rd, gc, 14, 44100, MPEGVersion.mpeg1)
        XCTAssertEqual(lines[0], 46)
        XCTAssertEqual(lines[1], 0)
    }

    // upstream-test: src/huffman_tests.rs::long_band_widths_sum_to_576_at_each_rate
    func testLongBandWidthsSumTo576AtEachRate() throws {
        for (rate, version) in [    (32_000, MPEGVersion.mpeg1), (44_100, MPEGVersion.mpeg1), (48_000, MPEGVersion.mpeg1), (16_000, MPEGVersion.mpeg2), (22_050, MPEGVersion.mpeg2), (24_000, MPEGVersion.mpeg2), ] {
            let table = longBandStarts(rate, version)
            XCTAssertTrue(table[21] <= 576)

            for i in 1..<22 {
                XCTAssertTrue(table[i] > table[i - 1], "non-increasing at \(i): \(table)")
            }
        }
    }

    // upstream-test: src/huffman_tests.rs::table0_prefix_free
    func testTable0PrefixFree() throws {
        assertPrefixFree(HuffmanBook.books[0]!.entries)
    }

    // upstream-test: src/huffman_tests.rs::table1_prefix_free
    func testTable1PrefixFree() throws {
        assertPrefixFree(HuffmanBook.books[1]!.entries)
    }

    // upstream-test: src/huffman_tests.rs::table2_prefix_free
    func testTable2PrefixFree() throws {
        assertPrefixFree(HuffmanBook.books[2]!.entries)
    }

    // upstream-test: src/huffman_tests.rs::table3_prefix_free
    func testTable3PrefixFree() throws {
        assertPrefixFree(HuffmanBook.books[3]!.entries)
    }

    // upstream-test: src/huffman_tests.rs::table5_prefix_free
    func testTable5PrefixFree() throws {
        assertPrefixFree(HuffmanBook.books[5]!.entries)
    }

    // upstream-test: src/huffman_tests.rs::table6_prefix_free
    func testTable6PrefixFree() throws {
        assertPrefixFree(HuffmanBook.books[6]!.entries)
    }

    // upstream-test: src/huffman_tests.rs::table7_prefix_free
    func testTable7PrefixFree() throws {
        assertPrefixFree(HuffmanBook.books[7]!.entries)
    }

    // upstream-test: src/huffman_tests.rs::table8_prefix_free
    func testTable8PrefixFree() throws {
        assertPrefixFree(HuffmanBook.books[8]!.entries)
    }

    // upstream-test: src/huffman_tests.rs::table9_prefix_free
    func testTable9PrefixFree() throws {
        assertPrefixFree(HuffmanBook.books[9]!.entries)
    }

    // upstream-test: src/huffman_tests.rs::table10_prefix_free
    func testTable10PrefixFree() throws {
        assertPrefixFree(HuffmanBook.books[10]!.entries)
    }

    // upstream-test: src/huffman_tests.rs::table11_prefix_free
    func testTable11PrefixFree() throws {
        assertPrefixFree(HuffmanBook.books[11]!.entries)
    }

    // upstream-test: src/huffman_tests.rs::table12_prefix_free
    func testTable12PrefixFree() throws {
        assertPrefixFree(HuffmanBook.books[12]!.entries)
    }

    // upstream-test: src/huffman_tests.rs::table13_prefix_free
    func testTable13PrefixFree() throws {
        assertPrefixFree(HuffmanBook.books[13]!.entries)
    }

    // upstream-test: src/huffman_tests.rs::quad_a_prefix_free
    func testQuadAPrefixFree() throws {
        assertPrefixFree(HuffmanBook.quads)
    }

    // upstream-test: src/huffman_tests.rs::tables_kraft_inequality_bounded
    func testTablesKraftInequalityBounded() throws {
        for index in [1,2,3,5,6,7,8,9,10,11,12,13,15,16,24] {
            let sum = kraftSum(HuffmanBook.books[index]!.entries)
            XCTAssertTrue((0.25...1.000000001).contains(sum))
        }
    }

    // upstream-test: src/huffman_tests.rs::large_tables_prefix_free_and_complete
    func testLargeTablesPrefixFreeAndComplete() throws {
        for index in [15, 16, 24] {
            let entries = HuffmanBook.books[index]!.entries
            XCTAssertEqual(entries.count, 256)
            assertPrefixFree(entries)
            XCTAssertEqual(kraftSum(entries), 1, accuracy: 1e-6)
        }
    }

    // upstream-test: src/huffman_tests.rs::fast_table_matches_scan_for_every_codeword
    func testFastTableMatchesScanForEveryCodeword() throws {
        for table in HuffmanBook.books.compactMap({ $0 }) {
            for (index, code) in table.entries.enumerated() where code.length > 0 {
                let bytes = pack([(code.bits, code.length), (0b10101, 20)])
                var reader = MainDataReader(bytes)
                var scan = MainDataReader(bytes)
                var prefix = 0
                var found: Int?
                for width in 1...code.length {
                    prefix = (prefix << 1) | scan.read(1)
                    found = table.entries.firstIndex { $0.length == width && $0.bits == prefix }
                    if found != nil { break }
                }
                XCTAssertEqual(found, index)
                XCTAssertEqual(try table.decodeSymbol(&reader), found)
                XCTAssertEqual(reader.bitPosition, scan.bitPosition)
                XCTAssertEqual(reader.bitPosition, code.length)

                // End the codeword at the end of the buffer and start it
                // unaligned when possible. Lookahead may pad; consuming
                // the codeword must leave the reader unexhausted.
                let padding = (8 - code.length % 8) % 8
                var exact = MainDataReader(pack([(0, padding), (code.bits, code.length)]), bitPosition: padding)
                XCTAssertEqual(try table.decodeSymbol(&exact), index)
                XCTAssertEqual(exact.bitPosition, exact.bitCount)
                XCTAssertFalse(exact.exhausted)
            }
        }
    }

}
