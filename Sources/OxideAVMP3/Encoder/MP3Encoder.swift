import Foundation

public enum MP3StereoCoding: Equatable, Sendable {
    case independent
    case midSide
    case automatic(threshold: Double = 0.5)
}

public enum MP3BlockMode: Equatable, Sendable {
    case long, short, mixed
    case automatic(threshold: Double, mixedThreshold: Double?)
    case model2
}

public enum MP3EncoderError: Error, Equatable, Sendable {
    case invalidConfiguration, incompleteSampleFrame, alreadyFinished, needMore, endOfStream
    case frameCapacity, unsupportedFormatChange
}

public struct MP3WindowDecision: Equatable, Sendable {
    public let perceptualEntropy: Double
    public let attack: Bool
}

/// Encodes interleaved signed 16-bit PCM. Audio is analyzed as it arrives.
/// The reservoir and optional seek table are finalized when finish() writes the stream.
public final class MP3Encoder {
    public struct Settings {
        public var sampleRate: Int
        public var bitrateKbps: Int
        public var channelMode: ChannelMode
        public var stereo: MP3StereoCoding = .independent
        public var blockMode: MP3BlockMode = .long
        public var crcEnabled = false
        public var infoFrameEnabled = false
        public var vbr: ClosedRange<Int>?
        public var intensityStartBand: Int?
        public var intensityAutoThreshold: Double?
        public var qualityPreset: QualityPreset?
        public var outerLoopThreshold: Double?
        public var thresholdInQuiet = false
        public var thresholdInQuietOffsetDB: Double?
        public var model2Psychoacoustics = false
        public var scfsiReuse = true
        public var xingTag: XingTag?
        public init(sampleRate: Int, bitrateKbps: Int, channelMode: ChannelMode) {
            self.sampleRate = sampleRate
            self.bitrateKbps = bitrateKbps
            self.channelMode = channelMode
        }
    }

    public static let endToEndDelay = 1057
    public internal(set) var settings: Settings
    var template: MP3FrameHeader
    var channels: Int { template.channels }
    var rate: Int { template.sampleRate }
    var version: MPEGVersion { template.version }
    var granules: Int { version.isLSF ? 1 : 2 }
    var sideBytes: Int { template.sideInfoLength }
    static let mpeg1Ladder = MP3FrameHeader.bitrateTables[2]
    static let lsfLadder = MP3FrameHeader.bitrateTables[4]
    var ladder: [Int] { version.isLSF ? Self.lsfLadder : Self.mpeg1Ladder }

    var filters: [AnalysisState]
    var mdct: [[MDCTState]]
    var detectors: [AttackDetector]
    var classifiers: [MixedClassifier]
    var schedulers: [BlockTypeStateMachine]
    var psycho: [Model2Layer3State] = []
    var thresholds: XminThresholds?
    var offsetDB: Double = 0
    public internal(set) var lastWindowDecisions: [[MP3WindowDecision?]] = []
    private var pending: [[Int16]]
    private var samplesReceived = 0
    private var finished = false
    struct Frame {
        let header: MP3FrameHeader
        var extensionBits: Int { header.modeExtension }
        var side: SideInfo
        let mainData: [UInt8]
    }
    var frames: [Frame] = []

    public convenience init(sampleRate: Int, bitrateKbps: Int, channelMode: ChannelMode) throws {
        try self.init(settings: Settings(sampleRate: sampleRate, bitrateKbps: bitrateKbps, channelMode: channelMode))
    }

    public init(settings requested: Settings) throws {
        var config = requested
        let joint = config.stereo != .independent || config.intensityStartBand != nil
        guard !(config.channelMode == .mono && joint), config.channelMode != .jointStereo || joint,
            config.intensityStartBand.map({ (1...20).contains($0) }) ?? true
        else { throw MP3EncoderError.invalidConfiguration }
        if joint { config.channelMode = .jointStereo }
        let base = try makeSilentHeader(
            sampleRate: config.sampleRate, bitrateKbps: config.bitrateKbps, mode: config.channelMode)
        let extensionBits = (config.stereo == .midSide ? 2 : 0) | (config.intensityStartBand == nil ? 0 : 1)
        template = try MP3FrameHeader(rawValue: base.rawValue | UInt32(extensionBits << 4))
        pending = Array(repeating: [], count: base.channels)
        if let range = config.vbr {
            let rates = base.version.isLSF ? Self.lsfLadder : Self.mpeg1Ladder
            guard rates.contains(range.lowerBound), rates.contains(range.upperBound),
                range.upperBound <= config.bitrateKbps
            else {
                throw MP3EncoderError.invalidConfiguration
            }
        }
        let annexD = [32000, 44100, 48000].contains(base.sampleRate)
        if let preset = config.qualityPreset {
            let params = preset.params
            config.outerLoopThreshold = config.outerLoopThreshold ?? 1.0e6
            config.model2Psychoacoustics = params.model2Threshold && annexD
            if config.model2Psychoacoustics {
                offsetDB = params.thresholdOffsetDB
                if params.model2BlockType { config.blockMode = .model2 }
            } else {
                config.thresholdInQuietOffsetDB = params.thresholdOffsetDB
            }
        }
        if config.thresholdInQuiet && config.thresholdInQuietOffsetDB == nil {
            config.thresholdInQuietOffsetDB = config.bitrateKbps / base.channels >= 96 ? -12 : 0
        }
        if let offset = config.thresholdInQuietOffsetDB {
            config.outerLoopThreshold = config.outerLoopThreshold ?? 1.0e6
            thresholds = XminThresholds.thresholdInQuiet(
                sampleRate: base.sampleRate, version: base.version, offsetDB: offset)
        }
        if config.model2Psychoacoustics {
            thresholds = nil
            guard annexD, config.outerLoopThreshold != nil else { throw MP3EncoderError.invalidConfiguration }
        }
        guard config.blockMode != .model2 || config.model2Psychoacoustics else {
            throw MP3EncoderError.invalidConfiguration
        }
        var attackThreshold = 10.0
        var mixedThreshold = 4.0
        if case .automatic(let attack, let mixed) = config.blockMode {
            attackThreshold = AttackDetector(threshold: attack).threshold
            mixedThreshold = MixedClassifier(threshold: mixed ?? 4).threshold
            config.blockMode = .automatic(threshold: attackThreshold, mixedThreshold: mixed.map { _ in mixedThreshold })
        }
        if config.intensityStartBand != nil {
            switch config.blockMode {
            case .mixed where config.stereo != .independent, .automatic(_, .some):
                throw MP3EncoderError.invalidConfiguration
            default: break
            }
        }
        if let threshold = config.intensityAutoThreshold {
            config.intensityAutoThreshold = threshold.isNaN ? threshold : min(1, max(0, threshold))
        }
        if case .automatic(let threshold) = config.stereo {
            config.stereo = .automatic(threshold: threshold.isNaN ? threshold : min(1, max(0, threshold)))
        }
        self.settings = config
        filters = Array(repeating: AnalysisState(), count: base.channels)
        mdct = Array(repeating: Array(repeating: MDCTState(), count: 32), count: base.channels)
        detectors = Array(repeating: AttackDetector(threshold: attackThreshold), count: base.channels)
        classifiers = Array(repeating: MixedClassifier(threshold: mixedThreshold), count: base.channels)
        schedulers = Array(repeating: BlockTypeStateMachine(), count: base.channels)
        if config.model2Psychoacoustics {
            psycho = (0..<base.channels).map { _ in Model2Layer3State(sampleRate: config.sampleRate)! }
        }
    }

    public func pushSamples(_ samples: some Collection<Int16>) throws {
        guard !finished else { throw MP3EncoderError.alreadyFinished }
        for (index, sample) in samples.enumerated() {
            pending[index % channels].append(sample)
        }
        samplesReceived += samples.count / channels
        try processPending(flushing: false)
    }

    private func processPending(flushing: Bool) throws {
        let frameSize = template.samplesPerFrame
        let lookahead: Int
        switch settings.blockMode {
        case .model2, .automatic: lookahead = 576
        default: lookahead = 0
        }
        var consumed = 0
        defer {
            for ch in pending.indices { pending[ch].removeFirst(min(pending[ch].count, consumed)) }
        }
        while flushing
            ? pending.contains(where: { $0.count > consumed })
            : pending.allSatisfy({ $0.count - consumed >= frameSize + lookahead })
        {
            let pcm = pending.map { samples -> [Float] in
                let end = min(consumed + frameSize + lookahead, samples.count)
                var normalized = samples[min(consumed, end)..<end].map { Float($0) / 32768 }
                if normalized.count < frameSize {
                    normalized.append(contentsOf: repeatElement(0, count: frameSize - normalized.count))
                }
                return normalized
            }
            try assemble(pcm)
            consumed += frameSize
        }
    }

    public func finish() throws -> [UInt8] {
        guard !finished else { throw MP3EncoderError.alreadyFinished }
        let input = samplesReceived
        let spf = template.samplesPerFrame
        if input > 0 {
            let frameCount = (input + Self.endToEndDelay + spf - 1) / spf
            for ch in pending.indices {
                let needed = (frameCount - frames.count) * spf - pending[ch].count
                if needed > 0 { pending[ch].append(contentsOf: repeatElement(0, count: needed)) }
            }
        }
        try processPending(flushing: true)
        guard !frames.isEmpty else {
            finished = true
            return []
        }
        let bytes = try serialize(sampleCount: input)
        finished = true
        frames.removeAll()
        return bytes
    }

    public func finish(to url: URL) throws {
        try Data(finish()).write(to: url, options: .atomic)
    }
}
