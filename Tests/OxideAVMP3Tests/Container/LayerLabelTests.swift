#if os(macOS) || os(Linux)
import Foundation
import XCTest
@testable import OxideAVMP3

final class LayerLabelTests: XCTestCase {
    private func check(_ path: URL, tools: BlackBoxTools, layer: MPEGLayer, samplesPerFrame: Int64) throws {
        let label = path.lastPathComponent
        func probe(_ fields: String, _ format: String) throws -> String {
            let output = try tools.run("ffprobe", ["-v", "error", "-select_streams", "a:0", "-count_packets",
                                                   "-show_entries", fields, "-of", format, path.path])
            guard output.status == 0 else { throw IntegrationFailure("\(label): \(output.diagnostic)") }
            return String(decoding: output.data, as: UTF8.self)
        }
        var fields = [String: String]()
        for line in try probe("stream=codec_name,sample_rate,channels,nb_read_packets,time_base",
                              "default=noprint_wrappers=1").split(separator: "\n") {
            let pair = line.split(separator: "=", maxSplits: 1)
            if pair.count == 2 { fields[String(pair[0])] = String(pair[1]) }
        }
        let rate = try XCTUnwrap(fields["sample_rate"].flatMap(Int.init))
        let channels = try XCTUnwrap(fields["channels"].flatMap(Int.init))
        let packets = try XCTUnwrap(fields["nb_read_packets"].flatMap(Int.init))
        let timeBase = try XCTUnwrap(fields["time_base"])
        XCTAssertTrue(timeBase.hasPrefix("1/"), label)
        let denominator = try XCTUnwrap(Int64(timeBase.dropFirst(2)))
        guard denominator > 0 else { throw IntegrationFailure("\(label): invalid ffprobe time base \(timeBase)") }
        let durations = try probe("packet=duration", "csv=p=0")
        let ticks = durations.split(separator: "\n").compactMap { line in
            Int64(line.trimmingCharacters(in: CharacterSet(charactersIn: ", ")))
        }.reduce(0, +)
        let scaled = ticks * Int64(rate)
        XCTAssertEqual(scaled % denominator, 0, label)

        let bytes = try Data(contentsOf: path)
        XCTAssertEqual(MP3Demuxer.probe(bytes, fileExtension: path.pathExtension), 100, label)
        XCTAssertGreaterThanOrEqual(MP3Demuxer.probe(bytes), 75, label)
        let registry = MP3Registry()
        let format = try XCTUnwrap(registry.formatName(fileExtension: path.pathExtension))
        let demuxer = try registry.openDemuxer(format: format, data: bytes)
        let expectedID = layer == .layerII ? "mp2" : "mp3"
        XCTAssertEqual(fields["codec_name"], expectedID, label)
        XCTAssertEqual(demuxer.layer.codecID, expectedID, label)
        XCTAssertEqual(demuxer.layer.waveFormat, layer == .layerII ? 0x50 : 0x55, label)
        XCTAssertEqual(demuxer.sampleRate, rate, label)
        XCTAssertEqual(demuxer.channels, channels, label)
        var count = 0
        var total: Int64 = 0
        while let packet = demuxer.nextPacket() {
            let header = try MP3FrameHeader.parse(packet.data)
            XCTAssertEqual(header.layer, layer, label)
            XCTAssertEqual(header.frameLength, packet.data.count, label)
            XCTAssertEqual(packet.timeBaseDenominator, rate, label)
            XCTAssertEqual(packet.pts, total, label)
            XCTAssertEqual(packet.duration, samplesPerFrame, label)
            if layer != .layerIII { XCTAssertTrue(packet.isKeyframe, label) }
            count += 1
            total += packet.duration
        }
        XCTAssertEqual(count, packets, label)
        XCTAssertEqual(total, scaled / denominator, label)
        XCTAssertEqual(demuxer.durationSamples, total, label)
        XCTAssertEqual(Int64(count) * samplesPerFrame, total, label)

        let direct = try MP3Demuxer(contentsOf: path)
        XCTAssertEqual(direct.layer, layer, label)
        XCTAssertNil(direct.layerChangeOffset, label)
        XCTAssertEqual(direct.audioFrameCount, packets, label)
        let target = total / 2
        let landed = try direct.seek(to: target)
        XCTAssertLessThanOrEqual(landed, target, label)
        XCTAssertLessThan(target - landed, samplesPerFrame, label)
        XCTAssertEqual(landed % samplesPerFrame, 0, label)
        XCTAssertEqual(direct.nextPacket()?.pts, landed, label)
    }

    // upstream-test: tests/layer_labels.rs::layer_two_files_are_announced_as_mp2
    func testLayerTwoFilesAreAnnouncedAsMP2() throws {
        let tools = try BlackBoxTools(requiredPrograms: ["ffmpeg", "ffprobe"])
        defer { try? tools.cleanup() }
        let matrix = [(48000, [64, 96, 192], [128, 192, 384]), (44100, [56, 96, 160], [112, 192, 320]),
                      (32000, [32, 80, 192], [96, 160, 256]), (24000, [8, 64, 160], [32, 64, 160]),
                      (22050, [16, 48, 128], [24, 64, 144]), (16000, [24, 56, 112], [40, 80, 160])]
        var cells = 0
        for (rate, mono, stereo) in matrix {
            for (channels, bitrates) in [(1, mono), (2, stereo)] {
                for bitrate in bitrates {
                    let path = tools.file("l2_\(rate)_\(channels)_\(bitrate).mp2")
                    let encoded = try tools.run("ffmpeg", ["-y", "-v", "error", "-f", "lavfi", "-i",
                        "sine=f=440:d=1.3:r=\(rate)", "-ac", String(channels), "-ar", String(rate),
                        "-c:a", "mp2", "-b:a", "\(bitrate)k", path.path])
                    guard encoded.status == 0 else { continue }
                    try check(path, tools: tools, layer: .layerII, samplesPerFrame: 1152)
                    cells += 1
                }
            }
        }
        print("Layer II: checked \(cells) of 36 FFmpeg files")
        XCTAssertGreaterThanOrEqual(cells, 30, "FFmpeg generated \(cells) of 36 matrix cells")
    }

    // upstream-test: tests/layer_labels.rs::layer_three_files_are_announced_as_mp3
    func testLayerThreeFilesAreAnnouncedAsMP3() throws {
        let tools = try BlackBoxTools(requiredPrograms: ["ffmpeg", "ffprobe", "lame"])
        defer { try? tools.cleanup() }
        for (rate, samplesPerFrame, bitrate) in [(44100, 1152, "128"), (22050, 576, "64"), (8000, 576, "32")] {
            for mode in ["m", "j"] {
                let wav = tools.file("input.wav")
                let path = tools.file("l3_\(rate)_\(mode).mp3")
                let source = try tools.run("ffmpeg", ["-y", "-v", "error", "-f", "lavfi", "-i",
                    "sine=f=440:d=1.3:r=\(rate)", "-ac", mode == "m" ? "1" : "2", "-c:a", "pcm_s16le", wav.path])
                XCTAssertEqual(source.status, 0, source.diagnostic)
                let encoded = try tools.run("lame", ["--quiet", "-t", "-m", mode, "-b", bitrate, "--resample",
                                                    String(Double(rate) / 1000), wav.path, path.path])
                XCTAssertEqual(encoded.status, 0, encoded.diagnostic)
                try check(path, tools: tools, layer: .layerIII, samplesPerFrame: Int64(samplesPerFrame))
            }
        }
    }
}
#endif
