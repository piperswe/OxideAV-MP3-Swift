import Foundation

/// An exact presentation time expressed in ticks of 1/timeBaseDenominator seconds.
public struct MP3Timestamp: Equatable, Sendable {
    public let ticks: Int64
    public let timeBaseDenominator: Int

    public init(ticks: Int64, timeBaseDenominator: Int) {
        self.ticks = ticks
        self.timeBaseDenominator = timeBaseDenominator
    }
}

public struct MP3Packet: Equatable, Sendable {
    public let data: [UInt8]
    public let pts: Int64
    public var dts: Int64 { pts }
    public let duration: Int64
    public let isKeyframe: Bool
    public let offset: Int
    public let timeBaseDenominator: Int
    public var timestamp: MP3Timestamp { .init(ticks: pts, timeBaseDenominator: timeBaseDenominator) }

    public init(data: [UInt8], pts: Int64 = 0, duration: Int64 = 0, isKeyframe: Bool = true,
                offset: Int = 0, timeBaseDenominator: Int = 44100) {
        self.data = data
        self.pts = pts
        self.duration = duration
        self.isKeyframe = isKeyframe
        self.offset = offset
        self.timeBaseDenominator = timeBaseDenominator
    }
}

public struct MP3Tags: Equatable, Sendable {
    public let id3v2Size: Int
    public var id3v2Present: Bool { id3v2Size != 0 }
    public let id3v1Present: Bool
}

public enum MP3ContainerError: Error, Equatable, Sendable {
    case id3OverrunsFile, noAudio, noSync, negativeSeek, invalidTimeBase
}

/// Reads MPEG Audio elementary streams. Packet timestamps use units of
/// 1/sampleRate, including after a change of sampling frequency.
public final class MP3Demuxer {
    public let tags: MP3Tags
    public let xing: XingTag?
    public let lame: LAMETag?
    public let firstFrameOffset: Int
    public let firstAudioFrameOffset: Int
    public let layerChangeOffset: Int?
    public let audioEndOffset: Int
    public let audioFrameCount: Int
    public let framingSwitchCount: Int
    public let sampleRate: Int
    public let channels: Int
    public let layer: MPEGLayer
    public let bitrate: Int
    public let durationSamples: Int64
    public var encoderDelaySamples: Int? { lame?.encoderDelay }
    public var zeroPaddingSamples: Int? { lame?.zeroPadding }
    public var trimmedDurationSamples: Int64 {
        max(0, durationSamples - Int64(encoderDelaySamples ?? 0) - Int64(zeroPaddingSamples ?? 0))
    }
    public var durationMicroseconds: Int64 {
        let rate = Int64(sampleRate)
        return (trimmedDurationSamples / rate) * 1_000_000 + (trimmedDurationSamples % rate) * 1_000_000 / rate
    }
    public var isVBR: Bool { xing?.id == .xing }

    private static let clock: Int64 = 14_112_000
    private static func ticks(_ header: MP3FrameHeader) -> Int64 {
        Int64(header.samplesPerFrame) * (clock / Int64(header.sampleRate))
    }

    private struct SeekPoint {
        let offset: Int
        let ticks: Int64
        let state: FramerState
    }

    private let frames: MPEGFraming
    private let index: [SeekPoint]
    private var cursor: Int
    private var state: FramerState
    private var ticks: Int64 = 0

    public convenience init(contentsOf url: URL) throws {
        try self.init(data: Data(contentsOf: url, options: .mappedIfSafe))
    }

    public init(data: Data) throws {
        // Foundation slices preserve their base index. File offsets start at zero.
        let bytes = data.startIndex == 0 ? data : Data(data)
        let file = MPEGFraming(data: bytes, end: bytes.count)
        let lead = file.id3Length(at: 0, validate: false) ?? 0
        guard lead <= bytes.count else { throw MP3ContainerError.id3OverrunsFile }
        let trailer = file.matches("TAG", at: bytes.count - 128)
        let end = bytes.count - (trailer ? 128 : 0)
        guard lead < end else { throw MP3ContainerError.noAudio }
        tags = MP3Tags(id3v2Size: lead, id3v1Present: trailer)
        let framing = MPEGFraming(data: bytes, end: end)
        var after = FramerState()
        guard let first = framing.next(from: lead, state: &after, maxSkip: 4096) else {
            throw MP3ContainerError.noSync
        }
        let initialBase = after.freeBase ?? 0
        firstFrameOffset = first.offset
        let firstBytes = Array(bytes[first.offset..<first.end])
        let located = XingTag.locate(in: firstBytes, header: first.header)
        xing = located?.tag
        lame = located.flatMap { try? LAMETag(frame: firstBytes, offset: $0.offset + $0.tag.encodedLength) }

        var firstAudio: LocatedFrame?
        var before = FramerState()
        var prior: FramingKey?
        var points: [SeekPoint] = []
        var count = 0
        var switches = 0
        var elapsed: Int64 = 0
        var change: Int?
        var frame: LocatedFrame? = first
        while let current = frame {
            if let firstAudio, current.header.layer != firstAudio.header.layer {
                change = current.offset
                break
            }
            if !current.isInformation {
                if firstAudio == nil { firstAudio = current }
                if count.isMultiple(of: 32) {
                    points.append(SeekPoint(offset: current.offset, ticks: elapsed, state: before))
                }
                let key = FramingKey(current.header)
                if let prior, prior != key { switches += 1 }
                prior = key
                elapsed += Self.ticks(current.header)
                count += 1
            }
            before = after
            frame = framing.next(from: current.end, state: &after)
        }

        let header = (firstAudio ?? first).header
        layer = header.layer
        sampleRate = header.sampleRate
        channels = header.channels
        bitrate = first.header.bitrateKbps.map { $0 * 1000 } ?? initialBase * 8 * first.header.sampleRate / first.header.samplesPerFrame
        durationSamples = elapsed / (Self.clock / Int64(sampleRate))
        firstAudioFrameOffset = firstAudio?.offset ?? first.end
        audioEndOffset = change ?? end
        layerChangeOffset = change
        audioFrameCount = count
        framingSwitchCount = switches
        cursor = firstAudioFrameOffset
        state = points.first?.state ?? after
        frames = MPEGFraming(data: bytes, end: audioEndOffset)
        index = points
    }

    public func nextPacket() -> MP3Packet? {
        while let frame = frames.next(from: cursor, state: &state) {
            cursor = frame.end
            if frame.isInformation { continue }
            let pts = ticks / (Self.clock / Int64(sampleRate))
            ticks += Self.ticks(frame.header)
            let duration = ticks / (Self.clock / Int64(sampleRate)) - pts
            let start = frame.offset + (frame.header.crcProtected ? 6 : 4)
            var independent = true
            if frame.header.layer == .layerIII {
                independent = frames.data[start] == 0 && (frame.header.version.isLSF || frames.data[start + 1] & 0x80 == 0)
            }
            return MP3Packet(data: Array(frames.data[frame.offset..<frame.end]), pts: pts, duration: duration,
                             isKeyframe: independent, offset: frame.offset, timeBaseDenominator: sampleRate)
        }
        cursor = audioEndOffset
        return nil
    }

    /// Lands at the start of the frame containing the requested PTS, or at EOF.
    @discardableResult public func seek(to pts: Int64) throws -> Int64 {
        guard pts >= 0 else { throw MP3ContainerError.negativeSeek }
        let target = min(pts, durationSamples)
        let scale = Self.clock / Int64(sampleRate)
        var low = 0
        var high = index.count
        while low < high {
            let mid = low + (high - low) / 2
            if index[mid].ticks / scale <= target { low = mid + 1 } else { high = mid }
        }
        guard low > 0 else { cursor = audioEndOffset; return 0 }
        let point = index[low - 1]
        cursor = point.offset
        state = point.state
        ticks = point.ticks
        while true {
            var nextState = state
            guard let frame = frames.next(from: cursor, state: &nextState) else { break }
            if !frame.isInformation {
                let after = ticks + Self.ticks(frame.header)
                if after / scale > target { break }
                ticks = after
            }
            cursor = frame.end
            state = nextState
        }
        return ticks / scale
    }

    /// Accepts a timestamp from any positive time base. The result uses the stream's initial sample rate.
    @discardableResult public func seek(to timestamp: MP3Timestamp) throws -> MP3Timestamp {
        guard timestamp.ticks >= 0 else { throw MP3ContainerError.negativeSeek }
        guard timestamp.timeBaseDenominator > 0 else { throw MP3ContainerError.invalidTimeBase }
        let divisor = UInt64(timestamp.timeBaseDenominator)
        let product = UInt64(timestamp.ticks).multipliedFullWidth(by: UInt64(sampleRate))
        let target = product.high >= divisor ? durationSamples : Int64(clamping: divisor.dividingFullWidth(product).quotient)
        return MP3Timestamp(ticks: try seek(to: target), timeBaseDenominator: sampleRate)
    }

    public static func probe(_ data: Data, fileExtension: String? = nil) -> Int {
        let bytes = data.startIndex == 0 ? data : Data(data)
        let framing = MPEGFraming(data: bytes, end: bytes.count)
        func candidate(at offset: Int) -> Bool {
            guard let h = framing.header(at: offset) else { return false }
            guard h.layer != .layerIII, let length = h.frameLength, bytes.count - offset - length >= 4 else { return true }
            guard let next = framing.header(at: offset + length) else { return false }
            return h.layer == next.layer && h.version == next.version && h.sampleRate == next.sampleRate
        }
        if let offset = framing.id3Length(at: 0, validate: false), candidate(at: offset) { return 100 }
        guard candidate(at: 0) else { return 0 }
        return ["mp1", "mp2", "mp3"].contains(fileExtension ?? "") ? 100 : 75
    }
}
