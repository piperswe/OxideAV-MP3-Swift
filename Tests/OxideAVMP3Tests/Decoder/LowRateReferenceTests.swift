import Foundation
import XCTest
@testable import OxideAVMP3

private enum LowRateSource {
    case upstream, bundled
}

private struct LowRateFixture {
    let name: String
    let version: MPEGVersion
    let sampleRate: Int
    let channels: Int

    static let stereo = LowRateFixture(name: "mpeg2-22050-64kbps", version: .mpeg2, sampleRate: 22_050, channels: 2)
    static let mono = LowRateFixture(name: "mpeg25-11025-32kbps", version: .mpeg25, sampleRate: 11_025, channels: 1)

    func file(_ ext: String, from source: LowRateSource) throws -> Data {
        switch source {
        case .upstream:
            guard let root = ProcessInfo.processInfo.environment["OXIDEAV_MP3_CORPUS"], !root.isEmpty else {
                throw XCTSkip("Set OXIDEAV_MP3_CORPUS to run the original layer3-\(name) fixture.")
            }
            let dir = URL(fileURLWithPath: root).appendingPathComponent("layer3-" + name)
            let url = dir.appendingPathComponent(ext == "mp3" ? "input.mp3" : "expected.wav")
            do {
                return try Data(contentsOf: url)
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
                throw XCTSkip("Original low-rate corpus file is unavailable at \(url.path)")
            }
        case .bundled:
            let base = try XCTUnwrap(Bundle.module.resourceURL).appendingPathComponent("Fixtures/reference_pcm")
            return try Data(contentsOf: base.appendingPathComponent(name + "." + ext))
        }
    }

    func packets(from source: LowRateSource) throws -> [[UInt8]] {
        let data = try file("mp3", from: source)
        // Start the frame walker after any synchsafe ID3v2 tag.
        var start = 0
        if data.count >= 10, data.prefix(3) == Data("ID3".utf8) {
            start = 10 + data[6..<10].reduce(0) { ($0 << 7) + Int($1 & 0x7f) }
        }
        let packets = try decoderPackets(Data(data.dropFirst(start)))
        let h = try MP3FrameHeader.parse(XCTUnwrap(packets.first))
        XCTAssertEqual(h.version, version)
        XCTAssertEqual(h.sampleRate, sampleRate)
        XCTAssertEqual(h.channels, channels)
        return packets
    }

    func referencePlanes(from source: LowRateSource) throws -> [[Float]] {
        let data = try file("wav", from: source)
        func word(_ at: Int) -> UInt16 {
            UInt16(data[at]) | (UInt16(data[at+1]) << 8)
        }
        func dword(_ at: Int) -> Int {
            Int(word(at)) | (Int(word(at+2)) << 16)
        }
        guard data.count > 44, data.prefix(4) == Data("RIFF".utf8),
              data[8..<12] == Data("WAVE".utf8) else { throw IntegrationFailure("Invalid reference WAV") }
        var cursor = 12
        var formatSeen = false
        while cursor + 8 <= data.count {
            let id = String(decoding: data[cursor..<cursor+4], as: UTF8.self)
            let size = dword(cursor+4)
            cursor += 8
            guard size <= data.count - cursor else { throw IntegrationFailure("Truncated WAV chunk") }
            if id == "fmt " {
                guard size >= 16 else { throw IntegrationFailure("Incomplete WAV format") }
                XCTAssertEqual(word(cursor), 1)
                XCTAssertEqual(Int(word(cursor+2)), channels)
                XCTAssertEqual(dword(cursor+4), sampleRate)
                XCTAssertEqual(word(cursor+14), 16)
                formatSeen = true
            }
            if id == "data" {
                guard formatSeen, size.isMultiple(of: 2 * channels) else {
                    throw IntegrationFailure("Invalid PCM geometry")
                }
                var planes = Array(repeating: [Float](), count: channels)
                for frame in stride(from: cursor, to: cursor + size, by: 2 * channels) {
                    for ch in 0..<channels {
                        planes[ch].append(Float(Int16(bitPattern: word(frame + 2 * ch))) / 32768)
                    }
                }
                return planes
            }
            cursor += size + (size % 2)
        }
        throw IntegrationFailure("Missing WAV samples")
    }
}

private func alignedError(reference a: [Float], decoded b: [Float], anchor: Int, window: Int) -> (lag: Int, ncc: Double, nrmse: Double) {
    let x = a.map(Double.init)
    let y = b.map(Double.init)
    var best = (lag: 0, ncc: -Double.infinity)
    x.withUnsafeBufferPointer { xp in
        y.withUnsafeBufferPointer { yp in
            for lag in (-6 * 576)...(6 * 576) {
                let lo = max(anchor, -lag)
                let hi = min(anchor + window, x.count, y.count - lag)
                guard hi - lo > 1000 else { continue }
                var dot = 0.0, xx = 0.0, yy = 0.0
                for i in lo..<hi {
                    let l = xp[i], r = yp[i + lag]
                    dot += l * r
                    xx += l * l
                    yy += r * r
                }
                let ncc = dot / max(sqrt(xx) * sqrt(yy), 1e-30)
                if ncc > best.ncc { best = (lag, ncc) }
            }
        }
    }
    let first = max(2 * 576, -best.lag)
    let last = min(x.count - 2 * 576, y.count - best.lag)
    guard last - first > 1000 else {
        XCTFail("Insufficient aligned PCM overlap")
        return (best.lag, best.ncc, .infinity)
    }
    var power = 0.0, error = 0.0
    for i in first..<last {
        let d = x[i] - y[i + best.lag]
        power += x[i] * x[i]
        error += d * d
    }
    return (best.lag, best.ncc, sqrt(error / max(power, 1e-30)))
}

final class LowRateReferenceTests: XCTestCase {
    private func compareReference(_ fixture: LowRateFixture, from source: LowRateSource) throws {
        let stereo = fixture.channels == 2
        let packets = try fixture.packets(from: source)
        let actual = try decoderDirectPlanes(packets, channels: fixture.channels, skipInfoCarrier: true)
        let reference = try fixture.referencePlanes(from: source)
        XCTAssertGreaterThan(actual[0].count, stereo ? 10_000 : 4_000)
        var lags = [Int]()
        for ch in 0..<fixture.channels {
            let result = alignedError(reference: reference[ch], decoded: actual[ch],
                                      anchor: (stereo ? 4 : 3) * 576, window: (stereo ? 16 : 8) * 576)
            XCTAssertGreaterThan(result.ncc, 0.999)
            XCTAssertLessThan(result.nrmse, stereo ? 0.01 : 0.005)
            lags.append(result.lag)
        }
        if stereo { XCTAssertEqual(lags[0], lags[1]) } else { XCTAssertEqual(lags, [1105]) }
    }

    private func compareMonoPacketDecoder(from source: LowRateSource) throws {
        let packets = try LowRateFixture.mono.packets(from: source)
        let direct = try decoderDirectPlanes(packets, channels: 1, skipInfoCarrier: true)[0].map(pcmFloatToInt16)
        let decoder = try MP3Decoder(sampleRate: 11025, channels: 1)
        let packetPCM = try decoderCollectedPlanes(packets, channels: 1, decoder: decoder)[0]
        XCTAssertEqual(packetPCM.count, direct.count + 576)
        XCTAssertEqual(Array(packetPCM.dropFirst(576)), direct)
    }

    private func compareStereoPacketDecoder(_ decoder: MP3Decoder, from source: LowRateSource) throws {
        let packets = try LowRateFixture.stereo.packets(from: source)
        let reference = try decoderDirectPlanes(packets, channels: 2).map { $0.map(pcmFloatToInt16) }
        XCTAssertGreaterThan(reference[0].count, 1024)
        var planes = [[Int16](), [Int16]()]
        for (index, bytes) in packets.enumerated() {
            try decoder.sendPacket(.init(data: bytes, pts: Int64(index * 576), duration: 576, timeBaseDenominator: 22050))
            for record in try decoderDrain(decoder) {
                guard case let .audio(frame) = record.event else { return XCTFail("Expected audio") }
                XCTAssertEqual(frame.planes.map(\.count), [576, 576])
                for ch in 0..<2 { planes[ch] += frame.planes[ch] }
            }
        }
        decoder.flush()
        XCTAssertTrue(try decoderDrain(decoder).isEmpty)
        XCTAssertEqual(planes, reference)
    }

    // upstream-test: tests/lsf_reference_pcm.rs::lsf_fixture_decode_tracks_reference_pcm
    func testOriginalStereoReferencePCM() throws {
        try compareReference(.stereo, from: .upstream)
    }

    // upstream-test: tests/mpeg25_reference_pcm.rs::mpeg25_11025_fixture_decode_tracks_reference_pcm
    func testOriginalMonoReferencePCM() throws {
        try compareReference(.mono, from: .upstream)
    }

    // upstream-test: tests/mpeg25_reference_pcm.rs::mpeg25_11025_trait_decoder_matches_direct_chain
    func testOriginalMonoPacketDecoder() throws {
        try compareMonoPacketDecoder(from: .upstream)
    }

    // upstream-test: tests/decoder_trait_lsf_roundtrip.rs::trait_decode_lsf_stereo_fixture_matches_direct_chain_byte_exact
    func testOriginalStereoPacketDecoder() throws {
        try compareStereoPacketDecoder(MP3Decoder(sampleRate: 22050, channels: 2), from: .upstream)
    }

    // upstream-test: tests/decoder_trait_lsf_roundtrip.rs::registry_built_decoder_handles_lsf_stereo_packets
    func testOriginalStereoRegistryDecoder() throws {
        try compareStereoPacketDecoder(MP3Registry().makeDecoder(sampleRate: 22050, channels: 2), from: .upstream)
    }

    func testBundledStereoReferencePCM() throws {
        try compareReference(.stereo, from: .bundled)
    }

    func testBundledMonoReferencePCM() throws {
        try compareReference(.mono, from: .bundled)
    }

    func testBundledMonoPacketDecoder() throws {
        try compareMonoPacketDecoder(from: .bundled)
    }

    func testBundledStereoPacketDecoder() throws {
        try compareStereoPacketDecoder(MP3Decoder(sampleRate: 22050, channels: 2), from: .bundled)
    }

    func testBundledStereoRegistryDecoder() throws {
        try compareStereoPacketDecoder(MP3Registry().makeDecoder(sampleRate: 22050, channels: 2), from: .bundled)
    }
}
