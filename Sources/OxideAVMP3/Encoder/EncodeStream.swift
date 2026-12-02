import Foundation

extension MP3Encoder {
    func serialize(sampleCount: Int) throws -> [UInt8] {
        var audio = [UInt8]()
        var offsets = [0]
        var headers = [MP3FrameHeader]()
        var slots = [ReservoirFrame]()
        var accumulator = 0
        let coefficient = version.isLSF ? 72_000 : 144_000
        let remainder = (coefficient * settings.bitrateKbps) % rate
        for frame in frames {
            let kbps: Int
            let pad: Bool
            if let range = settings.vbr {
                guard
                    let selected = ladder.first(where: {
                        range.contains($0)
                            && frameLength(kbps: $0) + 1 - 4 - sideBytes - crcBytes >= frame.mainData.count
                    })
                else { throw MP3EncoderError.frameCapacity }
                kbps = selected
                pad = frameLength(kbps: kbps) - 4 - sideBytes - crcBytes < frame.mainData.count
            } else {
                kbps = settings.bitrateKbps
                accumulator += remainder
                pad = accumulator >= rate
                if pad { accumulator -= rate }
            }
            let base = try makeSilentHeader(sampleRate: rate, bitrateKbps: kbps, mode: frame.header.channelMode)
            var raw = base.rawValue | UInt32(frame.extensionBits << 4)
            if settings.crcEnabled { raw &= ~0x10000 }
            if pad { raw |= 0x200 }
            let header = try MP3FrameHeader(rawValue: raw)
            headers.append(header)
            let size = frameLength(kbps: kbps) + (pad ? 1 : 0) - 4 - sideBytes - crcBytes
            var mainData = frame.mainData
            if size > mainData.count { mainData.append(contentsOf: repeatElement(0, count: size - mainData.count)) }
            slots.append(.init(mainData: mainData, slotBytes: size, lsf: version.isLSF))
        }
        let scheduled = try scheduleReservoir(slots)
        for i in frames.indices {
            var si = frames[i].side
            si.mainDataBegin = scheduled[i].mainDataBegin
            let side = try writeSideInfo(si, version: version, channels: channels)
            let header = writeHeader(headers[i])
            audio += header
            if settings.crcEnabled { audio += crc16Layer3(header: header, sideInfo: side).mpegBigEndianBytes }
            audio += side
            audio += scheduled[i].slot
            offsets.append(audio.count)
        }
        guard settings.infoFrameEnabled || settings.xingTag != nil else { return audio }
        let spec: XingTag
        var header = template
        let ext = template.modeExtension
        if settings.infoFrameEnabled {
            let needed = 4 + sideBytes + 120 + 36
            if frameLength(kbps: settings.bitrateKbps) < needed {
                guard let rate = ladder.first(where: { frameLength(kbps: $0) >= needed }) else {
                    throw MP3EncoderError.frameCapacity
                }
                header = try makeSilentHeader(sampleRate: self.rate, bitrateKbps: rate, mode: template.channelMode)
            }
            spec = XingTag(id: settings.vbr == nil ? .info : .xing, flags: 15, quality: 0)
        } else if let tag = settings.xingTag {
            spec = tag
        } else {
            return audio
        }
        header = try MP3FrameHeader(rawValue: header.rawValue | UInt32(ext << 4))
        let leading = header.frameLength!
        let total = audio.count + leading
        var tag = spec
        if tag.flags & 1 != 0 && tag.frames == nil { tag.frames = UInt32(clamping: frames.count) }
        if tag.flags & 2 != 0 && tag.bytes == nil { tag.bytes = UInt32(clamping: total) }
        if tag.flags & 4 != 0 && tag.toc == nil {
            var table = (0..<100).map { i in
                UInt8(clamping: 256 * (offsets[i * frames.count / 100] + leading) / total)
            }
            table[0] = 0
            tag.toc = table
        }
        var carrier = try tag.buildInfoFrame(header: header)
        if settings.infoFrameEnabled {
            let mode: Int
            switch template.channelMode {
            case .mono: mode = 0
            case .stereo: mode = 1
            case .dualChannel: mode = 2
            case .jointStereo: mode = 3
            }
            try LAMETag.write(
                into: &carrier, offset: 4 + sideBytes + 120, cbr: settings.vbr == nil,
                bitrateKbps: headers.compactMap(\.bitrateKbps).min() ?? 0,
                encoderDelay: 528, zeroPadding: frames.count * template.samplesPerFrame - 528 - sampleCount,
                stereoMode: mode, sampleRate: rate, musicLength: total,
                musicCRC: crc16Reflected(0, audio))
        }
        return carrier + audio
    }
}

/// Packet-oriented adapter for a fixed PCM format. Each packet has one MPEG audio frame.
public final class MP3PacketEncoder {
    public let codecID = "mp3"
    public let waveFormat: UInt16 = 0x55

    public enum Configuration {
        case standard
        case outerLoop(threshold: Double)
        case thresholdInQuiet(offsetDB: Double? = nil)
        case jointStereo(MP3StereoCoding, intensityStartBand: Int? = nil)
        case quality(QualityPreset)
    }

    public let format: MP3Encoder.Settings
    private let encoder: MP3Encoder
    private var output = ArraySlice<MP3Packet>()
    private var flushed = false

    public init(settings: MP3Encoder.Settings) throws {
        var audio = settings
        audio.infoFrameEnabled = false
        audio.xingTag = nil
        encoder = try MP3Encoder(settings: audio)
        format = encoder.settings
    }

    public convenience init(
        sampleRate: Int?, channels: Int?, bitrate: Int? = nil,
        configuration: Configuration = .standard
    ) throws {
        guard let sampleRate, let channels, channels == 1 || channels == 2 else {
            throw MP3EncoderError.invalidConfiguration
        }
        let fallback: Int
        if case .jointStereo = configuration {
            guard channels == 2 else { throw MP3EncoderError.invalidConfiguration }
            fallback = 192_000
        } else {
            fallback = Self.defaultBitrate(sampleRate: sampleRate)
        }
        let bps = bitrate ?? fallback
        guard bps > 0, bps <= 1_000_000 else { throw MP3EncoderError.invalidConfiguration }
        var settings = MP3Encoder.Settings(
            sampleRate: sampleRate, bitrateKbps: bps / 1000,
            channelMode: channels == 1 ? .mono : .stereo)
        switch configuration {
        case .standard: break
        case .outerLoop(let threshold): settings.outerLoopThreshold = threshold
        case .thresholdInQuiet(let offset):
            settings.thresholdInQuiet = true
            settings.thresholdInQuietOffsetDB = offset
        case .jointStereo(let coding, let band):
            settings.channelMode = .jointStereo
            settings.stereo = coding
            settings.intensityStartBand = band
        case .quality(let preset): settings.qualityPreset = preset
        }
        try self.init(settings: settings)
    }

    public static func defaultBitrate(sampleRate: Int) -> Int {
        switch sampleRate {
        case 32_000, 44_100, 48_000: 128_000
        case 16_000, 22_050, 24_000: 64_000
        default: 32_000
        }
    }

    public func sendSamples(_ samples: some Collection<Int16>) throws { try encoder.pushSamples(samples) }
    /// Submits one packed little-endian S16 plane. Sample count is per channel.
    public func sendPCM(_ bytes: [UInt8], sampleCount: Int) throws {
        guard !flushed else { throw MP3EncoderError.alreadyFinished }
        let stride = format.channelMode.channels * 2
        guard bytes.count % stride == 0, bytes.count / stride == sampleCount else {
            throw MP3EncoderError.incompleteSampleFrame
        }
        try encoder.pushSamples(
            Swift.stride(from: 0, to: bytes.count, by: 2).map { index in
                Int16(bitPattern: UInt16(bytes[index]) | UInt16(bytes[index + 1]) << 8)
            })
    }

    public func sendFrame(_ event: MP3DecodeEvent) throws {
        guard !flushed else { throw MP3EncoderError.alreadyFinished }
        guard case .audio(let frame) = event else { throw MP3EncoderError.unsupportedFormatChange }
        guard frame.planes.count == format.channelMode.channels,
            frame.planes.allSatisfy({ $0.count == frame.sampleCount })
        else { throw MP3EncoderError.incompleteSampleFrame }
        let interleaved = (0..<frame.sampleCount).flatMap { i in frame.planes.map { $0[i] } }
        try encoder.pushSamples(interleaved)
    }

    public func flush() throws {
        guard !flushed else { return }
        let bytes = try encoder.finish()
        var pos = 0
        var pts: Int64 = 0
        while pos < bytes.count {
            let header = try MP3FrameHeader.parse(bytes[pos...])
            guard let size = header.frameLength, size <= bytes.count - pos else { throw MP3EncoderError.frameCapacity }
            let duration = Int64(header.samplesPerFrame)
            output.append(
                .init(
                    data: Array(bytes[pos..<pos + size]), pts: pts, duration: duration, offset: pos,
                    timeBaseDenominator: header.sampleRate))
            pos += size
            pts += duration
        }
        flushed = true
    }
    public func receivePacket() throws -> MP3Packet {
        if let first = output.popFirst() { return first }
        throw flushed ? MP3EncoderError.endOfStream : MP3EncoderError.needMore
    }
}
