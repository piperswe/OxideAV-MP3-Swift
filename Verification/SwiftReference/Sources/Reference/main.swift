import Foundation
import OxideAVMP3

struct InvalidArguments: Error {}

private func decode(_ input: String, pcm: String, log: String) throws {
    let demux = try MP3Demuxer(contentsOf: URL(fileURLWithPath: input))
    let decoder = MP3Decoder()
    var samples = Data()
    var trace = ["stream \(demux.firstFrameOffset) \(demux.firstAudioFrameOffset) \(demux.audioEndOffset) \(demux.audioFrameCount) \(demux.framingSwitchCount) \(demux.trimmedDurationSamples) \(demux.encoderDelaySamples ?? -1) \(demux.zeroPaddingSamples ?? -1)"]

    func layoutName(_ layout: MP3ChannelLayout) -> String {
        switch layout {
        case .mono: return "Mono"
        case .stereo: return "Stereo"
        case .dualChannel: return "DiscreteN(2)"
        }
    }
    func drain() throws {
        do {
            while true {
                switch try decoder.receiveFrame() {
                case .streamParameters(let format):
                    trace.append("format \(format.sampleRate) \(format.channels) \(layoutName(format.layout)) \(decoder.outputParametersGeneration)")
                case .audio(let frame):
                    trace.append("audio \(frame.format.sampleRate) \(frame.planes.count) \(frame.planes[0].count) \(frame.pts ?? -1) \(layoutName(frame.format.layout)) \(decoder.outputParametersGeneration)")
                    for i in frame.planes[0].indices {
                        for channel in frame.planes {
                            let value = UInt16(bitPattern: channel[i])
                            samples.append(UInt8(truncatingIfNeeded: value))
                            samples.append(UInt8(value >> 8))
                        }
                    }
                }
            }
        } catch MP3DecoderError.needMore {
            return
        } catch MP3DecoderError.endOfStream {
            return
        }
    }
    while let packet = demux.nextPacket() {
        trace.append("packet \(packet.data.count) \(packet.pts) \(packet.duration) \(packet.isKeyframe ? 1 : 0)")
        try decoder.sendPacket(packet)
        try drain()
    }
    decoder.flush()
    try drain()
    try samples.write(to: URL(fileURLWithPath: pcm))
    try (trace.joined(separator: "\n") + "\n").write(toFile: log, atomically: true, encoding: .utf8)
}

private func encode(_ input: String, output: String, rate: Int, channels: Int, kbps: Int, option: String) throws {
    let bytes = try Data(contentsOf: URL(fileURLWithPath: input))
    guard channels == 1 || channels == 2, bytes.count.isMultiple(of: 2 * channels) else {
        throw InvalidArguments()
    }
    var settings = MP3Encoder.Settings(
        sampleRate: rate, bitrateKbps: kbps, channelMode: channels == 1 ? .mono : .stereo)
    if option == "packet-mux" {
        let encoder = try MP3PacketEncoder(settings: settings)
        let muxer = try MP3Muxer(streamCodecs: ["mp3"])
        try muxer.writeHeader()
        try encoder.sendPCM(Array(bytes), sampleCount: bytes.count / (2 * channels))
        try encoder.flush()
        do {
            while true { try muxer.writePacket(encoder.receivePacket()) }
        } catch MP3EncoderError.endOfStream {}
        try muxer.finish(to: URL(fileURLWithPath: output))
        return
    }
    switch option {
    case "default": break
    case "info": settings.infoFrameEnabled = true
    case "crc": settings.crcEnabled = true
    case "short": settings.blockMode = .short
    case "mixed": settings.blockMode = .mixed
    case "transparent": settings.qualityPreset = .transparent
    case "auto-ms": settings.stereo = .automatic()
    case "intensity", "short-intensity", "mixed-intensity", "adaptive-intensity":
        settings.intensityStartBand = 8
        if option == "short-intensity" { settings.blockMode = .short }
        if option == "mixed-intensity" { settings.blockMode = .mixed }
        if option == "adaptive-intensity" { settings.intensityAutoThreshold = 0.25 }
    case "standard": settings.qualityPreset = .standard
    case "ms": settings.channelMode = .jointStereo; settings.stereo = .midSide
    case "auto": settings.blockMode = .automatic(threshold: 4, mixedThreshold: nil)
    case "vbr": settings.vbr = 32...128; settings.infoFrameEnabled = true
    default: throw InvalidArguments()
    }
    let encoder = try MP3Encoder(settings: settings)
    let pcm = stride(from: 0, to: bytes.count, by: 2).map {
        Int16(bitPattern: UInt16(bytes[$0]) | (UInt16(bytes[$0 + 1]) << 8))
    }
    try encoder.pushSamples(pcm)
    try Data(encoder.finish()).write(to: URL(fileURLWithPath: output))
}

let args = Array(CommandLine.arguments.dropFirst())
if args.first == "benchmark" {
    try Benchmark.run(args)
} else if args.count == 4, args[0] == "decode" {
    try decode(args[1], pcm: args[2], log: args[3])
} else if args.count == 7, args[0] == "encode",
          let rate = Int(args[3]), let channels = Int(args[4]), let kbps = Int(args[5]) {
    try encode(args[1], output: args[2], rate: rate, channels: channels, kbps: kbps, option: args[6])
} else {
    throw InvalidArguments()
}
