import XCTest
@testable import OxideAVMP3

final class LSFAutomaticBlockTests: XCTestCase {
    private func clicks(_ rate: Int, period: Int, carrier: Bool = false) -> [Int16] {
        var pcm = (0..<rate).map { i -> Int16 in
            guard carrier else { return 0 }
            let t = Float(i) / Float(rate)
            return Int16(sin(2 * Float.pi * 50 * t) * 0.05 * Float(Int16.max))
        }
        for start in stride(from: period, to: rate - 64, by: period) {
            for j in 0..<64 { pcm[start + j] = Int16(clamping: Int(pcm[start + j]) + (j % 2 == 0 ? 30000 : -30000)) }
        }
        return pcm
    }

    private func auto(_ pcm: [Int16], rate: Int = 22050, bitrate: Int = 64, mixed: Double? = nil,
                      stereo: MP3StereoCoding? = nil) throws -> [EncodedFrame] {
        var settings = EncoderConfig(sampleRate: rate, bitrateKbps: bitrate, channelMode: stereo == nil ? .mono : .stereo)
        settings.blockMode = .automatic(threshold: 10, mixedThreshold: mixed)
        settings.stereo = stereo ?? .independent
        let encoder = try MP3Encoder(settings: settings)
        XCTAssertEqual(encoder.settings.blockMode, settings.blockMode)
        try encoder.pushSamples(pcm)
        let bytes = try encoder.finish()
        let frames = try EncodedFrame.walk(bytes)
        XCTAssertFalse(frames.isEmpty)
        for frame in frames {
            XCTAssertTrue(frame.header.version.isLSF)
            XCTAssertEqual(frame.side.granuleCount, 1)
            for gc in frame.granules[0] {
                if gc.shortBlock { XCTAssertFalse(gc.preflag) }
                XCTAssertTrue(gc.subblockGain.allSatisfy { (0...7).contains($0) })
            }
        }
        let planes = try integrationDecode(bytes)
        XCTAssertEqual(planes.count, stereo == nil ? 1 : 2)
        XCTAssertTrue(planes.allSatisfy { !$0.isEmpty })
        return frames
    }

    // upstream-test: tests/lsf_auto_block_type_roundtrip.rs::lsf_auto_block_type_on_pure_sine_stays_long
    func testSineStaysLong() throws {
        let frames = try auto(integrationSine(11025, rate: 22050))
        XCTAssertTrue(frames.allSatisfy { !$0.granules[0][0].windowSwitchingFlag && $0.granules[0][0].blockType == .long })
    }

    // upstream-test: tests/lsf_auto_block_type_roundtrip.rs::lsf_auto_block_type_on_click_train_engages_short
    func testClicksSwitchToShort() throws {
        let frames = try auto(clicks(22050, period: 3300))
        XCTAssertTrue(frames.contains { $0.granules[0][0].shortBlock })
    }

    // upstream-test: tests/lsf_auto_block_type_roundtrip.rs::lsf_auto_block_type_with_mixed_click_train_engages_short
    func testMixedClicksSwitchToShort() throws {
        let frames = try auto(clicks(24000, period: 3300), rate: 24000, mixed: 0.5)
        XCTAssertTrue(frames.contains { $0.granules[0][0].shortBlock })
    }

    private func demotion(_ rate: Int, _ bitrate: Int, _ period: Int) throws {
        let frames = try auto(clicks(rate, period: period, carrier: true), rate: rate, bitrate: bitrate, mixed: 8)
        XCTAssertTrue(frames.contains { $0.granules[0][0].shortBlock })
        XCTAssertTrue(frames.allSatisfy { !$0.granules[0][0].mixedBlockFlag })
    }

    // upstream-test: tests/lsf_auto_block_type_roundtrip.rs::lsf_auto_mixed_demotes_to_pure_short_on_the_wire
    func testMixedDemotion() throws { try demotion(22050,64,3300) }

    // upstream-test: tests/lsf_auto_block_type_roundtrip.rs::mpeg25_8k_auto_mixed_accepted_and_demotes_to_pure_short
    func test8000MixedDemotion() throws { try demotion(8000,32,1200) }

    // upstream-test: tests/lsf_auto_block_type_roundtrip.rs::lsf_auto_block_type_independent_stereo_roundtrips
    func testIndependentChannels() throws {
        let right = integrationSine(22050, rate: 22050, frequencies: [660], amplitude: 0.45)
        let pcm = lsfStereoPCM(clicks(22050, period: 3300), right)
        let frames = try auto(pcm, bitrate: 128, stereo: .independent)
        XCTAssertTrue(frames.contains { $0.granules[0].contains { $0.shortBlock } })
    }

    // upstream-test: tests/lsf_auto_block_type_roundtrip.rs::lsf_auto_block_type_ms_stereo_agrees_per_granule
    func testMidSideAgreesPerGranule() throws {
        let right = integrationSine(22050, rate: 22050, frequencies: [550], amplitude: 0.4)
        let pcm = lsfStereoPCM(clicks(22050, period: 3300), right)
        let frames = try auto(pcm, bitrate: 128, stereo: .midSide)
        XCTAssertTrue(frames.contains { $0.granules[0][0].shortBlock })
        for frame in frames {
            let channels = frame.granules[0]
            XCTAssertEqual(channels[0].blockType, channels[1].blockType)
            XCTAssertEqual(channels[0].windowSwitchingFlag, channels[1].windowSwitchingFlag)
        }
    }
}
