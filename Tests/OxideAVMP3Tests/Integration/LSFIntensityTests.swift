import XCTest
@testable import OxideAVMP3

final class LSFIntensityTests: XCTestCase {
    private func configuration(_ rate: Int = 22050, _ bitrate: Int = 128, band: Int = 11, ms: Bool = false) -> EncoderConfig {
        var settings = EncoderConfig(sampleRate: rate, bitrateKbps: bitrate, channelMode: .stereo)
        settings.intensityStartBand = band
        settings.stereo = ms ? .midSide : .independent
        return settings
    }

    private func pair(_ n: Int, _ frequency: Float, _ left: Float, _ right: Float,
                      rate: Int = 22050) -> ([Int16], [Int16]) {
        (integrationSine(n, rate: rate, frequencies: [frequency], amplitude: left),
         integrationSine(n, rate: rate, frequencies: [frequency], amplitude: right))
    }

    private func twoTones(_ low: ([Int16], [Int16]), _ high: ([Int16], [Int16])) -> ([Int16], [Int16]) {
        func combine(_ a: [Int16], _ b: [Int16]) -> [Int16] {
            zip(a,b).map { Int16(clamping: Int($0) + Int($1)) }
        }
        return (combine(low.0, high.0), combine(low.1, high.1))
    }

    // upstream-test: tests/lsf_intensity_roundtrip.rs::lsf_intensity_constructors_arm_state
    func testConstructors() throws {
        XCTAssertEqual(try MP3Encoder(settings: configuration()).settings.intensityStartBand, 11)
        XCTAssertEqual(try MP3Encoder(settings: configuration(band: 8, ms: true)).settings.intensityStartBand, 8)
        for band in [0,21] { XCTAssertThrowsError(try MP3Encoder(settings: configuration(band: band))) }
    }

    // upstream-test: tests/lsf_intensity_roundtrip.rs::lsf_intensity_wire_layout
    func testWireLayout() throws {
        let (left,right) = pair(11025, 6000, 0.48, 0.12)
        let bytes = try integrationEncode(lsfStereoPCM(left,right), with: configuration())
        let frames = try EncodedFrame.walk(bytes)
        XCTAssertGreaterThan(frames.count, 10)
        for frame in frames {
            XCTAssertEqual(frame.header.version, .mpeg2)
            XCTAssertEqual(frame.header.channelMode, .jointStereo)
            XCTAssertEqual(frame.header.modeExtension & 1, 1)
            XCTAssertEqual(frame.side.granuleCount, 1)
            let gc = frame.granules[0][1]
            XCTAssertEqual(gc.scalefacCompress, 258)
            let params = lsfScaleParams(gc.scalefacCompress, gc.blockType, gc.mixedBlockFlag, true)
            XCTAssertEqual(params.slen, [3,3,3,0])
            XCTAssertEqual(params.nrOfSfb, [7,7,7,0])
            XCTAssertFalse(params.intensityScale)
        }
    }

    // upstream-test: tests/lsf_intensity_roundtrip.rs::lsf_intensity_self_decode_roundtrip
    func testSelfDecode() throws {
        let (left,right) = twoTones(pair(22050,440,0.30,0.28), pair(22050,6000,0.30,0.08))
        let bytes = try integrationEncode(lsfStereoPCM(left,right), with: configuration())
        let planes = try integrationDecode(bytes)
        XCTAssertEqual(planes.count, 2)
        assertEncoderPSNR(left, try XCTUnwrap(planes.first), above: 18, minimumCount: 4096)
    }

    // upstream-test: tests/lsf_intensity_roundtrip.rs::lsf_intensity_deterministic
    func testDeterminism() throws {
        let (left,right) = pair(11025,5000,0.45,0.15)
        let pcm = lsfStereoPCM(left,right)
        let bytes = try integrationEncode(pcm, with: configuration())
        XCTAssertEqual(try integrationEncode(pcm, with: configuration()), bytes)
        XCTAssertEqual(try integrationDecode(bytes), try integrationDecode(bytes))
    }

    // upstream-test: tests/lsf_intensity_roundtrip.rs::lsf_ms_intensity_combined_roundtrip
    func testMidSideAndIntensity() throws {
        let (left,right) = twoTones(pair(22050,330,0.40,0.36), pair(22050,7000,0.25,0.06))
        let bytes = try integrationEncode(lsfStereoPCM(left,right), with: configuration(band: 8, ms: true))
        for frame in try EncodedFrame.walk(bytes) {
            XCTAssertEqual(frame.header.version, .mpeg2)
            XCTAssertEqual(frame.header.modeExtension, 3)
        }
        assertEncoderPSNR(left, try XCTUnwrap(integrationDecode(bytes).first), above: 15)
    }

    // upstream-test: tests/lsf_intensity_roundtrip.rs::mpeg25_intensity_roundtrip
    func testMPEG25() throws {
        let (left,right) = pair(11025,3000,0.45,0.12,rate: 11025)
        let bytes = try integrationEncode(lsfStereoPCM(left,right), with: configuration(11025,32))
        for frame in try EncodedFrame.walk(bytes) {
            XCTAssertEqual(frame.header.version, .mpeg25)
            XCTAssertEqual(frame.header.modeExtension & 1, 1)
        }
        let planes = try integrationDecode(bytes)
        XCTAssertEqual(planes.count, 2)
        XCTAssertTrue(planes.allSatisfy { $0.count > 8192 })
    }
}
