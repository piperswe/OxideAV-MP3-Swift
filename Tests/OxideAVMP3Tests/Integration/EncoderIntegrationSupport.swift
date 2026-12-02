import Foundation
import XCTest
@testable import OxideAVMP3

typealias EncoderConfig = MP3Encoder.Settings

func integrationEncode(_ pcm: [Int16], with config: EncoderConfig) throws -> [UInt8] {
    let encoder = try MP3Encoder(settings: config)
    try encoder.pushSamples(pcm)
    return try encoder.finish()
}

func integrationPackets(_ bytes: [UInt8]) throws -> [MP3Packet] {
    let demux = try MP3Demuxer(data: Data(bytes))
    var packets = [MP3Packet]()
    while let p = demux.nextPacket() { packets.append(p) }
    return packets
}

struct EncodedFrame {
    let frame: MP3Frame
    let side: SideInfo
    var header: MP3FrameHeader { frame.header }
    var granules: [[GranuleChannel]] {
        side.granules.prefix(side.granuleCount).map { Array($0.prefix(side.channels)) }
    }

    static func walk(_ bytes: [UInt8]) throws -> [Self] {
        try MP3FrameWalker(bytes).map { frame in
            let offset = frame.header.crcProtected ? 6 : 4
            let side = try parseSideInfo(frame.header, Array(frame.data.dropFirst(offset)))
            return Self(frame: frame, side: side)
        }
    }
}

func integrationSine(_ n: Int, rate: Int = 44100, frequencies: [Float] = [440], amplitude: Float = 0.5) -> [Int16] {
    (0..<n).map { i in
        let time = Float(i) / Float(rate)
        let value = frequencies.reduce(Float(0)) { $0 + sin(2 * Float.pi * $1 * time) * amplitude }
        return Int16(clamping: Int((value * Float(Int16.max)).rounded()))
    }
}

func integrationDecode(_ bytes: [UInt8]) throws -> [[Int16]] {
    let frames = try MP3Decoder.decode(data: Data(bytes))
    var planes = Array(repeating: [Int16](), count: frames.first?.planes.count ?? 0)
    for frame in frames {
        guard planes.count == frame.planes.count else { throw IntegrationFailure("Unexpected PCM layout change") }
        for ch in planes.indices { planes[ch] += frame.planes[ch] }
    }
    return planes
}
