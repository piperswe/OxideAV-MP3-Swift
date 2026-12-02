/// The 36-byte encoder extension following the populated Xing fields.
public struct LAMETag: Equatable, Sendable {
    public let encoderVersion: [UInt8]
    public let infoTagRevision: UInt8
    public let vbrMethod: UInt8
    public let lowpassHz: Int
    public let replayGainPeak: [UInt8]
    public let radioReplayGain: UInt16
    public let audiophileReplayGain: UInt16
    public let encodingFlagsATH: UInt8
    public let bitrateByte: UInt8
    public let encoderDelay: Int
    public let zeroPadding: Int
    public let misc: UInt8
    public let mp3Gain: Int8
    public let presetSurround: UInt16
    public let musicLength: UInt32
    public let musicCRC: UInt16
    public let tagCRC: UInt16

    public init(frame: [UInt8], offset: Int) throws {
        guard offset >= 0, offset <= frame.count - 36 else { throw MP3TagError.truncated }
        func byte(_ i: Int) -> UInt8 { frame[offset + i] }
        func word(_ i: Int) -> UInt16 { UInt16(byte(i)) << 8 | UInt16(byte(i + 1)) }
        encoderVersion = Array(frame[offset..<(offset + 9)])
        guard encoderVersion.prefix(4).allSatisfy({ (0x21...0x7e).contains($0) }) else {
            throw MP3TagError.missingEncoderString
        }
        infoTagRevision = byte(9) >> 4
        vbrMethod = byte(9) & 15
        lowpassHz = Int(byte(10)) * 100
        replayGainPeak = Array(frame[(offset + 11)..<(offset + 15)])
        radioReplayGain = word(15)
        audiophileReplayGain = word(17)
        encodingFlagsATH = byte(19)
        bitrateByte = byte(20)
        encoderDelay = Int(word(21) >> 4)
        zeroPadding = Int(word(22) & 0xFFF)
        misc = byte(24)
        mp3Gain = Int8(bitPattern: byte(25))
        presetSurround = word(26)
        musicLength = tagWord32(frame, offset + 28)
        musicCRC = word(32)
        tagCRC = word(34)
    }

    public var hasGaplessTrim: Bool { encoderDelay != 0 || zeroPadding != 0 }

    public func trimmedSamples(frames: UInt64, samplesPerFrame: UInt32) -> UInt64? {
        let (gross, overflow) = frames.multipliedReportingOverflow(by: UInt64(samplesPerFrame))
        let trim = UInt64(encoderDelay + zeroPadding)
        return !overflow && gross >= trim ? gross - trim : nil
    }

    static func write(into frame: inout [UInt8], offset: Int, cbr: Bool, bitrateKbps: Int,
                      encoderDelay: Int, zeroPadding: Int, stereoMode: Int, sampleRate: Int,
                      musicLength: Int, musicCRC: UInt16) throws {
        guard offset >= 0, offset <= frame.count - 36 else { throw MP3TagError.truncated }
        var ext = Array(repeating: UInt8(0), count: 36)
        ext[0..<9] = ArraySlice("LAMEoxav1".utf8)
        ext[9] = cbr ? 1 : 0
        ext[20] = UInt8(clamping: bitrateKbps)
        let delay = max(0, min(4095, encoderDelay))
        let padding = max(0, min(4095, zeroPadding))
        ext[21] = UInt8(delay >> 4)
        ext[22] = UInt8((delay & 15) << 4 | padding >> 8)
        ext[23] = UInt8(truncatingIfNeeded: padding)
        let rateClass = sampleRate <= 32000 ? 0 : sampleRate <= 44100 ? 1 : sampleRate <= 48000 ? 2 : 3
        ext[24] = UInt8((rateClass << 6) | ((stereoMode & 7) << 2))
        ext.replaceSubrange(28..<32, with: (UInt32(exactly: musicLength) ?? 0).mpegBigEndianBytes)
        ext.replaceSubrange(32..<34, with: musicCRC.mpegBigEndianBytes)
        frame.replaceSubrange(offset..<(offset + 36), with: ext)
        let crcOffset = offset + 34
        let checksum = crc16Reflected(0, frame[..<crcOffset])
        frame.replaceSubrange(crcOffset..<(crcOffset + 2), with: checksum.mpegBigEndianBytes)
    }
}
