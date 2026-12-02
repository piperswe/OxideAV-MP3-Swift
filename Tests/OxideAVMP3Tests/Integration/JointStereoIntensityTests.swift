import Foundation
import XCTest
@testable import OxideAVMP3

final class JointStereoIntensityTests: XCTestCase {
    private typealias P = JointStereoProbe

    // upstream-test: tests/joint_stereo_intensity_roundtrip.rs::intensity_header_and_wire_bits
    func testIntensityHeaderAndWireBits() throws {
        let frames = try EncodedFrame.walk(P.encode(P.twoTone(P.rate / 2), intensity: 11))
        XCTAssertEqual(frames.count, (P.rate / 2 + 1057 + 1151) / 1152)
        for frame in frames { P.checkHeader(frame, bits: 1) }
    }

    private func checkLongPositions(hardLeft: Bool) throws {
        let pcm = P.twoTone(P.rate / 2, low: (0.35, hardLeft ? 0 : 0.25), high: (0.48, hardLeft ? 0 : 0.12))
        let frames = try EncodedFrame.walk(P.encode(pcm, intensity: 11))
        var reservoir = Reservoir()
        let starts = [0, 4, 8, 12, 16, 20, 24, 30, 36, 44, 52, 62, 74, 90, 110, 134, 162, 196, 238, 288, 342, 418]
        for (index, frame) in frames.prefix(9).enumerated() {
            let side = frame.side
            let run = try reservoir.assemble(side.mainDataBegin, Array(frame.frame.data.dropFirst(4 + side.byteLength)))
            if index < 4 { continue }
            let factors = try decodeScalefactors(frame.header, side, run)
            var bit = 0
            for gr in 0..<side.granuleCount {
                for ch in 0..<2 {
                    let cell = side.granules[gr][ch]
                    let (a, b) = mpeg1Slen[cell.scalefacCompress]
                    let widths = [6 * a, 5 * a, 5 * b, 5 * b]
                    var part2 = 0
                    for band in widths.indices where gr == 0 || !side.scfsi[ch][band] { part2 += widths[band] }
                    var reader = MainDataReader(run, bitPosition: bit + part2)
                    let spectrum = try decodeHuffman(&reader, cell, max(0, cell.part23Length - part2), 44100, .mpeg1)
                    bit += cell.part23Length
                    if ch == 0 { continue }
                    let sf = factors.granules[gr][1].long
                    XCTAssertTrue(spectrum.dropFirst(starts[11]).allSatisfy { $0 == 0 })
                    if hardLeft {
                        XCTAssertTrue(spectrum.allSatisfy { $0 == 0 })
                        XCTAssertTrue(sf.prefix(11).allSatisfy { $0 == 7 })
                        XCTAssertTrue(sf.dropFirst(11).allSatisfy { $0 == 6 })
                    } else {
                        XCTAssertTrue(sf.dropFirst(11).allSatisfy { $0 <= 6 })
                        XCTAssertEqual(sf[15], 5)
                        let last = spectrum.prefix(starts[11]).lastIndex { $0 != 0 }
                        let firstZero = last.map { line in starts.prefix(12).firstIndex { $0 > line } ?? 11 } ?? 0
                        XCTAssertTrue(sf[firstZero..<11].allSatisfy { $0 == 7 })
                    }
                }
            }
        }
    }

    // upstream-test: tests/joint_stereo_intensity_roundtrip.rs::intensity_right_channel_scalefactors_carry_positions
    func testIntensityRightChannelScalefactorsCarryPositions() throws { try checkLongPositions(hardLeft: false) }
    // upstream-test: tests/joint_stereo_intensity_roundtrip.rs::intensity_marker_seven_fills_silent_below_bound_bands
    func testIntensityMarkerSevenFillsSilentBelowBoundBands() throws { try checkLongPositions(hardLeft: true) }

    private func checkLongImage(_ stereo: MP3StereoCoding) throws {
        let pcm = P.twoTone(P.rate)
        let bytes = try P.encode(pcm, stereo: stereo, intensity: 11)
        for frame in try EncodedFrame.walk(bytes) { P.checkHeader(frame, bits: stereo == .midSide ? 3 : 1) }
        let audio = try integrationDecode(bytes)
        let high = try P.ratio(audio, hz: 6000)
        XCTAssertTrue((3.732 * 0.75...3.732 * 1.33).contains(high), "6 kHz ratio \(high)")
        XCTAssertTrue(try (1.15...1.7).contains(P.ratio(audio, hz: 440)))
        let baseline = try integrationDecode(P.encode(pcm, stereo: stereo))
        let values = try P.psnr(pcm, audio), reference = try P.psnr(pcm, baseline)
        for (coupled, independent) in zip(values, reference) {
            XCTAssertGreaterThan(coupled, 40)
            XCTAssertGreaterThan(independent, coupled)
        }
    }

    // upstream-test: tests/joint_stereo_intensity_roundtrip.rs::intensity_self_decode_positional_fidelity_and_psnr
    func testIntensitySelfDecodePositionalFidelityAndPsnr() throws { try checkLongImage(.independent) }
    // upstream-test: tests/joint_stereo_intensity_roundtrip.rs::ms_plus_intensity_mode_extension_11_roundtrip
    func testMsPlusIntensityModeExtension11Roundtrip() throws { try checkLongImage(.midSide) }

    // upstream-test: tests/joint_stereo_intensity_roundtrip.rs::auto_intensity_picker_flips_between_11_and_01
    func testAutoIntensityPickerFlipsBetween11And01() throws {
        for sign: Float in [1, -1] {
            let pcm = P.twoTone(8 * 1152, low: (0.4, sign * 0.4), high: (0.3, 0.1))
            let frames = try EncodedFrame.walk(P.encode(pcm, stereo: .automatic(), intensity: 11))
            for (index, frame) in frames.enumerated() {
                XCTAssertEqual(frame.header.channelMode, .jointStereo)
                XCTAssertEqual(frame.header.modeExtension & 1, 1)
                if index >= 2 { XCTAssertEqual(frame.header.modeExtension, sign == 1 ? 3 : 1) }
            }
        }
    }

    // upstream-test: tests/joint_stereo_intensity_roundtrip.rs::intensity_encode_and_redecode_are_bit_exact
    func testIntensityEncodeAndRedecodeAreBitExact() throws {
        let pcm = P.twoTone(P.rate / 4)
        let bytes = try P.encode(pcm, intensity: 11)
        XCTAssertEqual(bytes, try P.encode(pcm, intensity: 11))
        XCTAssertEqual(try integrationDecode(bytes), try integrationDecode(bytes))
    }

    // upstream-test: tests/joint_stereo_intensity_roundtrip.rs::adaptive_intensity_bound_couples_low_stereo_high_tail
    func testAdaptiveIntensityBoundCouplesLowStereoHighTail() throws {
        for sign: Float in [1, -1] {
            let pcm = P.twoTone(P.rate, high: (0.3, 0.3 * sign))
            let bytes = try P.encode(pcm, intensity: 11, adaptive: 0.25)
            let audio = try integrationDecode(bytes)
            let high = try P.ratio(audio, hz: 6000)
            if sign == 1 {
                XCTAssertEqual(bytes, try P.encode(pcm, intensity: 11, adaptive: 0.25))
                for frame in try EncodedFrame.walk(bytes) { P.checkHeader(frame, bits: 1) }
                XCTAssertTrue((0.4...2.5).contains(high), "balanced high-tone ratio \(high)")
                XCTAssertTrue(try (1.15...1.7).contains(P.ratio(audio, hz: 440)))
            } else {
                XCTAssertTrue((0.5...2).contains(high), "anti-phase high-tone ratio \(high)")
            }
        }
    }

    // upstream-test: tests/joint_stereo_intensity_roundtrip.rs::external_decoders_accept_intensity_stream
    func testExternalDecodersAcceptIntensityStream() throws {
        #if os(macOS) || os(Linux)
        let tools = try BlackBoxTools(requiredPrograms: ["ffmpeg", "mpg123"])
        defer { try? tools.cleanup() }
        let mp3 = tools.file("input.mp3")
        try Data(P.encode(P.twoTone(P.rate), intensity: 11)).write(to: mp3)
        for name in ["ffmpeg", "mpg123"] {
            let arguments = name == "ffmpeg" ? ["-hide_banner", "-loglevel", "error", "-i", mp3.path, "-f", "s16le", "-"]
                                             : ["-q", "-s", mp3.path]
            let output = try tools.run(name, arguments)
            XCTAssertEqual(output.status, 0, output.diagnostic)
            let data = output.data
            XCTAssertGreaterThan(data.count, 4 * 1152, name)
            var channels = [[Int16](), [Int16]()]
            for i in stride(from: 0, to: data.count - 1, by: 2) {
                let word = UInt16(data[i]) | (UInt16(data[i + 1]) << 8)
                channels[(i / 2) % 2].append(Int16(bitPattern: word))
            }
            let high = try P.ratio(channels, hz: 6000, start: P.warmup)
            let low = try P.ratio(channels, hz: 440, start: P.warmup)
            let peak = channels.map { $0[P.warmup..<P.warmup + 8192].map(\.magnitude).max() ?? 0 }.max() ?? 0
            XCTAssertGreaterThan(peak, 1000, name)
            XCTAssertTrue((2...6).contains(high), "\(name) high-tone ratio \(high)")
            XCTAssertTrue((1.1...1.8).contains(low), "\(name) low-tone ratio \(low)")
        }
        #else
        throw XCTSkip("External decoder executables require a desktop host")
        #endif
    }
}
