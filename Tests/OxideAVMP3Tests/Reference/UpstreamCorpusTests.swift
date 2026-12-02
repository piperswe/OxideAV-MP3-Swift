import Foundation
import XCTest
@testable import OxideAVMP3

private let upstreamRecordings = [
    ("layer3-cbr-320kbps-stereo-44100", 2, 44100),
    ("layer3-intensity-stereo-44100-low", 2, 44100),
    ("layer3-joint-stereo-44100-128kbps", 2, 44100),
    ("layer3-mixed-block-flag", 2, 44100),
    ("layer3-mono-44100-128kbps", 1, 44100),
    ("layer3-mono-44100-64kbps-short", 1, 44100),
    ("layer3-mpeg2-22050-64kbps", 2, 22050),
    ("layer3-mpeg25-11025-32kbps", 1, 11025),
    ("layer3-ms-stereo-44100-128kbps", 2, 44100),
    ("layer3-padding-byte-cycle", 1, 44100),
    ("layer3-stereo-32000-128kbps", 2, 32000),
    ("layer3-stereo-44100-128kbps", 2, 44100),
    ("layer3-stereo-48000-128kbps", 2, 48000),
    ("layer3-vbr-q5-stereo-44100", 2, 44100),
    ("layer3-with-id3v2-tag", 2, 44100),
    ("layer3-with-xing-vbri-tag", 2, 44100),
]

private func corpusRoot(_ variable: String) throws -> URL {
    guard let path = ProcessInfo.processInfo.environment[variable] else {
        throw XCTSkip("Set \(variable) to run this documentation corpus.")
    }
    return URL(fileURLWithPath: path)
}

private struct CorpusTrace {
    let demuxer: MP3Demuxer
    let rows: [String]

    init(_ root: URL, _ name: String) throws {
        let url = root.appendingPathComponent(name)
        demuxer = try MP3Demuxer(contentsOf: url.appendingPathComponent("input.mp3"))
        rows = try String(contentsOf: url.appendingPathComponent("trace.txt"), encoding: .utf8)
            .components(separatedBy: .newlines)
    }

    func fields(_ type: String, _ key: String) -> [String] {
        rows.filter { $0.hasPrefix(type + "\t") }.compactMap { row in
            row.split(separator: "\t").first { $0.hasPrefix(key + "=") }.map { String($0.dropFirst(key.count + 1)) }
        }
    }

    var offsets: [Int] {
        fields("HEADER", "offset").compactMap { Int($0.replacingOccurrences(of: "0x", with: ""), radix: 16) }
    }

    func checkPackets() {
        var observed = [Int]()
        var lastPTS: Int64 = -1
        while let packet = demuxer.nextPacket() {
            XCTAssertGreaterThan(packet.pts, lastPTS)
            lastPTS = packet.pts
            observed.append(packet.offset)
        }
        XCTAssertFalse(observed.isEmpty)
        XCTAssertEqual(observed, Array(offsets.dropFirst(demuxer.xing == nil ? 0 : 1)))
    }

    func checkXing() throws {
        let tag = try XCTUnwrap(demuxer.xing)
        func field(_ key: String) throws -> String { try XCTUnwrap(fields("XING_HEADER", key).first) }
        XCTAssertEqual(tag.id.rawValue, try field("tag"))
        XCTAssertEqual(tag.flags, try UInt32(field("flags").replacingOccurrences(of: "0x", with: ""), radix: 16))
        if tag.flags & 1 != 0 { XCTAssertEqual(tag.frames, try UInt32(field("frames"))) }
        if tag.flags & 2 != 0 { XCTAssertEqual(tag.bytes, try UInt32(field("bytes"))) }
        if tag.flags & 4 != 0 { XCTAssertEqual(tag.toc != nil, try field("toc_present") == "1") }
        if tag.flags & 8 != 0 { XCTAssertEqual(tag.quality, try UInt32(field("quality"))) }
    }
}

private struct DocumentationCorpus {
    let root: URL

    func checkCBRTraversal() throws {
        let fixture = try CorpusTrace(root, "layer3-cbr-320kbps-stereo-44100")
        XCTAssertEqual(fixture.demuxer.sampleRate, 44100)
        XCTAssertEqual(fixture.demuxer.channels, 2)
        XCTAssertEqual(fixture.demuxer.bitrate, 320000)
        XCTAssertTrue((100001..<5000000).contains(fixture.demuxer.durationMicroseconds))
        fixture.checkPackets()
    }

    func checkCBRSeek() throws {
        let d = try CorpusTrace(root, "layer3-cbr-320kbps-stereo-44100").demuxer
        let target = d.durationSamples * 2 / 5 + 137
        let landed = try d.seek(to: target)
        XCTAssertEqual(landed % 1152, 0)
        XCTAssertLessThanOrEqual(abs(landed - target), 2304)
        for n in 0..<4 { XCTAssertEqual(d.nextPacket()?.pts, landed + Int64(n * 1152)) }
    }

    func checkVBRDuration() throws {
        let fixture = try CorpusTrace(root, "layer3-vbr-q5-stereo-44100")
        try fixture.checkXing()
        XCTAssertEqual(fixture.demuxer.durationSamples, 32 * 1152)
        XCTAssertEqual(fixture.demuxer.trimmedDurationSamples, 35280)
        XCTAssertEqual(fixture.demuxer.durationMicroseconds, 800000)
    }

    func checkID3Frontmatter() throws {
        let fixture = try CorpusTrace(root, "layer3-with-id3v2-tag")
        XCTAssertTrue(fixture.demuxer.tags.id3v2Present)
        XCTAssertEqual(fixture.demuxer.tags.id3v2Size, try Int(XCTUnwrap(fixture.fields("ID3V2_HEADER", "total").first)))
        XCTAssertEqual(fixture.demuxer.firstFrameOffset, fixture.offsets.first)
    }

    func checkVBRTrace() throws {
        let fixture = try CorpusTrace(root, "layer3-with-xing-vbri-tag")
        try fixture.checkXing()
        XCTAssertTrue(fixture.demuxer.tags.id3v2Present)
        XCTAssertEqual(fixture.demuxer.firstFrameOffset, fixture.offsets.first)
    }

    func checkMPEG25Traversal() throws {
        let fixture = try CorpusTrace(root, "layer3-mpeg25-11025-32kbps")
        XCTAssertEqual(fixture.demuxer.sampleRate, 11025)
        XCTAssertEqual(fixture.demuxer.channels, 1)
        XCTAssertEqual(fixture.demuxer.firstFrameOffset, fixture.offsets.first)
        XCTAssertNotNil(fixture.demuxer.xing)
        fixture.checkPackets()
    }

    func checkCorpusTraversal() throws {
        for (name, _, _) in upstreamRecordings { try CorpusTrace(root, name).checkPackets() }
    }

    func checkDurationComparison() throws {
        for name in ["layer3-cbr-320kbps-stereo-44100", "layer3-vbr-q5-stereo-44100",
                     "layer3-with-id3v2-tag", "layer3-with-xing-vbri-tag"] {
            let d = try CorpusTrace(root, name).demuxer
            XCTAssertLessThan(abs(d.durationMicroseconds - 800000), 100000, name)
        }
    }

    func checkReferencePCM() throws {
        for (name, channels, rate) in upstreamRecordings {
            let directory = root.appendingPathComponent(name)
            let input = try Data(contentsOf: directory.appendingPathComponent("input.mp3"))
            let ours = try integrationDecode(Array(input))
            let reference = try decodeWave(directory.appendingPathComponent("expected.wav"))
            XCTAssertEqual(reference.rate, rate, name)
            XCTAssertEqual(reference.planes.count, channels, name)
            XCTAssertEqual(ours.count, channels, name)
            // Choose the louder reference channel to align intensity-coded material.
            let energies = reference.planes.map { plane in
                plane.dropFirst(3 * 576).prefix(8 * 576).reduce(0) { $0 + $1 * $1 }
            }
            let channel = try XCTUnwrap(energies.indices.max(by: { energies[$0] < energies[$1] }))
            let score = try compareValidator(reference.planes, ours, channel: channel)
            XCTAssertEqual(score.lag, 1105, name)
            XCTAssertGreaterThan(score.ncc, 0.999, name)
            XCTAssertLessThan(score.nrmse, 2e-4, name)
        }
    }
}

final class UpstreamCorpusTests: XCTestCase {
    private func checkOriginal(_ check: (DocumentationCorpus) throws -> Void) throws {
        let corpus = try DocumentationCorpus(root: corpusRoot("OXIDEAV_MP3_CORPUS"))
        do {
            try check(corpus)
        } catch let error as CocoaError where [.fileNoSuchFile, .fileReadNoSuchFile].contains(error.code) {
            throw XCTSkip("Missing original corpus file \(error.filePath ?? error.localizedDescription)")
        }
    }

    // upstream-test: tests/docs_corpus.rs::cbr_320k_stereo_44100_traverses_all_frames
    func testCBRTraversal() throws { try checkOriginal { try $0.checkCBRTraversal() } }

    // upstream-test: tests/docs_corpus.rs::cbr_320k_seek_lands_on_frame_exact_pts
    func testCBRSeek() throws { try checkOriginal { try $0.checkCBRSeek() } }

    // upstream-test: tests/docs_corpus.rs::vbr_q5_stereo_44100_uses_xing_for_duration
    func testVBRDuration() throws { try checkOriginal { try $0.checkVBRDuration() } }

    // upstream-test: tests/docs_corpus.rs::with_id3v2_tag_skips_frontmatter
    func testID3Frontmatter() throws { try checkOriginal { try $0.checkID3Frontmatter() } }

    // upstream-test: tests/docs_corpus.rs::xing_vbri_tag_matches_trace_byte_for_byte
    func testVBRTrace() throws { try checkOriginal { try $0.checkVBRTrace() } }

    // upstream-test: tests/docs_corpus.rs::mpeg25_11025_fixture_demuxes_with_correct_params
    func testMPEG25Traversal() throws { try checkOriginal { try $0.checkMPEG25Traversal() } }

    // upstream-test: tests/docs_corpus.rs::every_fixture_walks_without_panic
    func testCorpusTraversal() throws { try checkOriginal { try $0.checkCorpusTraversal() } }

    // upstream-test: tests/duration_comparison.rs::print_durations_for_report
    func testDurationComparison() throws { try checkOriginal { try $0.checkDurationComparison() } }

    // upstream-test: tests/corpus_reference_pcm.rs::every_layer3_fixture_tracks_its_reference_pcm
    func testReferencePCM() throws { try checkOriginal { try $0.checkReferencePCM() } }
}

final class ReplacementCorpusTests: XCTestCase {
    func testGeneratedDocumentationCorpus() throws {
        let corpus = try DocumentationCorpus(root: corpusRoot("OXIDEAV_MP3_REPLACEMENT_CORPUS"))
        try corpus.checkCBRTraversal()
        try corpus.checkCBRSeek()
        try corpus.checkVBRDuration()
        try corpus.checkID3Frontmatter()
        try corpus.checkVBRTrace()
        try corpus.checkMPEG25Traversal()
        try corpus.checkCorpusTraversal()
        try corpus.checkDurationComparison()
        try corpus.checkReferencePCM()
    }
}
