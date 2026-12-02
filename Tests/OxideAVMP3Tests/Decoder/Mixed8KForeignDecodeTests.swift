import Foundation
import XCTest
@testable import OxideAVMP3

/// Isolate one transmitted spectral line in the MPEG-2.5 mixed block region.
final class Mixed8KForeignDecodeTests: XCTestCase {
    private func level(line: Int, gain: Int = 200, compress: Int = 0,
                       band: Int? = nil, subblock: Int = 0) throws -> Double {
        let header = try makeSilentHeader(sampleRate: 8000, bitrateKbps: 64, mode: .mono)
        var side = silentSideInfo(header)
        var gc = GranuleChannel()
        gc.windowSwitchingFlag = true
        gc.blockType = .short
        gc.mixedBlockFlag = true
        gc.globalGain = gain
        gc.scalefacCompress = compress
        gc.scalefacScale = compress != 0
        gc.tableSelect = [13, 13, 0]
        gc.subblockGain = [0, subblock, 0]
        gc.bigValues = line / 2 + 1
        side.granules[0][0] = gc
        var sf = ScaleFactors()
        if let band { sf.long[band] = 3 }
        var data = GranuleChannelData()
        data.lines[line] = 1
        data.bigPairs = gc.bigValues
        let main = try assembleMainData(header, &side, [[sf]], [[data]])
        var packet = writeHeader(header) + (try writeSideInfo(side, version: header.version, channels: 1)) + main.bytes
        let length = try XCTUnwrap(header.frameLength)
        XCTAssertLessThanOrEqual(packet.count, length)
        packet += Array(repeating: 0, count: length - packet.count)
        var stream = Data()
        for _ in 0..<24 { stream.append(contentsOf: packet) }
        let samples = try MP3Decoder.decode(data: stream).flatMap { $0.planes[0] }
        let sum = samples.reduce(0.0) { $0 + pow(Double($1) / 32768.0, 2) }
        return sqrt(sum / Double(max(1, samples.count)))
    }

    // upstream-test: tests/mixed_8k_foreign_decode.rs::foreign_8k_mixed_lines_36_to_72_render_nonsilent
    func testMixedNonSilent() throws {
        XCTAssertTrue((0.09..<0.16).contains(try level(line: 24)))
        for i in [36, 40, 44, 48, 56, 64, 80] {
            XCTAssertTrue((0.05..<0.09).contains(try level(line: i)), "line \(i)")
        }
    }

    // upstream-test: tests/mixed_8k_foreign_decode.rs::foreign_8k_mixed_lines_36_to_72_use_long_scalefactor_bands
    func testLongScalefactors() throws {
        let base40 = try level(line: 40, compress: 160)
        let base64 = try level(line: 64, compress: 160)
        XCTAssertLessThan(abs((try level(line: 40, compress: 160, band: 3)) / base40 - 0.125), 0.01)
        XCTAssertLessThan(abs((try level(line: 64, compress: 160, band: 3)) / base64 - 1), 0.01)
        XCTAssertLessThan(abs((try level(line: 64, compress: 160, band: 5)) / base64 - 0.125), 0.01)
    }

    // upstream-test: tests/mixed_8k_foreign_decode.rs::foreign_8k_mixed_subblock_gain_scope
    func testSubblockGain() throws {
        for i in [40, 58] {
            let ratio = try level(line: i, subblock: 7) / level(line: i)
            XCTAssertLessThan(abs(ratio - 1), 0.01)
        }
        let ratio = try level(line: 84, gain: 210, subblock: 2) / level(line: 84, gain: 210)
        XCTAssertLessThan(abs(ratio - 0.0625), 0.005)
    }
}
