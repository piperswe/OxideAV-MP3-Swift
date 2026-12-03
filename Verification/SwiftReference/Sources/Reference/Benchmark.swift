import Foundation
import OxideAVMP3

enum Benchmark {
    static func decode(_ input: Data) throws -> Int {
        let demuxer = try MP3Demuxer(data: input)
        let decoder = MP3Decoder()
        var samples = 0

        func drain() throws {
            do {
                while true {
                    if case .audio(let frame) = try decoder.receiveFrame() {
                        samples += frame.sampleCount * frame.planes.count
                    }
                }
            } catch MP3DecoderError.needMore {
                return
            } catch MP3DecoderError.endOfStream {
                return
            }
        }

        while let packet = demuxer.nextPacket() {
            try decoder.sendPacket(packet)
            try drain()
        }
        decoder.flush()
        try drain()
        return samples
    }

    static func run(_ args: [String]) throws {
        guard args.count == 8, let iterations = Int(args[3]), iterations > 0,
              let rate = Int(args[4]), let channels = Int(args[5]), [1, 2].contains(channels),
              let kbps = Int(args[6]), let warmup = Int(args[7]), warmup >= 0
        else { throw InvalidArguments() }
        let input = try Data(contentsOf: URL(fileURLWithPath: args[2]))
        let operation: () throws -> Int
        switch args[1] {
        case "decode":
            operation = { try decode(input) }
        case "encode":
            guard input.count.isMultiple(of: 2 * channels) else { throw InvalidArguments() }
            let pcm = stride(from: 0, to: input.count, by: 2).map {
                Int16(bitPattern: UInt16(input[$0]) | (UInt16(input[$0 + 1]) << 8))
            }
            let settings = MP3Encoder.Settings(
                sampleRate: rate, bitrateKbps: kbps, channelMode: channels == 1 ? .mono : .stereo)
            operation = {
                let encoder = try MP3Encoder(settings: settings)
                try encoder.pushSamples(pcm)
                return try encoder.finish().count
            }
        default:
            throw InvalidArguments()
        }
        for _ in 0..<warmup { _ = try operation() }
        var count = 0
        let start = DispatchTime.now().uptimeNanoseconds
        for _ in 0..<iterations { count += try operation() }
        let elapsed = DispatchTime.now().uptimeNanoseconds - start
        print("\(elapsed) \(count)")
    }
}
