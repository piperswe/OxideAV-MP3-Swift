import Foundation
import Testing
@testable import OxideAVMP3

private struct CorpusEntry: Decodable {
    let name: String
    let rate: Int
    let channels: Int
    let packetOffsets: [Int]
    let packetSizes: [Int]
}

@Test("Compare packets and decoded samples to an independent FFmpeg reference", arguments: [
    8_000, 11_025, 12_000, 16_000, 22_050, 24_000, 32_000, 44_100, 48_000,
])
func compareIndependentReference(rate: Int) throws {
    let root = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        .appendingPathComponent("independent")
    let manifest = try JSONDecoder().decode(
        [CorpusEntry].self, from: Data(contentsOf: root.appendingPathComponent("manifest.json")))
    let entry = try #require(manifest.first { $0.rate == rate })
    let mp3 = root.appendingPathComponent(entry.name + ".mp3")
    let demuxer = try MP3Demuxer(contentsOf: mp3)
    #expect(demuxer.sampleRate == rate)
    #expect(demuxer.channels == entry.channels)
    var offsets = [Int]()
    var sizes = [Int]()
    while let packet = demuxer.nextPacket() {
        offsets.append(packet.offset)
        sizes.append(packet.data.count)
    }
    #expect(offsets == entry.packetOffsets)
    #expect(sizes == entry.packetSizes)

    let expected = try Data(contentsOf: root.appendingPathComponent(entry.name + ".s16le"))
    let frames = try MP3Decoder.decode(contentsOf: mp3)
    let sampleCount = frames.reduce(0) { $0 + $1.planes.reduce(0) { $0 + $1.count } }
    try #require(sampleCount * 2 == expected.count)
    var index = 0
    var signalEnergy: Double = 0
    var errorEnergy: Double = 0
    for frame in frames {
        try #require(frame.planes.count == entry.channels)
        try #require(frame.planes.allSatisfy { $0.count == frame.planes[0].count })
        for sample in frame.planes[0].indices {
            for channel in frame.planes {
                let bits = UInt16(expected[index]) | (UInt16(expected[index + 1]) << 8)
                let reference = Double(Int16(bitPattern: bits))
                let delta = Double(channel[sample]) - reference
                errorEnergy += delta * delta
                signalEnergy += reference * reference
                index += 2
            }
        }
    }
    try #require(signalEnergy > 0)
    #expect((errorEnergy / signalEnergy).squareRoot() <= 2e-4, "normalized RMS error for \(entry.name)")
}
