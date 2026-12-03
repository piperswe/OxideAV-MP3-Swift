// Ported from OxideAV MP3 v0.1.4, src/codec_decoder.rs. See LICENSE.
import Foundation

/// Layout of the signed 16-bit planar PCM returned by the decoder.
public enum MP3ChannelLayout: Equatable, Sendable {
    case mono
    case stereo
    /// Two independent programmes encoded in dual-channel mode.
    case dualChannel
}

/// One signed, native-endian Int16 plane per channel.
public enum MP3PCMSampleFormat: Equatable, Sendable {
    case int16Planar
}

public struct MP3PCMFormat: Equatable, Sendable {
    public var sampleFormat: MP3PCMSampleFormat { .int16Planar }
    public let sampleRate: Int
    public let layout: MP3ChannelLayout
    public var channels: Int { layout == .mono ? 1 : 2 }

    public init(sampleRate: Int, layout: MP3ChannelLayout) {
        self.sampleRate = sampleRate
        self.layout = layout
    }

    init(_ header: MP3FrameHeader) {
        sampleRate = header.sampleRate
        switch header.channelMode {
        case .mono: layout = .mono
        case .dualChannel: layout = .dualChannel
        case .jointStereo, .stereo: layout = .stereo
        }
    }
}

public struct MP3PCMFrame: Equatable, Sendable {
    public let format: MP3PCMFormat
    public let pts: Int64?
    public let planes: [[Int16]]
    public var sampleCount: Int { planes.first?.count ?? 0 }

    public init(format: MP3PCMFormat, pts: Int64? = nil, planes: [[Int16]]) {
        self.format = format
        self.pts = pts
        self.planes = planes
    }
}

public enum MP3DecodeEvent: Equatable, Sendable {
    case audio(MP3PCMFrame)
    /// Delivered immediately before the first frame of a new PCM format.
    case streamParameters(MP3PCMFormat)
}

public enum MP3DecoderError: Error, Equatable, Sendable {
    case invalidChannelCount
    case unsupportedLayer
    case truncatedPacket
    case needMore
    case endOfStream
    case alreadyFlushed
}

/// Stateful MPEG-1, MPEG-2 and MPEG-2.5 Layer III decoder.
/// One input packet is one complete MPEG audio frame.
public final class MP3Decoder {
    private var reservoir = Reservoir()
    private var imdct = [IMDCTState(), IMDCTState()]
    private var synthesis = [SynthState(), SynthState()]
    private var queued = ArraySlice<MP3PCMFrame>()
    private var flushed = false
    private var shown: MP3PCMFormat?
    private var announced: MP3PCMFormat?
    private var decodedFormat: MP3PCMFormat?

    /// The initial header or the format of the most recently delivered event.
    public var outputParameters: MP3PCMFormat? { shown ?? announced }
    public private(set) var outputParametersGeneration: UInt64 = 0

    public let codecID = "mp3"

    public init() {}

    /// Hints allow factory callers to validate channel geometry. Each frame header
    /// supplies the actual output format, including after a rate or mode switch.
    public convenience init(sampleRate: Int = 44_100, channels: Int) throws {
        guard channels == 1 || channels == 2 else { throw MP3DecoderError.invalidChannelCount }
        self.init()
    }

    public func sendPacket(_ packet: MP3Packet) throws {
        try sendFrameBytes(packet.data, pts: packet.pts)
    }

    public func sendFrameBytes(_ bytes: [UInt8], pts: Int64? = nil) throws {
        guard !flushed else { throw MP3DecoderError.alreadyFlushed }
        guard bytes.count >= 4 else { throw MP3DecoderError.truncatedPacket }
        let header = try MP3FrameHeader.parse(bytes)
        guard header.layer == .layerIII else { throw MP3DecoderError.unsupportedLayer }
        let format = MP3PCMFormat(header)
        if let previous = decodedFormat, previous != format {
            clearFilterState()
        }
        decodedFormat = format

        // Free-format frames carry no bitrate; their packet boundary supplies the length.
        let length = header.frameLength ?? bytes.count
        let start = header.crcProtected ? 6 : 4
        guard length <= bytes.count, length > start else { throw MP3DecoderError.truncatedPacket }
        let side = try parseSideInfo(header, Array(bytes[start..<length].prefix(32)))
        let mainStart = start + side.byteLength
        guard mainStart <= length else { throw MP3DecoderError.truncatedPacket }
        let slot = Array(bytes[mainStart..<length])
        let planes: [[Int16]]
        if let run = try? reservoir.assemble(side.mainDataBegin, slot) {
            planes = try decodeGranules(run, side, header)
        } else {
            // Keep the frame on the timeline after a cut/seek. assemble has
            // already saved this slot for the following frame's back pointer.
            planes = Array(repeating: Array(repeating: 0, count: header.samplesPerFrame), count: side.channels)
        }
        if shown == nil && announced == nil { announced = format }
        queued.append(MP3PCMFrame(format: format, pts: pts, planes: planes))
    }

    private func decodeGranules(_ bytes: [UInt8], _ side: SideInfo, _ header: MP3FrameHeader) throws -> [[Int16]] {
        let factors = try decodeScalefactors(header, side, bytes)
        var planes = (0..<side.channels).map { _ in
            var plane = [Int16]()
            plane.reserveCapacity(header.samplesPerFrame)
            return plane
        }
        var offset = 0
        for gr in 0..<side.granuleCount {
            var spectra = [[Float]]()
            for ch in 0..<side.channels {
                let gc = side.granules[gr][ch]
                let part2 = factors.part2Bits[gr][ch]
                var reader = MainDataReader(bytes, bitPosition: offset + part2)
                let quantized = try decodeHuffman(&reader, gc, max(0, gc.part23Length - part2), header.sampleRate, header.version)
                // Trailing zero lines remain zero under the coded gain and scalefactors.
                let lineLimit = quantized.lastIndex { $0 != 0 }.map { $0 + 1 } ?? 0
                let spectrum = requantize(
                    quantized, gc, factors.granules[gr][ch], header.sampleRate, header.version, lineLimit: lineLimit)
                spectra.append(reorder(spectrum, gc, header.sampleRate, header.version))
                offset += gc.part23Length
            }
            if header.channelMode == .jointStereo {
                var right = spectra.removeLast()
                processStereo(&spectra[0], &right, factors.granules[gr][1], side.granules[gr][1],
                              header.modeExtension, header.sampleRate, header.version)
                spectra.append(right)
            }
            for ch in 0..<side.channels {
                let gc = side.granules[gr][ch]
                let (rows, active) = imdctTimeRows(aliasReduce(spectra[ch], gc), gc, &imdct[ch])
                synthesize(rows, activeSubbands: active, &synthesis[ch], into: &planes[ch], convert: pcmFloatToInt16)
            }
        }
        return planes
    }

    public func receiveFrame() throws -> MP3DecodeEvent {
        guard let frame = queued.first else {
            throw flushed ? MP3DecoderError.endOfStream : MP3DecoderError.needMore
        }
        if let previous = shown, previous != frame.format {
            outputParametersGeneration &+= 1
            shown = frame.format
            announced = nil
            return .streamParameters(frame.format)
        }
        shown = frame.format
        announced = nil
        queued.removeFirst()
        if queued.isEmpty { queued = [] }
        return .audio(frame)
    }

    public func flush() { flushed = true }

    public func reset() {
        clearFilterState()
        queued = []
        flushed = false
        decodedFormat = nil
    }

    private func clearFilterState() {
        reservoir = Reservoir()
        imdct = [IMDCTState(), IMDCTState()]
        synthesis = [SynthState(), SynthState()]
    }

    public static func decode(data: Data) throws -> [MP3PCMFrame] {
        try decode(try MP3Demuxer(data: data))
    }

    public static func decode(contentsOf url: URL) throws -> [MP3PCMFrame] {
        try decode(try MP3Demuxer(contentsOf: url))
    }

    private static func decode(_ demuxer: MP3Demuxer) throws -> [MP3PCMFrame] {
        let decoder = MP3Decoder()
        var frames = [MP3PCMFrame]()
        while let packet = demuxer.nextPacket() {
            try decoder.sendPacket(packet)
            while true {
                do {
                    if case let .audio(frame) = try decoder.receiveFrame() { frames.append(frame) }
                } catch MP3DecoderError.needMore {
                    break
                }
            }
        }
        return frames
    }
}
