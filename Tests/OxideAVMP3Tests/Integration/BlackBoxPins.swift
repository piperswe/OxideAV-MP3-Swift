import Foundation
import Testing
@testable import OxideAVMP3

struct BlackBoxPins {
    static let header: [UInt8] = [0xff,0xfb,0x90,0x64]
    static let protected: [UInt8] = [0xff,0xfa,0x90,0x64]
    func frame(_ header: [UInt8], _ length: Int = 417) -> [UInt8] {
        header + Array(repeating: 0, count: length - header.count)
    }

    @Test func info_frame_in_a_crc_protected_stream_is_not_audio() throws {
        for magic in ["Info","Xing"] {
            var info = frame(Self.protected)
            info.replaceSubrange(36..<40, with: magic.utf8)
            info[43] = 1
            info[47] = 5
            let bytes = info + Array(repeating: frame(Self.header),count: 5).flatMap { $0 }
            let d = try MP3Demuxer(data: Data(bytes))
            #expect(d.xing?.frames == 5)
            #expect(d.audioFrameCount == 5)
            #expect(d.firstAudioFrameOffset == 417)
            #expect(try integrationPackets(bytes).count == 5)
        }
    }

    @Test func info_frame_after_the_crc_word_is_recognised_too() throws {
        var bytes = frame(Self.protected)
        bytes.replaceSubrange(38..<42, with: "Info".utf8)
        bytes += Array(repeating: frame(Self.header), count: 4).flatMap { $0 }
        let d = try MP3Demuxer(data: Data(bytes))
        #expect(d.xing != nil)
        #expect(d.audioFrameCount == 4)
        #expect(try integrationPackets(bytes).count == 4)
    }

    @Test func free_format_above_the_mandatory_ceiling_opens_and_decodes() throws {
        let cases: [([UInt8],Int,Int,Int)] = [
            ([0xff,0xfb,0,0x64],1371,1152,44100),
            ([0xff,0xfb,4,0x64],1920,1152,48000),
            ([0xff,0xf3,0,0x64],979,576,22050),
        ]
        for (header,length,spf,rate) in cases {
            let h = try MP3FrameHeader.parse(header)
            #expect(h.isFreeFormat && h.sampleRate == rate)
            let bytes = Array(repeating: frame(header,length),count: 6).flatMap { $0 }
            let d = try MP3Demuxer(data: Data(bytes))
            #expect(d.audioFrameCount == 6)
            let packets = try integrationPackets(bytes)
            #expect(packets.map(\.data.count) == Array(repeating: length,count: 6))
            #expect(try MP3Decoder.decode(data: Data(bytes)).map(\.sampleCount) == Array(repeating: spf,count: 6))
        }
    }

    @Test func a_frame_with_missing_reservoir_data_is_rendered_as_silence() throws {
        let url = try #require(Bundle.module.url(forResource: "raw_44100_128k", withExtension: "mp3",
                                                subdirectory: "Fixtures/splice"))
        let bytes = Array(try Data(contentsOf: url))
        let frames = try EncodedFrame.walk(bytes)
        let cut = try #require(frames.first(where: { $0.side.mainDataBegin > 0 })?.frame.offset)
        let tail = Array(bytes.dropFirst(cut))
        let count = Array(MP3FrameWalker(tail)).count
        let packets = try integrationPackets(tail)
        #expect(packets.count == count)
        let decoded = try MP3Decoder.decode(data: Data(tail))
        #expect(decoded.map(\.sampleCount) == Array(repeating: 1152,count: count))
        let first = try #require(decoded.first)
        #expect(first.pts == packets.first?.pts)
        #expect(first.planes.count == 2)
        #expect(first.planes.allSatisfy { $0.allSatisfy { $0 == 0 } })
    }

    func noise(_ n: Int) -> [Int16] {
        var state: UInt32 = 12345
        return (0..<n).map { _ in
            state = state &* 1_664_525 &+ 1_013_904_223
            return Int16(truncatingIfNeeded: state >> 16) / 4
        }
    }

    @Test func part2_3_length_never_exceeds_its_twelve_bits() throws {
        for (bitrate,rate) in [(64,8000),(56,8000),(160,24000),(320,48000)] {
            let bytes = try integrationEncode(noise(rate),with: .init(sampleRate: rate,bitrateKbps: bitrate,channelMode: .mono))
            let frames = try EncodedFrame.walk(bytes)
            var reservoir = 0
            for f in frames {
                let slot = f.frame.data.count - 4 - f.side.byteLength
                let claimed = f.granules.reduce(0) { $0 + $1[0].part23Length }
                #expect(f.side.mainDataBegin <= reservoir)
                #expect(claimed <= (f.side.mainDataBegin + slot) * 8)
                reservoir = min(511, reservoir + slot)
            }
            #expect(frames.count > 10)
            let packets = try integrationPackets(bytes)
            let dec = MP3Decoder()
            var power = 0.0, count = 0
            for packet in packets.dropFirst(4).dropLast(4) {
                try dec.sendPacket(packet)
                if case .audio(let a) = try dec.receiveFrame() {
                    power += a.planes[0].reduce(0.0) { $0 + Double($1) * Double($1) }
                    count += a.sampleCount
                }
            }
            let input = noise(1000).reduce(0.0) { $0 + Double($1) * Double($1) } / 1000
            let ratio = power / Double(count) / input
            #expect((0.5..<2).contains(ratio))
        }
    }

    @Test func the_stream_covers_the_last_input_sample_and_declares_its_length() throws {
        for (bitrate,rate,spf) in [(128,44100,1152),(64,22050,576),(32,8000,576)] {
            for n in [8 * spf, 8 * spf + 1, 8 * spf - 1, 8 * spf + spf / 2, 1, 100] {
                var pcm = [Int16](repeating: 0,count: n)
                for i in 0..<min(8,n) { pcm[n - i - 1] = i.isMultiple(of: 2) ? 20000 : -20000 }
                var config = EncoderConfig(sampleRate: rate,bitrateKbps: bitrate,channelMode: .mono)
                config.infoFrameEnabled = true
                let bytes = try integrationEncode(pcm,with: config)
                let d = try MP3Demuxer(data: Data(bytes))
                #expect(d.encoderDelaySamples == 528)
                #expect(d.trimmedDurationSamples == Int64(n))
                #expect(d.audioFrameCount == (n + 1057 + spf - 1) / spf)
                let decoded = try #require(try integrationDecode(bytes).first)
                try #require(decoded.count == d.audioFrameCount * spf)
                if n >= 8 {
                    let at = n - 8 + 1057
                    #expect(decoded[at..<at + 8].map(\.magnitude).max() ?? 0 > 2000)
                }
            }
        }
    }

    @Test func the_rate_loop_spends_its_budget_on_a_dense_spectrum() throws {
        func saw(_ f: Double,_ t: Double) -> Int16 {
            var v = 0.0, k = 1.0
            while f * k < 20000 {
                v += sin(2 * .pi * f * k * t) / k
                k += 1
            }
            return Int16(v * 4000)
        }
        let pcm = (0..<44100).flatMap { i -> [Int16] in
            let t = Double(i) / 44100
            return [saw(220,t),saw(277.18,t)]
        }
        let bytes = try integrationEncode(pcm,with: .init(sampleRate: 44100,bitrateKbps: 128,channelMode: .stereo))
        let cells = try EncodedFrame.walk(bytes).dropFirst(4).dropLast(4).flatMap(\.granules).flatMap { $0 }
        try #require(!cells.isEmpty)
        #expect(cells.reduce(0) { $0 + $1.part23Length } / cells.count > 600)
    }
}
