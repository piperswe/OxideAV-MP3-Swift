/// MPEG Audio version bits as encoded in the four-byte frame header.
public enum MPEGVersion: Int, Sendable, CaseIterable {
    case mpeg25 = 0, mpeg2 = 2, mpeg1 = 3

    public var isLSF: Bool { self != .mpeg1 }
}

public enum MPEGLayer: Int, Sendable, CaseIterable {
    case layerIII = 1, layerII = 2, layerI = 3

    public var codecID: String {
        switch self {
        case .layerI: "mp1"
        case .layerII: "mp2"
        case .layerIII: "mp3"
        }
    }

    public var waveFormat: UInt16 { self == .layerIII ? 0x55 : 0x50 }
}

public enum ChannelMode: Int, Sendable, CaseIterable {
    case stereo, jointStereo, dualChannel, mono
    public var channels: Int { self == .mono ? 1 : 2 }
}

public enum MP3Emphasis: Int, Sendable {
    case none, fiftyFifteenMicroseconds, reserved, ccittJ17
}

public enum MP3HeaderError: Error, Equatable, Sendable {
    case tooShort, badSync, reservedVersion, reservedLayer, forbiddenBitrate, reservedSampleRate
}

public struct MP3FrameHeader: Equatable, Sendable {
    public let rawValue: UInt32
    public let version: MPEGVersion
    public let layer: MPEGLayer
    public let sampleRate: Int
    public let bitrateKbps: Int?
    public var bitrateIndex: Int { Int((rawValue >> 12) & 15) }
    public var samplingFrequencyIndex: Int { Int((rawValue >> 10) & 3) }
    public var crcProtected: Bool { rawValue & 0x10000 == 0 }
    public var padding: Bool { rawValue & 0x200 != 0 }
    public var privateBit: Bool { rawValue & 0x100 != 0 }
    public var channelMode: ChannelMode { ChannelMode(rawValue: Int((rawValue >> 6) & 3))! }
    public var channels: Int { channelMode.channels }
    public var modeExtension: Int { Int((rawValue >> 4) & 3) }
    public var copyright: Bool { rawValue & 8 != 0 }
    public var original: Bool { rawValue & 4 != 0 }
    public var emphasis: MP3Emphasis { MP3Emphasis(rawValue: Int(rawValue & 3))! }
    public var isFreeFormat: Bool { bitrateIndex == 0 }
    public var slotBytes: Int { layer == .layerI ? 4 : 1 }

    public init(rawValue: UInt32) throws {
        guard rawValue >> 21 == 0x7ff else { throw MP3HeaderError.badSync }
        guard let version = MPEGVersion(rawValue: Int((rawValue >> 19) & 3)) else {
            throw MP3HeaderError.reservedVersion
        }
        guard let layer = MPEGLayer(rawValue: Int((rawValue >> 17) & 3)) else {
            throw MP3HeaderError.reservedLayer
        }
        let bitrateIndex = Int((rawValue >> 12) & 15)
        guard bitrateIndex < 15 else { throw MP3HeaderError.forbiddenBitrate }
        let rateIndex = Int((rawValue >> 10) & 3)
        guard rateIndex < 3 else { throw MP3HeaderError.reservedSampleRate }
        self.rawValue = rawValue
        self.layer = layer
        self.version = version
        self.sampleRate = [44100, 48000, 32000][rateIndex] / (version == .mpeg1 ? 1 : version == .mpeg2 ? 2 : 4)
        let row = version == .mpeg1 ? 3 - layer.rawValue : (layer == .layerI ? 3 : 4)
        bitrateKbps = bitrateIndex == 0 ? nil : Self.bitrateTables[row][bitrateIndex - 1]
    }

    static let bitrateTables = [
        [32,64,96,128,160,192,224,256,288,320,352,384,416,448],
        [32,48,56,64,80,96,112,128,160,192,224,256,320,384],
        [32,40,48,56,64,80,96,112,128,160,192,224,256,320],
        [32,48,56,64,80,96,112,128,144,160,176,192,224,256],
        [8,16,24,32,40,48,56,64,80,96,112,128,144,160],
    ]

    public static func parse(_ bytes: some Collection<UInt8>) throws -> Self {
        var value: UInt32 = 0
        var iterator = bytes.makeIterator()
        for _ in 0..<4 {
            guard let byte = iterator.next() else { throw MP3HeaderError.tooShort }
            value = (value << 8) | UInt32(byte)
        }
        return try Self(rawValue: value)
    }

    public var samplesPerFrame: Int {
        if layer == .layerI { return 384 }
        return layer == .layerIII && version.isLSF ? 576 : 1152
    }

    public var frameLength: Int? {
        guard let bitrateKbps else { return nil }
        let slots = samplesPerFrame / (8 * slotBytes) * bitrateKbps * 1000 / sampleRate
        return (slots + (padding ? 1 : 0)) * slotBytes
    }

    public func frameLength(freeFormatBase base: Int) -> Int? {
        let extra = padding ? slotBytes : 0
        guard isFreeFormat, base >= 0, base <= Int.max - extra else { return nil }
        return base + extra
    }

    public var sideInfoLength: Int {
        guard layer == .layerIII else { return 0 }
        return version.isLSF ? (channels == 1 ? 9 : 17) : (channels == 1 ? 17 : 32)
    }

    var structuralLength: Int { 4 + (crcProtected ? 2 : 0) + sideInfoLength }
}

public struct MP3Frame: Sendable {
    public let offset: Int
    public let header: MP3FrameHeader
    public let data: ArraySlice<UInt8>
}

/// Iterates complete table-bitrate frames, resynchronizing after damaged bytes.
/// Use MP3Demuxer to include measured free-format streams and container metadata.
public struct MP3FrameWalker: Sequence, IteratorProtocol, Sendable {
    private let bytes: [UInt8]
    public private(set) var position = 0
    public init(_ bytes: some Collection<UInt8>) { self.bytes = Array(bytes) }

    public mutating func next() -> MP3Frame? {
        while bytes.count - position >= 4 {
            let offset = position
            guard bytes[offset] == 0xff, let header = try? MP3FrameHeader.parse(bytes[offset...]),
                  let length = header.frameLength, length >= 4, length <= bytes.count - offset else {
                position += 1
                continue
            }
            position += length
            return MP3Frame(offset: offset, header: header, data: bytes[offset..<position])
        }
        position = bytes.count
        return nil
    }
}
