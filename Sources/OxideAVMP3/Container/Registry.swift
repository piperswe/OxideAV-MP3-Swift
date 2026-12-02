import Foundation

public enum MP3RegistryError: Error, Equatable {
    case unknownCodec(String), unknownFormat(String)
}

/// Codec and elementary-stream factories provided by this package.
public struct MP3Registry: Sendable {
    public static let sampleRates = [8000, 11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000]
    public static let maxChannels = 2

    public init() {}

    public func codecID(waveFormat: UInt16) -> String? {
        waveFormat == MPEGLayer.layerIII.waveFormat ? "mp3" : nil
    }

    public func codecID(matroskaID: String) -> String? { matroskaID == "A_MPEG/L3" ? "mp3" : nil }

    public func formatName(fileExtension: String) -> String? {
        ["mp3", "mp2", "mp1"].contains(fileExtension) ? "mp3" : nil
    }

    public func makeDecoder(codecID: String = "mp3", sampleRate: Int = 44100, channels: Int = 2) throws -> MP3Decoder {
        guard codecID == "mp3" else { throw MP3RegistryError.unknownCodec(codecID) }
        return try MP3Decoder(sampleRate: sampleRate, channels: channels)
    }

    public func makeEncoder(codecID: String = "mp3", settings: MP3Encoder.Settings) throws -> MP3PacketEncoder {
        guard codecID == "mp3" else { throw MP3RegistryError.unknownCodec(codecID) }
        return try MP3PacketEncoder(settings: settings)
    }

    public func makeEncoder(codecID: String = "mp3", sampleRate: Int = 44100, channels: Int = 2,
                            bitrate: Int? = nil) throws -> MP3PacketEncoder {
        guard codecID == "mp3" else { throw MP3RegistryError.unknownCodec(codecID) }
        return try MP3PacketEncoder(sampleRate: sampleRate, channels: channels, bitrate: bitrate)
    }

    public func openDemuxer(format: String = "mp3", data: Data) throws -> MP3Demuxer {
        guard format == "mp3" else { throw MP3RegistryError.unknownFormat(format) }
        return try MP3Demuxer(data: data)
    }

    public func makeMuxer(format: String = "mp3", streamCodecs: [String] = ["mp3"]) throws -> MP3Muxer {
        guard format == "mp3" else { throw MP3RegistryError.unknownFormat(format) }
        return try MP3Muxer(streamCodecs: streamCodecs)
    }
}
