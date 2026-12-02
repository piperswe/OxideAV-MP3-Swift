import XCTest
@testable import OxideAVMP3

private func sideHeader(_ lsf: Bool, _ mode: Int, _ protection: Int) throws -> MP3FrameHeader {
    let id = lsf ? 0 : 1
    let raw = 0xfff00000 | (id << 19) | (1 << 17) | (protection << 16) | (9 << 12) | (mode << 6) | 4
    return try MP3FrameHeader(rawValue: UInt32(raw))
}

extension MainDataWriter {
    mutating func writeBoolean(_ flag: Bool) { write(flag ? 1 : 0, 1) }
}

private func longGranule(_ w: inout MainDataWriter, _ part23Length: Int, _ bigValues: Int, _ globalGain: Int, _ scalefacCompress: Int, _ tableSelect: [Int], _ region0Count: Int, _ region1Count: Int, _ preflag: Bool, _ scalefacScale: Bool, _ count1tableSelect: Bool) {
    w.write(part23Length, 12)
    w.write(bigValues, 9)
    w.write(globalGain, 8)
    w.write(scalefacCompress, 4)
    w.writeBoolean(false);
    for ts in tableSelect {
        w.write(ts, 5)
    }
    w.write(region0Count, 4)
    w.write(region1Count, 3)
    w.writeBoolean(preflag)
    w.writeBoolean(scalefacScale)
    w.writeBoolean(count1tableSelect)
}

private func switchedGranule(_ w: inout MainDataWriter, _ part23Length: Int, _ bigValues: Int, _ globalGain: Int, _ scalefacCompress: Int, _ blockType: Int, _ mixedBlockFlag: Bool, _ tableSelect: [Int], _ subblockGain: [Int], _ preflag: Bool, _ scalefacScale: Bool, _ count1tableSelect: Bool) {
    w.write(part23Length, 12)
    w.write(bigValues, 9)
    w.write(globalGain, 8)
    w.write(scalefacCompress, 4)
    w.writeBoolean(true);
    w.write(blockType, 2)
    w.writeBoolean(mixedBlockFlag)
    for ts in tableSelect {
        w.write(ts, 5)
    }
    for sg in subblockGain {
        w.write(sg, 3)
    }
    w.writeBoolean(preflag)
    w.writeBoolean(scalefacScale)
    w.writeBoolean(count1tableSelect)
}

private func lsfLongGranule(_ w: inout MainDataWriter, _ part23Length: Int, _ bigValues: Int, _ globalGain: Int, _ scalefacCompress: Int, _ tableSelect: [Int], _ region0Count: Int, _ region1Count: Int, _ scalefacScale: Bool, _ count1tableSelect: Bool) {
    w.write(part23Length, 12)
    w.write(bigValues, 9)
    w.write(globalGain, 8)
    w.write(scalefacCompress, 9);
    w.writeBoolean(false);
    for ts in tableSelect {
        w.write(ts, 5)
    }
    w.write(region0Count, 4)
    w.write(region1Count, 3)

    w.writeBoolean(scalefacScale)
    w.writeBoolean(count1tableSelect)
}

private func lsfSwitchedGranule(_ w: inout MainDataWriter, _ part23Length: Int, _ bigValues: Int, _ globalGain: Int, _ scalefacCompress: Int, _ blockType: Int, _ mixedBlockFlag: Bool, _ tableSelect: [Int], _ subblockGain: [Int], _ scalefacScale: Bool, _ count1tableSelect: Bool) {
    w.write(part23Length, 12)
    w.write(bigValues, 9)
    w.write(globalGain, 8)
    w.write(scalefacCompress, 9);
    w.writeBoolean(true);
    w.write(blockType, 2)
    w.writeBoolean(mixedBlockFlag)
    for ts in tableSelect {
        w.write(ts, 5)
    }
    for sg in subblockGain {
        w.write(sg, 3)
    }

    w.writeBoolean(scalefacScale)
    w.writeBoolean(count1tableSelect)
}

final class SideInfoTests: XCTestCase {
    // upstream-test: src/side_info.rs::mono_long_block_roundtrip
    func testMonoLongBlockRoundtrip() throws {
        let hdr = try sideHeader(false, 0b11, 1);
        XCTAssertEqual(hdr.channels, 1)

        var w = MainDataWriter()
        w.write(123, 9);
        w.write(0b10101, 5);

        w.writeBoolean(true)
        w.writeBoolean(false)
        w.writeBoolean(true)
        w.writeBoolean(false)

        longGranule(&w, 400, 150, 210, 9, [10, 20, 30], 7, 3, true, false, true)

        longGranule(&w, 350, 120, 205, 5, [1, 2, 3], 4, 2, false, true, false)
        let bytes = w.finish()
        XCTAssertEqual(bytes.count, 17)

        let si = try parseSideInfo(hdr, bytes)
        XCTAssertEqual(si.channels, 1)
        XCTAssertEqual(si.byteLength, 17)
        XCTAssertEqual(si.mainDataBegin, 123)
        XCTAssertEqual(si.privateBits, 0b10101)
        XCTAssertEqual(si.scfsi[0], [true, false, true, false])
        XCTAssertEqual(si.scfsi[1], Array(repeating: false, count: 4));

        let g0 = si.granules[0][0]
        XCTAssertEqual(g0.part23Length, 400)
        XCTAssertEqual(g0.bigValues, 150)
        XCTAssertEqual(g0.globalGain, 210)
        XCTAssertEqual(g0.scalefacCompress, 9)
        XCTAssertTrue(!g0.windowSwitchingFlag)
        XCTAssertEqual(g0.blockType, BlockType.long)
        XCTAssertTrue(!g0.mixedBlockFlag)
        XCTAssertEqual(g0.tableSelect, [10, 20, 30])
        XCTAssertEqual(g0.subblockGain, [0, 0, 0])
        XCTAssertEqual(g0.region0Count, 7)
        XCTAssertEqual(g0.region1Count, 3)
        XCTAssertTrue(g0.preflag)
        XCTAssertTrue(!g0.scalefacScale)
        XCTAssertTrue(g0.count1tableSelect)

        let g1 = si.granules[1][0]
        XCTAssertEqual(g1.part23Length, 350)
        XCTAssertEqual(g1.bigValues, 120)
        XCTAssertEqual(g1.globalGain, 205)
        XCTAssertEqual(g1.scalefacCompress, 5)
        XCTAssertEqual(g1.tableSelect, [1, 2, 3])
        XCTAssertEqual(g1.region0Count, 4)
        XCTAssertEqual(g1.region1Count, 2)
        XCTAssertTrue(!g1.preflag)
        XCTAssertTrue(g1.scalefacScale)
        XCTAssertTrue(!g1.count1tableSelect)
    }

    // upstream-test: src/side_info.rs::stereo_long_block_all_channels
    func testStereoLongBlockAllChannels() throws {
        let hdr = try sideHeader(false, 0b00, 1);
        XCTAssertEqual(hdr.channels, 2)

        var w = MainDataWriter()
        w.write(0x1FF, 9);
        w.write(0b101, 3);

        for band in 0..<4 {
            w.writeBoolean(band % 2 == 0);
        }
        for band in 0..<4 {
            w.writeBoolean(band % 2 == 1);
        }

        var tag = 0
        for _ in 0..<2 {
            for _ in 0..<2 {
                longGranule(&w, 100 + tag, 10 + tag, 50 + tag, tag % 16, [tag % 32, (tag + 1) % 32, (tag + 2) % 32], tag % 16, tag % 8, tag.isMultiple(of: 2), tag.isMultiple(of: 3), tag.isMultiple(of: 5))
                tag += 1
            }
        }
        let bytes = w.finish()
        XCTAssertEqual(bytes.count, 32)

        let si = try parseSideInfo(hdr, bytes)
        XCTAssertEqual(si.channels, 2)
        XCTAssertEqual(si.byteLength, 32)
        XCTAssertEqual(si.mainDataBegin, 511)
        XCTAssertEqual(si.privateBits, 0b101)
        XCTAssertEqual(si.scfsi[0], [true, false, true, false])
        XCTAssertEqual(si.scfsi[1], [false, true, false, true])

        tag = 0
        for (gr, row) in si.granules.prefix(2).enumerated() {
            for (ch, g) in row.prefix(2).enumerated() {
                XCTAssertEqual(g.part23Length, (100 + tag), "p23 gr\(gr) ch\(ch)")
                XCTAssertEqual(g.bigValues, (10 + tag))
                XCTAssertEqual(g.globalGain, (50 + tag))
                XCTAssertEqual(g.scalefacCompress, (tag % 16))
                XCTAssertEqual(g.tableSelect, [                (tag % 32), ((tag + 1) % 32), ((tag + 2) % 32)
                    ])
                XCTAssertEqual(g.region0Count, (tag % 16))
                XCTAssertEqual(g.region1Count, (tag % 8))
                XCTAssertEqual(g.preflag, tag.isMultiple(of: 2))
                XCTAssertEqual(g.scalefacScale, tag.isMultiple(of: 3))
                XCTAssertEqual(g.count1tableSelect, tag.isMultiple(of: 5))
                XCTAssertTrue(!g.windowSwitchingFlag)
                tag += 1
            }
        }
    }

    // upstream-test: src/side_info.rs::window_switched_short_block_no_mixed
    func testWindowSwitchedShortBlockNoMixed() throws {
        let hdr = try sideHeader(false, 0b11, 1);

        var w = MainDataWriter()
        w.write(0, 9);
        w.write(0, 5);
        for _ in 0..<4 {
            w.writeBoolean(false);
        }

        switchedGranule(&w, 500, 0, 190, 12, 2, false, [15, 7], [1, 2, 3], false, true, false)

        switchedGranule(&w, 480, 5, 188, 3, 1, false, [8, 9], [4, 5, 6], false, false, true)
        let bytes = w.finish()
        XCTAssertEqual(bytes.count, 17)

        let si = try parseSideInfo(hdr, bytes)
        let g0 = si.granules[0][0]
        XCTAssertTrue(g0.windowSwitchingFlag)
        XCTAssertEqual(g0.blockType, BlockType.short)
        XCTAssertTrue(!g0.mixedBlockFlag)
        XCTAssertEqual(g0.tableSelect, [15, 7, 0]);
        XCTAssertEqual(g0.subblockGain, [1, 2, 3])

        XCTAssertEqual(g0.region0Count, 8)
        XCTAssertEqual(g0.region1Count, 63)
        XCTAssertEqual(g0.scalefacCompress, 12)
        XCTAssertTrue(g0.scalefacScale)
        XCTAssertTrue(!g0.count1tableSelect)

        let g1 = si.granules[1][0]
        XCTAssertTrue(g1.windowSwitchingFlag)
        XCTAssertEqual(g1.blockType, BlockType.start)
        XCTAssertEqual(g1.subblockGain, [4, 5, 6])

        XCTAssertEqual(g1.region0Count, 7)
        XCTAssertEqual(g1.region1Count, 63)
        XCTAssertTrue(g1.count1tableSelect)
    }

    // upstream-test: src/side_info.rs::window_switched_short_block_mixed
    func testWindowSwitchedShortBlockMixed() throws {
        let hdr = try sideHeader(false, 0b11, 1);

        var w = MainDataWriter()
        w.write(7, 9)
        w.write(0, 5)
        for _ in 0..<4 {
            w.writeBoolean(false)
        }

        switchedGranule(&w, 300, 12, 200, 0, 2, true, [3, 4], [7, 0, 1], false, false, false)
        switchedGranule(&w, 290, 8, 198, 1, 2, true, [5, 6], [0, 2, 3], false, true, true)
        let bytes = w.finish()

        let si = try parseSideInfo(hdr, bytes)
        let g0 = si.granules[0][0]
        XCTAssertTrue(g0.windowSwitchingFlag)
        XCTAssertEqual(g0.blockType, BlockType.short)
        XCTAssertTrue(g0.mixedBlockFlag)

        XCTAssertEqual(g0.region0Count, 7)
        XCTAssertEqual(g0.region1Count, 63)
        XCTAssertEqual(g0.subblockGain, [7, 0, 1])
    }

    // upstream-test: src/side_info.rs::all_block_types_decode
    func testAllBlockTypesDecode() throws {
        let hdr = try sideHeader(false, 0b11, 1)
        for (bits, expect) in [    (1, BlockType.start), (2, BlockType.short), (3, BlockType.end), ] {
            var w = MainDataWriter()
            w.write(0, 9)
            w.write(0, 5)
            for _ in 0..<4 {
                w.writeBoolean(false)
            }
            switchedGranule(&w, 0, 0, 0, 0, bits, false, [0, 0], [0, 0, 0], false, false, false)
            switchedGranule(&w, 0, 0, 0, 0, bits, false, [0, 0], [0, 0, 0], false, false, false)
            let bytes = w.finish()
            let si = try parseSideInfo(hdr, bytes)
            XCTAssertEqual(si.granules[0][0].blockType, expect)
        }
    }

    // upstream-test: src/side_info.rs::rejects_too_short
    func testRejectsTooShort() throws {
        let hdr = try sideHeader(false, 0b00, 1);
        let buf = [UInt8](repeating: 0, count: 32 - 1)
        XCTAssertThrowsError(try parseSideInfo(hdr, buf)) { XCTAssertEqual($0 as? SideInfoError, .tooShort) }

        let mono = try sideHeader(false, 0b11, 1)
        let buf17 = [UInt8](repeating: 0, count: 17)
        XCTAssertNoThrow(try parseSideInfo(mono, buf17))
        let buf16 = [UInt8](repeating: 0, count: 17 - 1)
        XCTAssertThrowsError(try parseSideInfo(mono, buf16)) { XCTAssertEqual($0 as? SideInfoError, .tooShort) }
    }

    // upstream-test: src/side_info.rs::mpeg1_sets_layout_markers
    func testMpeg1SetsLayoutMarkers() throws {
        let hdr = try sideHeader(false, 0b11, 1)
        let buf = [UInt8](repeating: 0, count: 17)
        let si = try parseSideInfo(hdr, buf)
        XCTAssertTrue(!si.lsf)
        XCTAssertEqual(si.granuleCount, 2)
        XCTAssertEqual(si.channels, 1)
        XCTAssertEqual(si.byteLength, 17)
    }

    // upstream-test: src/side_info.rs::rejects_layer1_and_layer2
    func testRejectsLayer1AndLayer2() throws {
        for id in [1, 0 ] {
            for layer in [0b11, 0b10 ] {

                let raw: Int =
                    (0xFFF << 20) | (id << 19) | (layer << 17) | (1 << 16) | (0b1000 << 12);
                let hdr = try MP3FrameHeader(rawValue: UInt32(raw))
                let buf = [UInt8](repeating: 0, count: 32)
                XCTAssertThrowsError(try parseSideInfo(hdr, buf)) { XCTAssertEqual($0 as? SideInfoError, .notLayerIII) }
            }
        }
    }

    // upstream-test: src/side_info.rs::extra_trailing_bytes_are_ignored
    func testExtraTrailingBytesAreIgnored() throws {
        let hdr = try sideHeader(false, 0b11, 1)
        var w = MainDataWriter()
        w.write(42, 9)
        w.write(0b11111, 5)
        for _ in 0..<4 {
            w.writeBoolean(false)
        }
        longGranule(&w, 1, 1, 1, 1, [1, 1, 1], 1, 1, false, false, false)
        longGranule(&w, 2, 2, 2, 2, [2, 2, 2], 2, 2, false, false, false)
        var bytes = w.finish()
        let exact = try parseSideInfo(hdr, bytes)

        bytes.append(contentsOf: [0xDE, 0xAD, 0xBE, 0xEF])
        let withTail = try parseSideInfo(hdr, bytes)
        XCTAssertEqual(exact, withTail)
        XCTAssertEqual(exact.mainDataBegin, 42)
        XCTAssertEqual(exact.privateBits, 0b11111)
    }

    // upstream-test: src/side_info.rs::max_field_values_pack_and_unpack
    func testMaxFieldValuesPackAndUnpack() throws {
        let hdr = try sideHeader(false, 0b11, 1)
        var w = MainDataWriter()
        w.write(0x1FF, 9);
        w.write(0x1F, 5);
        for _ in 0..<4 {
            w.writeBoolean(true)
        }
        longGranule(&w, 0xFFF, 0x1FF, 0xFF, 0xF, [0x1F, 0x1F, 0x1F], 0xF, 0x7, true, true, true)
        longGranule(&w, 0, 0, 0, 0, [0, 0, 0], 0, 0, false, false, false)
        let bytes = w.finish()
        let si = try parseSideInfo(hdr, bytes)
        XCTAssertEqual(si.mainDataBegin, 0x1FF)
        XCTAssertEqual(si.privateBits, 0x1F)
        XCTAssertEqual(si.scfsi[0], Array(repeating: true, count: 4))
        let g = si.granules[0][0]
        XCTAssertEqual(g.part23Length, 0xFFF)
        XCTAssertEqual(g.bigValues, 0x1FF)
        XCTAssertEqual(g.globalGain, 0xFF)
        XCTAssertEqual(g.scalefacCompress, 0xF)
        XCTAssertEqual(g.tableSelect, [0x1F, 0x1F, 0x1F])
        XCTAssertEqual(g.region0Count, 0xF)
        XCTAssertEqual(g.region1Count, 0x7)

        XCTAssertEqual(si.granules[1][0].part23Length, 0)
        XCTAssertEqual(si.granules[1][0].globalGain, 0)
    }

    // upstream-test: src/side_info.rs::lsf_mono_long_block
    func testLsfMonoLongBlock() throws {
        let hdr = try sideHeader(true, 0b11, 1);
        XCTAssertEqual(hdr.version, MPEGVersion.mpeg2)
        XCTAssertEqual(hdr.channels, 1)

        var w = MainDataWriter()
        w.write(200, 8);
        w.writeBoolean(true);

        lsfLongGranule(&w, 511, 150, 205, 411, [12, 24, 5], 6, 4, true, false)
        let bytes = w.finish()
        XCTAssertEqual(bytes.count, 9);

        let si = try parseSideInfo(hdr, bytes)
        XCTAssertTrue(si.lsf)
        XCTAssertEqual(si.granuleCount, 1)
        XCTAssertEqual(si.channels, 1)
        XCTAssertEqual(si.byteLength, 9)
        XCTAssertEqual(si.mainDataBegin, 200)
        XCTAssertEqual(si.privateBits, 1)
        XCTAssertEqual(si.scfsi, Array(repeating: [false, false, false, false], count: 2));

        let g = si.granules[0][0]
        XCTAssertEqual(g.part23Length, 511)
        XCTAssertEqual(g.bigValues, 150)
        XCTAssertEqual(g.globalGain, 205)
        XCTAssertEqual(g.scalefacCompress, 411)
        XCTAssertTrue(!g.windowSwitchingFlag)
        XCTAssertEqual(g.blockType, BlockType.long)
        XCTAssertEqual(g.tableSelect, [12, 24, 5])
        XCTAssertEqual(g.region0Count, 6)
        XCTAssertEqual(g.region1Count, 4)

        XCTAssertTrue(!g.preflag)
        XCTAssertTrue(g.scalefacScale)
        XCTAssertTrue(!g.count1tableSelect)

        XCTAssertEqual(si.granules[1][0], GranuleChannel())
    }

    // upstream-test: src/side_info.rs::lsf_stereo_long_block_both_channels
    func testLsfStereoLongBlockBothChannels() throws {
        let hdr = try sideHeader(true, 0b00, 1);
        XCTAssertEqual(hdr.version, MPEGVersion.mpeg2)
        XCTAssertEqual(hdr.channels, 2)

        var w = MainDataWriter()
        w.write(0xFF, 8);
        w.write(0b10, 2);

        lsfLongGranule(&w, 100, 20, 60, 300, [1, 2, 3], 5, 2, false, true)
        lsfLongGranule(&w, 250, 40, 90, 130, [4, 5, 6], 9, 6, true, false)
        let bytes = w.finish()
        XCTAssertEqual(bytes.count, 17);

        let si = try parseSideInfo(hdr, bytes)
        XCTAssertTrue(si.lsf)
        XCTAssertEqual(si.granuleCount, 1)
        XCTAssertEqual(si.channels, 2)
        XCTAssertEqual(si.byteLength, 17)
        XCTAssertEqual(si.mainDataBegin, 255)
        XCTAssertEqual(si.privateBits, 0b10)

        let c0 = si.granules[0][0]
        XCTAssertEqual(c0.part23Length, 100)
        XCTAssertEqual(c0.bigValues, 20)
        XCTAssertEqual(c0.globalGain, 60)
        XCTAssertEqual(c0.scalefacCompress, 300)
        XCTAssertEqual(c0.tableSelect, [1, 2, 3])
        XCTAssertEqual(c0.region0Count, 5)
        XCTAssertEqual(c0.region1Count, 2)
        XCTAssertTrue(!c0.scalefacScale)
        XCTAssertTrue(c0.count1tableSelect)

        let c1 = si.granules[0][1]
        XCTAssertEqual(c1.part23Length, 250)
        XCTAssertEqual(c1.bigValues, 40)
        XCTAssertEqual(c1.globalGain, 90)
        XCTAssertEqual(c1.scalefacCompress, 130)
        XCTAssertEqual(c1.tableSelect, [4, 5, 6])
        XCTAssertEqual(c1.region0Count, 9)
        XCTAssertEqual(c1.region1Count, 6)
        XCTAssertTrue(c1.scalefacScale)
        XCTAssertTrue(!c1.count1tableSelect)
    }

    // upstream-test: src/side_info.rs::lsf_mono_window_switched_short
    func testLsfMonoWindowSwitchedShort() throws {
        let hdr = try sideHeader(true, 0b11, 1);

        var w = MainDataWriter()
        w.write(0, 8);
        w.writeBoolean(false);
        lsfSwitchedGranule(&w, 480, 7, 188, 500, 2, false, [21, 9], [3, 4, 5], true, true)
        let bytes = w.finish()
        XCTAssertEqual(bytes.count, 9)

        let si = try parseSideInfo(hdr, bytes)
        XCTAssertTrue(si.lsf)
        let g = si.granules[0][0]
        XCTAssertTrue(g.windowSwitchingFlag)
        XCTAssertEqual(g.blockType, BlockType.short)
        XCTAssertTrue(!g.mixedBlockFlag)
        XCTAssertEqual(g.tableSelect, [21, 9, 0]);
        XCTAssertEqual(g.subblockGain, [3, 4, 5])

        XCTAssertEqual(g.region0Count, 8)
        XCTAssertEqual(g.region1Count, 63)
        XCTAssertEqual(g.scalefacCompress, 500)

        XCTAssertTrue(!g.preflag)
        XCTAssertTrue(g.scalefacScale)
        XCTAssertTrue(g.count1tableSelect)
    }

    // upstream-test: src/side_info.rs::lsf_max_field_values_pack_and_unpack
    func testLsfMaxFieldValuesPackAndUnpack() throws {
        let hdr = try sideHeader(true, 0b11, 1);
        var w = MainDataWriter()
        w.write(0xFF, 8);
        w.writeBoolean(true);
        lsfLongGranule(&w, 0xFFF, 0x1FF, 0xFF, 0x1FF, [0x1F, 0x1F, 0x1F], 0xF, 0x7, true, true)
        let bytes = w.finish()
        XCTAssertEqual(bytes.count, 9)
        let si = try parseSideInfo(hdr, bytes)
        XCTAssertEqual(si.mainDataBegin, 0xFF)
        XCTAssertEqual(si.privateBits, 1)
        let g = si.granules[0][0]
        XCTAssertEqual(g.part23Length, 0xFFF)
        XCTAssertEqual(g.bigValues, 0x1FF)
        XCTAssertEqual(g.globalGain, 0xFF)
        XCTAssertEqual(g.scalefacCompress, 0x1FF)
        XCTAssertEqual(g.tableSelect, [0x1F, 0x1F, 0x1F])
        XCTAssertEqual(g.region0Count, 0xF)
        XCTAssertEqual(g.region1Count, 0x7)
        XCTAssertTrue(g.scalefacScale)
        XCTAssertTrue(g.count1tableSelect)
    }

    // upstream-test: src/side_info.rs::lsf_rejects_too_short
    func testLsfRejectsTooShort() throws {
        let stereo = try sideHeader(true, 0b00, 1)
        let buf16 = [UInt8](repeating: 0, count: 17 - 1)
        XCTAssertThrowsError(try parseSideInfo(stereo, buf16)) { XCTAssertEqual($0 as? SideInfoError, .tooShort) }
        let mono = try sideHeader(true, 0b11, 1)
        let buf9 = [UInt8](repeating: 0, count: 9)
        XCTAssertNoThrow(try parseSideInfo(mono, buf9))
        let buf8 = [UInt8](repeating: 0, count: 9 - 1)
        XCTAssertThrowsError(try parseSideInfo(mono, buf8)) { XCTAssertEqual($0 as? SideInfoError, .tooShort) }

        let buf16b = [UInt8](repeating: 0, count: 16)
        XCTAssertNoThrow(try parseSideInfo(mono, buf16b))
        XCTAssertThrowsError(try parseSideInfo(stereo, buf16b)) { XCTAssertEqual($0 as? SideInfoError, .tooShort) }
    }

    // upstream-test: src/side_info.rs::lsf_extra_trailing_bytes_ignored
    func testLsfExtraTrailingBytesIgnored() throws {
        let hdr = try sideHeader(true, 0b11, 1)
        var w = MainDataWriter()
        w.write(33, 8)
        w.writeBoolean(true)
        lsfLongGranule(&w, 5, 5, 5, 5, [5, 5, 5], 5, 5, false, false)
        var bytes = w.finish()
        let exact = try parseSideInfo(hdr, bytes)
        bytes.append(contentsOf: [0xDE, 0xAD, 0xBE, 0xEF])
        let withTail = try parseSideInfo(hdr, bytes)
        XCTAssertEqual(exact, withTail)
        XCTAssertEqual(exact.mainDataBegin, 33)
        XCTAssertEqual(exact.granules[0][0].scalefacCompress, 5)
    }

}
