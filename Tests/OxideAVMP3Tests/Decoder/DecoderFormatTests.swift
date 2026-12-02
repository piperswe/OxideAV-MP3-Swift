import Foundation
import XCTest
@testable import OxideAVMP3

struct DecoderTrace {
    let event: MP3DecodeEvent
    let format: MP3PCMFormat
    let generation: UInt64
}

func decoderFixture(_ directory: String, _ name: String) throws -> Data {
    let url = try XCTUnwrap(Bundle.module.resourceURL).appendingPathComponent("Fixtures")
        .appendingPathComponent(directory).appendingPathComponent(name + ".mp3")
    return try Data(contentsOf: url)
}

/// Walk the raw file, including information frames, as upstream FrameWalker does.
func decoderPackets(_ data: Data) throws -> [[UInt8]] {
    let bytes = [UInt8](data)
    var start = 0
    var packets = [[UInt8]]()
    while start <= bytes.count - 4 {
        guard let header = try? MP3FrameHeader.parse(bytes[start..<(start + 4)]) else {
            start += 1
            continue
        }
        guard let length = header.frameLength, length <= bytes.count - start else { break }
        packets.append(Array(bytes[start..<(start + length)]))
        start += length
    }
    return packets
}

func decoderDrain(_ decoder: MP3Decoder) throws -> [DecoderTrace] {
    var observations = [DecoderTrace]()
    while true {
        do {
            let event = try decoder.receiveFrame()
            observations.append(DecoderTrace(event: event, format: try XCTUnwrap(decoder.outputParameters),
                                             generation: decoder.outputParametersGeneration))
        } catch MP3DecoderError.endOfStream { return observations }
          catch MP3DecoderError.needMore { return observations }
    }
}

func decoderTrace(_ packets: [[UInt8]], interleaved: Bool = true) throws -> [DecoderTrace] {
    let decoder = MP3Decoder()
    var out = [DecoderTrace]()
    for packet in packets {
        try decoder.sendFrameBytes(packet)
        if interleaved { out += try decoderDrain(decoder) }
    }
    decoder.flush()
    out += try decoderDrain(decoder)
    return out
}

final class DecoderFormatTests: XCTestCase {
    private let fixtures = [
        ("mpeg1_44100_stereo", 44_100, 2, 1152), ("mpeg1_32000_mono", 32_000, 1, 1152),
        ("mpeg2_22050_stereo", 22_050, 2, 576), ("mpeg2_16000_mono", 16_000, 1, 576),
        ("mpeg25_11025_mono", 11_025, 1, 576), ("mpeg25_8000_stereo", 8_000, 2, 576)
    ]
    private let chain = [
        ("joint_44100", 44_100, 2), ("mono_44100", 44_100, 1), ("mono_22050", 22_050, 1),
        ("vbr_48000", 48_000, 2), ("stereo_44100", 44_100, 2)
    ]

    private func stream(_ name: String) throws -> [[UInt8]] {
        try decoderPackets(decoderFixture("stream_params", name))
    }

    private func standalone(_ name: String) throws -> [[[Int16]]] {
        try decoderTrace(stream(name)).map {
            guard case let .audio(frame) = $0.event else { throw MP3DecoderError.unsupportedLayer }
            return frame.planes
        }
    }

    private func segments(_ trace: [DecoderTrace]) -> [[[[Int16]]]] {
        var result = [[[[Int16]]]]([[]])
        var previous: MP3PCMFormat?
        var afterEvent = false
        var generation = UInt64(0)
        for observation in trace {
            switch observation.event {
            case let .streamParameters(parameters):
                XCTAssertFalse(afterEvent)
                XCTAssertNotNil(previous)
                XCTAssertEqual(parameters, observation.format)
                XCTAssertEqual(parameters.sampleFormat, .int16Planar)
                XCTAssertNotEqual(parameters, previous)
                generation += 1
                XCTAssertEqual(observation.generation, generation)
                afterEvent = true
                result.append([])
            case let .audio(frame):
                XCTAssertEqual(observation.generation, generation)
                XCTAssertEqual(frame.format, observation.format)
                XCTAssertEqual(frame.planes.count, frame.format.channels)
                if !afterEvent, let previous { XCTAssertEqual(frame.format, previous) }
                previous = frame.format
                afterEvent = false
                result[result.count - 1].append(frame.planes)
            }
        }
        XCTAssertFalse(afterEvent)
        return result
    }

    // upstream-test: tests/output_params.rs::every_mpeg_version_and_mode_matches_ffprobe
    func testEveryMPEGVersionAndModeMatchesFFprobe() throws {
        for (name, rate, channels, _) in fixtures {
            let packets = try decoderPackets(decoderFixture("output_params", name))
            XCTAssertGreaterThanOrEqual(packets.count, 4)
            let decoder = try MP3Decoder(sampleRate: 48_000, channels: 1)
            XCTAssertNil(decoder.outputParameters)
            try decoder.sendFrameBytes(XCTUnwrap(packets.first))
            let early = try XCTUnwrap(decoder.outputParameters)
            XCTAssertEqual(early.sampleRate, rate)
            XCTAssertEqual(early.channels, channels)
            XCTAssertEqual(early.layout, channels == 1 ? .mono : .stereo)
            XCTAssertEqual(early.sampleFormat, .int16Planar)
            let trace = try decoderTrace(packets)
            XCTAssertEqual(trace.count, packets.count)
            for obs in trace {
                XCTAssertEqual(obs.format, early)
                XCTAssertEqual(obs.generation, 0)
                guard case let .audio(frame) = obs.event else { return XCTFail("unexpected format change") }
                XCTAssertEqual(frame.planes.count, channels)
                XCTAssertTrue(frame.planes.allSatisfy { $0.count == frame.sampleCount })
            }
        }
    }

    // upstream-test: tests/output_params.rs::frame_lengths_follow_the_version
    func testFrameLengthsFollowVersion() throws {
        for (name, _, _, samples) in fixtures {
            let out = try decoderTrace(decoderPackets(decoderFixture("output_params", name)))
            for obs in out {
                guard case let .audio(frame) = obs.event else { return XCTFail("unexpected format change") }
                XCTAssertEqual(frame.sampleCount, samples, name)
            }
        }
    }

    // upstream-test: tests/output_params.rs::chained_streams_bump_the_generation_at_the_first_new_frame
    func testChainedStreamsBumpGenerationOnFirstNewFrame() throws {
        let decoder = MP3Decoder()
        var last = -1
        var generation = UInt64(0)
        for i in [0, 2, 4, 1, 1, 5, 0] {
            let (name, rate, channels, _) = fixtures[i]
            if last != -1 && last != i { generation += 1 }
            last = i
            let packets = try decoderPackets(decoderFixture("output_params", name))
            for packet in packets {
                let before = decoder.outputParameters
                let previous = decoder.outputParametersGeneration
                try decoder.sendFrameBytes(packet)
                if let before { XCTAssertEqual(decoder.outputParameters, before) }
                XCTAssertEqual(decoder.outputParametersGeneration, previous)
                let traces = try decoderDrain(decoder)
                XCTAssertFalse(traces.isEmpty)
                for o in traces {
                    XCTAssertEqual(o.format.sampleRate, rate)
                    XCTAssertEqual(o.format.channels, channels)
                    XCTAssertEqual(o.generation, generation)
                }
            }
        }
        XCTAssertEqual(generation, 5)
        let before = decoder.outputParameters
        decoder.reset()
        XCTAssertEqual(decoder.outputParameters, before)
        try decoder.sendFrameBytes(XCTUnwrap(decoderPackets(decoderFixture("output_params", fixtures[3].0)).first))
        let first = try XCTUnwrap(decoderDrain(decoder).first)
        XCTAssertEqual(first.generation, generation + 1)
        XCTAssertEqual(first.format.sampleRate, 16_000)
    }

    // upstream-test: tests/stream_params.rs::constant_streams_have_no_event
    func testConstantStreamsHaveNoEvent() throws {
        for (name, _, _) in chain {
            let trace = try decoderTrace(stream(name))
            XCTAssertGreaterThanOrEqual(trace.count, 8)
            XCTAssertTrue(trace.allSatisfy { if case .audio = $0.event { return true }; return false })
        }
    }

    // upstream-test: tests/stream_params.rs::vbr_bitrate_changes_are_not_a_shape_change
    func testVBRBitrateChanges() throws {
        let frames = try stream("vbr_48000")
        XCTAssertGreaterThanOrEqual(Set(frames.map { $0[2] >> 4 }).count, 3)
        let trace = try decoderTrace(frames)
        XCTAssertEqual(segments(trace).count, 1)
        for item in trace {
            XCTAssertEqual(item.generation, 0)
            XCTAssertEqual(item.format.sampleRate, 48_000)
            XCTAssertEqual(item.format.layout, .stereo)
        }
    }

    // upstream-test: tests/stream_params.rs::free_format_frames_are_not_a_shape_change
    func testFreeFormatFramesKeepShape() throws {
        var frames = try stream("joint_44100")
        for i in stride(from: 1, to: frames.count, by: 2) { frames[i][2] &= 0x0f }
        XCTAssertEqual(frames[1][2] >> 4, 0)
        XCTAssertEqual(segments(try decoderTrace(frames)), [try standalone("joint_44100")])
    }

    // upstream-test: tests/stream_params.rs::stereo_joint_stereo_switch_is_not_a_change
    func testStereoJointStereoSwitchKeepsLayout() throws {
        let frames = try stream("joint_44100") + stream("stereo_44100") + stream("joint_44100")
        XCTAssertTrue(Set(frames.map { $0[3] >> 6 }).isSuperset(of: [0, 1]))
        XCTAssertEqual(segments(try decoderTrace(frames)).count, 1)
    }

    // upstream-test: tests/stream_params.rs::concatenated_files_announce_each_change_once
    func testConcatenatedFilesAnnounceEachChangeOnce() throws {
        let frames = try chain.flatMap { try stream($0.0) }
        let expected = try chain.map { try standalone($0.0) }
        for interleaved in [true, false] {
            let trace = try decoderTrace(frames, interleaved: interleaved)
            XCTAssertEqual(segments(trace), expected)
            let formats = trace.compactMap { item -> MP3PCMFormat? in
                if case let .streamParameters(f) = item.event { return f }; return nil
            }
            XCTAssertEqual(formats.map(\.sampleRate), chain.dropFirst().map { $0.1 })
            XCTAssertEqual(formats.map(\.channels), chain.dropFirst().map { $0.2 })
            XCTAssertEqual(trace.last?.generation, UInt64(chain.count - 1))
        }
    }

    // upstream-test: tests/stream_params.rs::stereo_dual_channel_switch_follows_the_layout
    func testDualChannelSwitchChangesLayout() throws {
        let stereo = try stream("stereo_44100")
        XCTAssertTrue(stereo.allSatisfy { $0[3] >> 6 == 0 && $0[1] & 1 == 1 })
        let dual = stereo.map { bytes in
            var packet = bytes
            packet[3] = (packet[3] & 0x3f) | 0x80
            return packet
        }
        let trace = try decoderTrace(stereo + dual)
        let clips = segments(trace)
        XCTAssertEqual(clips.count, 2)
        XCTAssertEqual(clips.first, clips.last)
        XCTAssertEqual(trace.last?.format.channels, 2)
        XCTAssertEqual(trace.last?.format.layout, .dualChannel)
    }

    // upstream-test: tests/stream_params.rs::reset_announces_a_new_shape_only
    func testResetAnnouncesNewShapeOnly() throws {
        let decoder = MP3Decoder()
        let mono = try stream("mono_22050")
        var trace = [DecoderTrace]()
        for p in mono { try decoder.sendFrameBytes(p); trace += try decoderDrain(decoder) }
        decoder.reset()
        for p in mono.dropFirst(3) { try decoder.sendFrameBytes(p); trace += try decoderDrain(decoder) }
        try decoder.sendFrameBytes(mono[4])
        decoder.reset()
        for p in try stream("joint_44100") { try decoder.sendFrameBytes(p) }
        decoder.flush()
        trace += try decoderDrain(decoder)
        let clips = segments(trace)
        XCTAssertEqual(clips.count, 2)
        XCTAssertEqual(clips.last, try standalone("joint_44100"))
        XCTAssertEqual(decoder.outputParametersGeneration, 1)
    }

    // upstream-test: tests/stream_params.rs::consumer_watch_sees_each_change_once
    func testConsumerWatchSeesEachChangeOnce() throws {
        var previous: UInt64?
        var observed: MP3PCMFormat?
        var events = 0
        var changes = 0
        for entry in try decoderTrace(chain.flatMap { try stream($0.0) }) {
            if case let .streamParameters(format) = entry.event {
                events += 1
                XCTAssertNotEqual(observed, format)
            }
            if previous != entry.generation {
                changes += 1
                previous = entry.generation
                observed = entry.format
            }
        }
        XCTAssertEqual(events, chain.count - 1)
        XCTAssertEqual(changes, chain.count)
        XCTAssertEqual(observed?.sampleRate, 44_100)
    }
}
