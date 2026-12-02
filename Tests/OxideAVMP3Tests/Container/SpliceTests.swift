import Foundation
import XCTest
@testable import OxideAVMP3

final class SpliceTests: XCTestCase {
    private struct Shape: Equatable {
        let rate: Int
        let channels: Int
    }

    private struct Segment {
        let name: String
        let data: Data
        let shape: Shape
        let count: Int
    }

    private let rates = [48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000].map { "raw_\($0).mp3" }
    private var segments: [String: Segment] = [:]
    private var standalonePCM: [String: [MP3PCMFrame]] = [:]

    override func setUpWithError() throws {
        let directory = try XCTUnwrap(Bundle.module.resourceURL).appendingPathComponent("Fixtures/splice")
        let manifest = try String(contentsOf: directory.appendingPathComponent("manifest.txt"), encoding: .utf8)
        for line in manifest.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            XCTAssertEqual(fields.count, 4)
            let name = String(fields[0])
            let shape = try Shape(rate: XCTUnwrap(Int(fields[1])), channels: XCTUnwrap(Int(fields[2])))
            let count = try XCTUnwrap(Int(fields[3]))
            let data = try Data(contentsOf: directory.appendingPathComponent(name))
            segments[name] = Segment(name: name, data: data, shape: shape, count: count)
        }
    }

    private func segment(_ name: String) throws -> Segment {
        try XCTUnwrap(segments[name], name)
    }

    private func packets(_ demuxer: MP3Demuxer) -> [MP3Packet] {
        var packets = [MP3Packet]()
        while let packet = demuxer.nextPacket() { packets.append(packet) }
        XCTAssertNil(demuxer.nextPacket())
        return packets
    }

    private func checkTimeline(_ demuxer: MP3Demuxer, _ packets: [MP3Packet], _ context: String) {
        var next: Int64 = 0
        for packet in packets {
            XCTAssertEqual(packet.pts, next, context)
            XCTAssertEqual(packet.dts, packet.pts, context)
            XCTAssertGreaterThan(packet.duration, 0, context)
            XCTAssertEqual(packet.timeBaseDenominator, demuxer.sampleRate, context)
            next = packet.pts + packet.duration
        }
        XCTAssertEqual(demuxer.durationSamples, next, context)
    }

    private func decode(_ packets: [MP3Packet]) throws -> (audio: [MP3PCMFrame], events: [Shape]) {
        let decoder = MP3Decoder()
        var audio = [MP3PCMFrame]()
        var events = [Shape]()
        func drain() throws {
            while true {
                do {
                    switch try decoder.receiveFrame() {
                    case .audio(let frame): audio.append(frame)
                    case .streamParameters(let format): events.append(Shape(rate: format.sampleRate, channels: format.channels))
                    }
                } catch MP3DecoderError.needMore { return }
                catch MP3DecoderError.endOfStream { return }
            }
        }
        for packet in packets {
            try decoder.sendPacket(packet)
            try drain()
        }
        decoder.flush()
        try drain()
        return (audio, events)
    }

    @discardableResult
    private func checkFraming(_ names: [String]) throws -> (packets: [MP3Packet], segments: [Segment]) {
        let all = try names.map(segment)
        let headers = try all.map { try MP3FrameHeader.parse($0.data) }
        let layer = try XCTUnwrap(headers.first).layer
        let count = headers.prefix(while: { $0.layer == layer }).count
        let sameLayer = Array(all.prefix(count))
        let joined = Data(sameLayer.flatMap(\.data))
        let demuxer = try MP3Demuxer(data: Data(all.flatMap(\.data)))
        let context = names.joined(separator: "+")
        XCTAssertEqual(demuxer.layer, layer, context)
        XCTAssertEqual(demuxer.layer.codecID, layer.codecID, context)
        XCTAssertEqual(demuxer.layerChangeOffset, count < all.count ? joined.count : nil, context)

        var ticks: Int64 = 0
        var frames = 0
        let common: Int64 = 14_112_000
        for (segment, header) in zip(sameLayer, headers) {
            let walk = Array(MP3FrameWalker(segment.data))
            XCTAssertEqual(walk.reduce(0) { $0 + $1.data.count }, segment.data.count, segment.name)
            XCTAssertEqual(walk.count, segment.count, segment.name)
            XCTAssertEqual(header.sampleRate, segment.shape.rate, segment.name)
            frames += walk.count
            ticks += Int64(walk.count * header.samplesPerFrame) * (common / Int64(header.sampleRate))
        }
        let output = packets(demuxer)
        XCTAssertEqual(output.count, frames, context)
        XCTAssertEqual(demuxer.audioFrameCount, frames, context)
        XCTAssertTrue(joined.elementsEqual(output.flatMap(\.data)), context)
        XCTAssertEqual(demuxer.sampleRate, headers[0].sampleRate, context)
        checkTimeline(demuxer, output, context)
        XCTAssertEqual(demuxer.durationSamples, ticks * Int64(headers[0].sampleRate) / common, context)
        let switches = zip(headers.prefix(count), headers.prefix(count).dropFirst()).filter {
            $0.version != $1.version || $0.sampleRate != $1.sampleRate
        }
        XCTAssertEqual(demuxer.framingSwitchCount, switches.count, context)
        return (output, sameLayer)
    }

    private func checkSplice(_ names: [String]) throws {
        let (frames, segments) = try checkFraming(names)
        let decoded = try decode(frames)
        let shapes = segments.map(\.shape)
        let changes = zip(shapes, shapes.dropFirst()).filter { $0 != $1 }.map { $1 }
        let context = names.joined(separator: "+")
        XCTAssertEqual(decoded.events, changes, context)
        XCTAssertEqual(decoded.audio.count, frames.count, context)
        XCTAssertEqual(decoded.audio.map(\.pts), frames.map { Optional($0.pts) }, context)
        var offset = 0
        for (i, segment) in segments.enumerated() {
            if standalonePCM[segment.name] == nil {
                let single = try decode(packets(MP3Demuxer(data: segment.data)))
                XCTAssertTrue(single.events.isEmpty, segment.name)
                standalonePCM[segment.name] = single.audio
            }
            let single = try XCTUnwrap(standalonePCM[segment.name])
            XCTAssertEqual(single.count, segment.count, segment.name)
            let fresh = i == 0 || shapes[i - 1] != shapes[i]
            for k in single.indices.dropFirst(fresh ? 0 : 1) {
                let frame = try XCTUnwrap(decoded.audio.dropFirst(offset + k).first)
                XCTAssertTrue(frame.planes == single[k].planes, "\(context), segment \(i), frame \(k)")
            }
            offset += single.count
        }
    }

    // upstream-test: tests/demuxer_splice.rs::every_sample_rate_pair
    func testEverySampleRatePair() throws {
        for a in rates {
            for b in rates where a != b { try checkSplice([a, b]) }
        }
    }

    // upstream-test: tests/demuxer_splice.rs::chain_through_every_rate
    func testChainThroughEveryRate() throws {
        let sequence = rates + ["raw_8000_mono.mp3", "raw_22050_mono.mp3", "raw_44100_mono.mp3"]
        try checkSplice(sequence + sequence)
    }

    // upstream-test: tests/demuxer_splice.rs::channel_mode_and_bitrate_switches
    func testChannelModeAndBitrateSwitches() throws {
        try checkSplice(["raw_44100.mp3", "raw_44100_mono.mp3", "raw_44100_lr.mp3", "raw_44100_128k.mp3",
                         "raw_44100_vbr.mp3", "raw_44100_mono.mp3", "raw_44100.mp3"])
        try checkSplice(["raw_22050.mp3", "raw_22050_mono.mp3", "raw_8000_mono.mp3"])
        try checkSplice(["raw_44100_vbr.mp3", "raw_32000.mp3", "raw_44100_vbr.mp3"])
    }

    // upstream-test: tests/demuxer_splice.rs::layer_switches
    func testLayerSwitches() throws {
        try checkFraming(["raw_48000.mp3", "raw_l2_48000.mp2", "raw_8000.mp3", "raw_l2_22050.mp2",
                          "raw_22050.mp3", "raw_l2_48000.mp2"])
        for a in rates {
            try checkFraming([a, "raw_l2_48000.mp2", a])
            try checkFraming(["raw_l2_22050.mp2", a, "raw_l2_22050.mp2"])
        }
        let result = try checkFraming(["raw_l2_48000.mp2", "raw_l2_22050.mp2", "raw_l2_48000.mp2", "raw_44100.mp3"])
        XCTAssertTrue(result.packets.allSatisfy(\.isKeyframe))
    }

    // upstream-test: tests/demuxer_splice.rs::rate_drop_after_44100_keeps_every_frame
    func testRateDropAfter44100KeepsEveryFrame() throws {
        let first = try segment("raw_44100.mp3")
        for name in ["raw_32000.mp3", "raw_22050.mp3"] {
            let second = try segment(name)
            let frames = try packets(MP3Demuxer(data: first.data + second.data))
            XCTAssertEqual(frames.count, first.count + second.count, name)
            XCTAssertEqual(try decode(frames).events, [Shape(rate: second.shape.rate, channels: 2)], name)
        }
    }

    // upstream-test: tests/demuxer_splice.rs::free_format_segments
    func testFreeFormatSegments() throws {
        let parts = try ["raw_44100.mp3", "raw_44100_128k.mp3", "raw_22050.mp3", "raw_48000.mp3",
                         "raw_8000.mp3", "raw_44100.mp3"].map(segment)
        var joined = Data()
        for (i, part) in parts.enumerated() {
            var data = part.data
            if i != 3 {
                var pos = 0
                for frame in MP3FrameWalker(part.data) {
                    XCTAssertEqual(frame.offset, pos)
                    data[pos + 2] &= 0x0f
                    pos += frame.data.count
                }
            }
            joined.append(data)
        }
        let demuxer = try MP3Demuxer(data: joined)
        XCTAssertTrue(try MP3FrameHeader.parse(joined).isFreeFormat)
        let frames = packets(demuxer)
        XCTAssertEqual(frames.count, parts.reduce(0) { $0 + $1.count })
        XCTAssertTrue(joined.elementsEqual(frames.flatMap(\.data)))
        checkTimeline(demuxer, frames, "free format")

        let table = try MP3Demuxer(data: Data(parts.flatMap(\.data)))
        let expected = try decode(packets(table))
        let actual = try decode(frames)
        XCTAssertEqual(actual.audio.count, expected.audio.count)
        for (index, pair) in zip(actual.audio, expected.audio).enumerated() {
            XCTAssertTrue(pair.0.planes == pair.1.planes, "free-format frame \(index)")
        }
        XCTAssertEqual(actual.events.count, 4)
    }

    // upstream-test: tests/demuxer_splice.rs::tagged_files_concatenated
    func testTaggedFilesConcatenated() throws {
        let parts = try ["tagged_44100.mp3", "tagged_32000_vbr.mp3", "tagged_22050_mono.mp3", "tagged_44100.mp3"].map(segment)
        var expected = [[UInt8]]()
        for part in parts {
            let demuxer = try MP3Demuxer(data: part.data)
            XCTAssertNotNil(demuxer.xing, part.name)
            XCTAssertTrue(demuxer.tags.id3v2Present && demuxer.tags.id3v1Present, part.name)
            let frames = packets(demuxer)
            XCTAssertEqual(frames.count, part.count, part.name)
            expected += frames.map(\.data)
        }
        let joined = try MP3Demuxer(data: Data(parts.flatMap(\.data)))
        let first = try MP3Demuxer(data: parts[0].data)
        XCTAssertEqual(joined.xing?.frames, first.xing?.frames)
        let frames = packets(joined)
        XCTAssertEqual(frames.count, expected.count)
        XCTAssertTrue(frames.map(\.data) == expected)
        checkTimeline(joined, frames, "tagged")
        XCTAssertEqual(try decode(frames).events, [Shape(rate: 32000, channels: 2), Shape(rate: 22050, channels: 1),
                                                   Shape(rate: 44100, channels: 2)])
        XCTAssertGreaterThan(joined.durationMicroseconds, first.durationMicroseconds * 3)
    }

    private func junk(_ length: Int, seed: UInt32) throws -> Data {
        let headers = try rates.map { try segment($0).data.prefix(4) }
        var state = seed
        var bytes = Data()
        while bytes.count < length {
            state = state &* 1_664_525 &+ 1_013_904_223
            switch state >> 29 {
            case 0, 1: bytes.append(0xff)
            case 2: bytes.append(headers[Int(state >> 8) % headers.count])
            default: bytes.append(UInt8(truncatingIfNeeded: state >> 16))
            }
        }
        return bytes.prefix(length)
    }

    // upstream-test: tests/demuxer_splice.rs::resync_through_junk_between_switching_segments
    func testResyncThroughJunkBetweenSwitchingSegments() throws {
        let pairs = [("raw_44100.mp3", "raw_8000.mp3"), ("raw_8000.mp3", "raw_48000.mp3"),
                     ("raw_22050.mp3", "raw_32000.mp3"), ("raw_44100_vbr.mp3", "raw_11025.mp3")]
        for (k, pair) in pairs.enumerated() {
            let (a, b) = try (segment(pair.0).data, segment(pair.1).data)
            for (j, length) in [1, 3, 37, 400, 2000].enumerated() {
                let bytes = try a + junk(length, seed: UInt32(k * 10 + j + 1)) + b
                let demuxer = try MP3Demuxer(data: bytes)
                let frames = packets(demuxer)
                XCTAssertTrue((a + b).elementsEqual(frames.flatMap(\.data)), "\(pair), \(length) junk bytes")
                checkTimeline(demuxer, frames, "junk")
            }
        }
    }

    // upstream-test: tests/demuxer_splice.rs::seek_across_switches
    func testSeekAcrossSwitches() throws {
        let parts = try (rates + ["raw_44100_mono.mp3", "raw_44100_vbr.mp3", "raw_8000_mono.mp3"]).map(segment)
        let joined = Data(parts.flatMap(\.data))
        let reference = try packets(MP3Demuxer(data: joined))
        let demuxer = try MP3Demuxer(data: joined)
        let targets = Array(reference.flatMap { [$0.pts, $0.pts + $0.duration / 2, $0.pts + $0.duration - 1] }.reversed())
        let third = targets.count / 3
        for target in targets.dropFirst(third) + targets.prefix(third) {
            let start = try XCTUnwrap(reference.lastIndex { $0.pts <= target })
            XCTAssertEqual(try demuxer.seek(to: target), reference[start].pts)
            for expected in reference[start...].prefix(3) {
                let actual = try XCTUnwrap(demuxer.nextPacket())
                XCTAssertEqual(actual.pts, expected.pts)
                XCTAssertTrue(actual.data == expected.data, "seek to \(target)")
            }
        }
        XCTAssertEqual(try demuxer.seek(to: demuxer.durationSamples + 10_000), demuxer.durationSamples)
        XCTAssertNil(demuxer.nextPacket())
        XCTAssertEqual(try demuxer.seek(to: 0), 0)
        XCTAssertEqual(demuxer.nextPacket()?.data, reference.first?.data)
    }

    // upstream-test: tests/demuxer_splice.rs::truncated_frame_before_switch
    func testTruncatedFrameBeforeSwitch() throws {
        let pairs = [("raw_44100.mp3", "raw_8000.mp3"), ("raw_8000.mp3", "raw_48000.mp3"),
                     ("raw_44100_vbr.mp3", "raw_44100_mono.mp3"), ("raw_22050.mp3", "raw_22050.mp3"),
                     ("raw_l2_48000.mp2", "raw_24000.mp3")]
        var coincident = 0
        for pair in pairs {
            let (a, b) = try (segment(pair.0).data, segment(pair.1).data)
            let first = Array(MP3FrameWalker(a)), second = Array(MP3FrameWalker(b))
            let last = try XCTUnwrap(first.last)
            let layer = try XCTUnwrap(first.first).header.layer
            for cut in [1, 17, last.data.count / 2, last.data.count - 5] {
                let joined = a.dropLast(cut) + b
                let demuxer = try MP3Demuxer(data: joined)
                let frames = packets(demuxer)
                var expected = first.dropLast().map { Array($0.data) }
                var start = 0
                if let index = second.firstIndex(where: { $0.offset == cut }) {
                    coincident += 1
                    expected.append(Array(joined[last.offset..<a.count]))
                    start = index
                }
                expected += second.dropFirst(start).prefix(while: { $0.header.layer == layer }).map { Array($0.data) }
                XCTAssertTrue(frames.map(\.data) == expected, "\(pair), cut \(cut)")
                checkTimeline(demuxer, frames, "cut")
            }
        }
        XCTAssertEqual(coincident, 2)
    }
}
