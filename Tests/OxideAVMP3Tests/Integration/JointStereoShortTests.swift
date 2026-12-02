import Foundation
import XCTest
@testable import OxideAVMP3

final class JointStereoShortTests: XCTestCase {
    private typealias P = JointStereoProbe

    private func encode(_ n: Int, block: MP3BlockMode = .short, stereo: MP3StereoCoding = .independent,
                        hardLeft: Bool = false) throws -> [UInt8] {
        let pcm = P.twoTone(n, hz: 8000, high: (0.45, hardLeft ? 0 : 0.15))
        return try P.encode(pcm, stereo: stereo, intensity: 8, block: block)
    }

    private func checkHeaders(_ block: MP3BlockMode, _ stereo: MP3StereoCoding) throws {
        let frames = try EncodedFrame.walk(encode(P.rate / 2, block: block, stereo: stereo))
        XCTAssertFalse(frames.isEmpty)
        for frame in frames {
            P.checkHeader(frame, bits: stereo == .midSide ? 3 : 1)
            for row in frame.granules {
                for cell in row {
                    XCTAssertTrue(cell.windowSwitchingFlag)
                    XCTAssertEqual(cell.blockType, .short)
                    XCTAssertEqual(cell.mixedBlockFlag, block == .mixed)
                }
            }
        }
    }

    private func checkPositions(_ block: MP3BlockMode, _ stereo: MP3StereoCoding) throws {
        let bytes = try encode(P.rate / 2, block: block, stereo: stereo, hardLeft: true)
        var reservoir = Reservoir()
        for (i, frame) in try EncodedFrame.walk(bytes).prefix(9).enumerated() {
            let slot = Array(frame.frame.data.dropFirst(4 + frame.side.byteLength))
            let run = try reservoir.assemble(frame.side.mainDataBegin, slot)
            if i < 4 { continue }
            let factors = try decodeScalefactors(frame.header, frame.side, run)
            for row in factors.granules.prefix(frame.side.granuleCount) {
                let right = row[1]
                if block == .mixed { XCTAssertTrue(right.long.prefix(8).allSatisfy { $0 <= 7 }) }
                for windows in right.short.dropFirst(block == .mixed ? 3 : 0) {
                    XCTAssertTrue(windows.allSatisfy { $0 <= 7 })
                }
            }
        }
    }

    private func checkImage(_ block: MP3BlockMode, _ stereo: MP3StereoCoding) throws {
        let audio = try integrationDecode(encode(P.rate, block: block, stereo: stereo, hardLeft: true))
        XCTAssertGreaterThan(try P.ratio(audio, hz: 8000, floor: 1), 2)
        if block != .mixed { XCTAssertTrue(try (1.05...2).contains(P.ratio(audio, hz: 440, floor: 1))) }
    }

    private func checkRepeated(_ block: MP3BlockMode, _ stereo: MP3StereoCoding) throws {
        let a = try encode(P.rate / 4, block: block, stereo: stereo)
        let b = try encode(P.rate / 4, block: block, stereo: stereo)
        XCTAssertEqual(a, b)
    }

    // upstream-test: tests/short_block_intensity_roundtrip.rs::short_intensity_header_and_short_side_info
    func testShortIntensityHeaderAndShortSideInfo() throws { try checkHeaders(.short, .independent) }
    // upstream-test: tests/short_block_intensity_roundtrip.rs::short_intensity_right_channel_carries_per_window_positions
    func testShortIntensityRightChannelCarriesPerWindowPositions() throws { try checkPositions(.short, .independent) }
    // upstream-test: tests/short_block_intensity_roundtrip.rs::short_intensity_self_decode_preserves_left_image
    func testShortIntensitySelfDecodePreservesLeftImage() throws { try checkImage(.short, .independent) }
    // upstream-test: tests/short_block_intensity_roundtrip.rs::short_intensity_encode_is_bit_exact
    func testShortIntensityEncodeIsBitExact() throws { try checkRepeated(.short, .independent) }

    // upstream-test: tests/mixed_block_intensity_roundtrip.rs::mixed_intensity_header_and_mixed_side_info
    func testMixedIntensityHeaderAndMixedSideInfo() throws { try checkHeaders(.mixed, .independent) }
    // upstream-test: tests/mixed_block_intensity_roundtrip.rs::mixed_intensity_right_channel_carries_long_and_short_positions
    func testMixedIntensityRightChannelCarriesLongAndShortPositions() throws { try checkPositions(.mixed, .independent) }
    // upstream-test: tests/mixed_block_intensity_roundtrip.rs::mixed_intensity_self_decode_preserves_left_image
    func testMixedIntensitySelfDecodePreservesLeftImage() throws { try checkImage(.mixed, .independent) }
    // upstream-test: tests/mixed_block_intensity_roundtrip.rs::mixed_intensity_encode_is_bit_exact
    func testMixedIntensityEncodeIsBitExact() throws { try checkRepeated(.mixed, .independent) }

    // upstream-test: tests/ms_short_intensity_roundtrip.rs::ms_short_intensity_header_and_short_side_info
    func testMsShortIntensityHeaderAndShortSideInfo() throws { try checkHeaders(.short, .midSide) }
    // upstream-test: tests/ms_short_intensity_roundtrip.rs::ms_short_intensity_right_channel_positions_in_range
    func testMsShortIntensityRightChannelPositionsInRange() throws { try checkPositions(.short, .midSide) }
    // upstream-test: tests/ms_short_intensity_roundtrip.rs::ms_short_intensity_self_decode_preserves_image
    func testMsShortIntensitySelfDecodePreservesImage() throws { try checkImage(.short, .midSide) }
    // upstream-test: tests/ms_short_intensity_roundtrip.rs::ms_short_intensity_encode_is_bit_exact
    func testMsShortIntensityEncodeIsBitExact() throws { try checkRepeated(.short, .midSide) }

    // upstream-test: tests/ms_short_intensity_roundtrip.rs::ms_auto_short_intensity_accepted_and_bit_exact
    func testMsAutoShortIntensityAcceptedAndBitExact() throws {
        let a = try encode(P.rate / 4, stereo: .automatic())
        XCTAssertEqual(try encode(P.rate / 4, stereo: .automatic()), a)
        let frames = try EncodedFrame.walk(a)
        XCTAssertFalse(frames.isEmpty)
        for frame in frames {
            XCTAssertEqual(frame.header.channelMode, .jointStereo)
            XCTAssertTrue([1, 3].contains(frame.header.modeExtension))
        }
    }

    // upstream-test: tests/ms_short_intensity_roundtrip.rs::ms_auto_short_intensity_picker_fires_on_low_side_energy
    func testMsAutoShortIntensityPickerFiresOnLowSideEnergy() throws {
        let frames = try EncodedFrame.walk(encode(P.rate, stereo: .automatic())).dropFirst(2)
        XCTAssertFalse(frames.isEmpty)
        XCTAssertTrue(frames.contains { $0.header.modeExtension & 2 != 0 })
    }

    // upstream-test: tests/ms_short_intensity_roundtrip.rs::ms_auto_short_intensity_picker_declines_on_high_side_energy
    func testMsAutoShortIntensityPickerDeclinesOnHighSideEnergy() throws {
        let n = P.rate / 2
        let frames = try EncodedFrame.walk(encode(n, stereo: .automatic(threshold: 0)))
        for frame in frames.prefix(n / 1152) { P.checkHeader(frame, bits: 1) }
    }
}
