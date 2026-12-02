#if os(macOS) || os(Linux)
import Foundation
import XCTest
@testable import OxideAVMP3

private enum EncoderVerdict { case passed, split, contested, unavailable }

private struct EncodeCell {
    let label: String
    var config: EncoderConfig

    static func matrix() -> [Self] {
        var cells = [Self]()
        let auto = MP3StereoCoding.automatic(threshold: 0.5)
        let modes: [(String, ChannelMode, MP3StereoCoding)] = [
            ("mono", .mono, .independent), ("stereo", .stereo, .independent),
            ("dual", .dualChannel, .independent), ("ms", .jointStereo, .midSide),
            ("joint-auto", .jointStereo, auto),
        ]
        func add(_ rate: Int, _ br: Int, _ name: String, _ mode: ChannelMode, _ stereo: MP3StereoCoding,
                 configure: (inout EncoderConfig) -> Void = { _ in }) {
            var config = EncoderConfig(sampleRate: rate, bitrateKbps: br, channelMode: mode)
            config.stereo = stereo
            config.infoFrameEnabled = true
            configure(&config)
            cells.append(Self(label: "enc-\(rate)-\(br)k-\(name)", config: config))
        }
        for rate in MatrixAudio.rates {
            for br in MatrixAudio.ladder(rate) {
                for (name, mode, stereo) in modes { add(rate, br, name, mode, stereo) }
            }
        }
        let options: [(String, (inout EncoderConfig) -> Void)] = [
            ("crc", { $0.crcEnabled = true }),
            ("short", { $0.blockMode = .short }),
            ("mixed", { $0.blockMode = .mixed }),
            ("auto", { $0.blockMode = .automatic(threshold: 4, mixedThreshold: nil) }),
            ("auto-mixed", { $0.blockMode = .automatic(threshold: 4, mixedThreshold: 0.5) }),
            ("scfsi", { $0.scfsiReuse = true }),
            ("crc+auto", { $0.crcEnabled = true; $0.blockMode = .automatic(threshold: 4, mixedThreshold: nil) }),
        ]
        for (rate, br) in [(44100,128),(48000,192),(22050,64),(12000,32),(11025,32),(8000,24)] {
            for (name, configure) in options {
                for (prefix, mode, stereo) in [modes[0], modes[1], modes[4]] {
                    add(rate, br, prefix + "-" + name, mode, stereo, configure: configure)
                }
            }
            for (prefix, mode, stereo) in modes.prefix(2) {
                add(rate, br, prefix + "-tiq", mode, stereo) { $0.thresholdInQuiet = true }
                add(rate, br, prefix + "-outer", mode, stereo) { $0.outerLoopThreshold = 1e-6 }
                for preset in [QualityPreset.fast,.standard,.high,.transparent] {
                    add(rate, br, prefix + "-new-preset-" + preset.rawValue, mode, stereo) { $0.qualityPreset = preset }
                }
                add(rate, br, prefix + "-model2-blocks", mode, stereo) { $0.qualityPreset = .high; $0.blockMode = .model2 }
                add(rate, br, prefix + "-vbr", mode, stereo) { $0.vbr = (rate >= 32000 ? 32 : 8)...br }
            }
            for start in [4,12,18] {
                for (name, stereo) in [("is", MP3StereoCoding.independent), ("ms-is", .midSide),
                                       ("auto-is", auto), ("auto-is-adaptive", .independent)] {
                    add(rate, br, name + String(start), .jointStereo, stereo) {
                        $0.intensityStartBand = start
                        if name == "auto-is-adaptive" { $0.intensityAutoThreshold = 0.25 }
                    }
                }
                for (name, configure) in [options[1], options[3]] {
                    add(rate, br, "ms-is\(start)-\(name)", .jointStereo, .midSide) {
                        $0.intensityStartBand = start
                        configure(&$0)
                    }
                }
            }
        }
        return cells
    }

    func compare(index: Int, tools: BlackBoxTools) throws -> EncoderVerdict {
        let encoder: MP3Encoder
        do { encoder = try MP3Encoder(settings: config) }
        catch MP3EncoderError.invalidConfiguration { return .unavailable }
        let channels = config.channelMode.channels
        let n = config.sampleRate + 1234 + index % 577
        let pcm = MatrixAudio.material(rate: config.sampleRate, channels: channels, samples: n, seed: index)
        try encoder.pushSamples(pcm)
        let bytes = try encoder.finish()
        try Data(bytes).write(to: tools.file("input.mp3"))
        let demux = try MP3Demuxer(data: Data(bytes))
        let (audio, width) = try MatrixAudio.ours(bytes)
        let delay = Int(demux.encoderDelaySamples ?? 0) + 529
        guard demux.trimmedDurationSamples == Int64(n), width == channels, audio.count >= (delay+n)*width else {
            throw IntegrationFailure("Encoded stream has incorrect duration or channel count")
        }
        let trimmed = Array(audio[(delay * width)..<((delay + n) * width)])
        var decodes = [[Double]](), differences = [AudioDifference]()
        for tool in ["mpg123","ffmpeg"] {
            let (decoded, diagnostic) = try tools.decode(tool, channels: width, gapless: true)
            if diagnostic.contains("is not implemented") { continue }
            guard diagnostic.isEmpty else { throw IntegrationFailure("\(tool): \(diagnostic)") }
            guard decoded.count == n * width,
                  let difference = AudioDifference.measure(trimmed, decoded, channels: width, lag: 0, from: 0, to: n)
            else { throw IntegrationFailure("\(tool): incorrect gapless length") }
            decodes.append(decoded)
            differences.append(difference)
        }
        guard !decodes.isEmpty else { throw IntegrationFailure("No external decoder accepted this configuration") }
        var verdict = EncoderVerdict.passed
        if differences.contains(where: { !$0.acceptable }) {
            guard decodes.count == 2,
                  let split = AudioDifference.measure(decodes[0], decodes[1], channels: width, lag: 0, from: 0, to: n),
                  split.maximum > 2 else { throw IntegrationFailure("PCM mismatch \(differences)") }
            verdict = differences.contains(where: \.acceptable) ? .split : .contested
            print("\(label): \(verdict), differences \(differences)")
        }
        let input = pcm.map(Double.init)
        func error(_ lag: Int) -> Double {
            AudioDifference.measure(trimmed, input, channels: width, lag: lag, from: 8, to: n-8)?.rms ?? .infinity
        }
        let aligned = error(0)
        for lag in [-2,-1,1,2] where error(lag) < aligned {
            throw IntegrationFailure("PCM offset by \(lag) samples")
        }
        return verdict
    }
}

final class EncoderBlackBoxTests: XCTestCase {
    // upstream-test: tests/blackbox_matrix.rs::own_streams_decode_on_the_black_box_decoders
    func testOwnStreamsDecodeOnTheBlackBoxDecoders() throws {
        let tools = try BlackBoxTools()
        defer { try? tools.cleanup() }
        let filter = ProcessInfo.processInfo.environment["OXIDEAV_MP3_MATRIX_ONLY"]
        let all = EncodeCell.matrix()
        XCTAssertEqual(all.count, 960)
        let cases = all.filter { filter == nil || $0.label.contains(filter!) }
        var passed = 0, split = 0, contested = 0, unavailable = 0
        for (index, cell) in cases.enumerated() {
            do {
                switch try cell.compare(index: index, tools: tools) {
                case .passed: passed += 1
                case .split: split += 1
                case .contested: contested += 1
                case .unavailable: unavailable += 1
                }
            }
            catch { XCTFail("\(cell.label): \(error)") }
        }
        XCTAssertGreaterThan(passed + split + contested, 0)
        print("Encoder black-box matrix \(cases.count) configurations: \(passed) agree, \(split) split, \(contested) contested, \(unavailable) unavailable.")
    }
    // upstream-test: tests/blackbox_matrix.rs::registry_path_streams_decode_on_the_black_box_decoders
    func testRegistryStreamsDecodeOnTheBlackBoxDecoders() throws {
        let tools = try BlackBoxTools()
        defer { try? tools.cleanup() }
        let registry = MP3Registry()
        for rate in MatrixAudio.rates {
            for channels in 1...2 {
                let br = rate >= 32000 ? 128 : 64
                let n = rate + 777
                let samples = MatrixAudio.material(rate: rate, channels: channels, samples: n, seed: rate + channels)
                let encoder = try registry.makeEncoder(sampleRate: rate, channels: channels, bitrate: br * 1000)
                let muxer = try registry.makeMuxer()
                try muxer.writeHeader()
                let header = try makeSilentHeader(sampleRate: rate, bitrateKbps: br, mode: channels == 1 ? .mono : .stereo)
                func drain() throws {
                    while true {
                        do { try muxer.writePacket(encoder.receivePacket()) }
                        catch MP3EncoderError.needMore { return }
                        catch MP3EncoderError.endOfStream { return }
                    }
                }
                for start in stride(from: 0, to: n, by: 4096) {
                    let planes = (0..<channels).map { ch in
                        (start..<min(start+4096, n)).map { samples[$0 * channels + ch] }
                    }
                    try encoder.sendFrame(.audio(.init(format: .init(header), pts: nil, planes: planes)))
                    try drain()
                }
                try encoder.flush()
                try drain()
                let data = try muxer.finish()
                try data.write(to: tools.file("input.mp3"))
                let (ours, width) = try MatrixAudio.ours(Array(data))
                XCTAssertEqual(width, channels)
                XCTAssertGreaterThanOrEqual(ours.count / channels, n+1057)
                let raw = try tools.decode("mpg123", channels: channels, gapless: false)
                XCTAssertEqual(raw.samples.count, ours.count)
                let m = try XCTUnwrap(AudioDifference.measure(ours, raw.samples, channels: channels,
                                                              lag: 0, from: 0, to: raw.samples.count / channels))
                XCTAssertTrue(m.acceptable, "\(rate) Hz mpg123: \(m)")
                XCTAssertTrue(try tools.decode("mpg123", channels: channels, gapless: true).diagnostic.isEmpty)
                let ffmpeg = try tools.decode("ffmpeg", channels: channels, gapless: true)
                XCTAssertTrue(ffmpeg.diagnostic.isEmpty, ffmpeg.diagnostic)
                let lag = AudioDifference.bestLag(ours, ffmpeg.samples, channels: channels, span: 2904)
                let f = try XCTUnwrap(AudioDifference.measure(ours, ffmpeg.samples, channels: channels,
                                                             lag: lag, from: 0, to: ffmpeg.samples.count / channels))
                XCTAssertTrue(f.acceptable, "\(rate) Hz ffmpeg: \(f)")
            }
        }
    }
}
#endif
