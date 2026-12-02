// Runtime controls corresponding to the native stream encoder.
extension MP3Encoder {
    public var installedThresholds: XminThresholds? { thresholds }

    public func setPerBandThresholds(_ values: XminThresholds) throws {
        guard settings.outerLoopThreshold != nil else { throw MP3EncoderError.invalidConfiguration }
        thresholds = values
        psycho.removeAll()
        settings.model2Psychoacoustics = false
        lastWindowDecisions = []
        if settings.blockMode == .model2 { try setBlockMode(.long) }
    }

    public func enableModel2() throws {
        guard settings.outerLoopThreshold != nil,
            let state = Model2Layer3State(sampleRate: rate)
        else { throw MP3EncoderError.invalidConfiguration }
        thresholds = nil
        psycho = Array(repeating: state, count: channels)
        lastWindowDecisions = []
        offsetDB = 0
        settings.model2Psychoacoustics = true
    }

    public func setPerBandThresholds(from state: inout Model2Layer3State, granule: [Double]) throws {
        guard settings.outerLoopThreshold != nil, [32000, 44100, 48000].contains(rate),
            let summary = state.process(granule)
        else { throw MP3EncoderError.invalidConfiguration }
        thresholds = .fromLayer3Granule(summary)
    }

    public func windowDecision(granule: Int, channel: Int) -> MP3WindowDecision? {
        guard lastWindowDecisions.indices.contains(granule),
            lastWindowDecisions[granule].indices.contains(channel)
        else { return nil }
        return lastWindowDecisions[granule][channel]
    }

    public func setBlockMode(_ mode: MP3BlockMode) throws {
        if mode == .model2 && psycho.isEmpty { throw MP3EncoderError.invalidConfiguration }
        if mode == .mixed && settings.intensityStartBand != nil && settings.stereo != .independent {
            throw MP3EncoderError.invalidConfiguration
        }
        if case .automatic(let attack, let mixed) = mode {
            guard mixed == nil || settings.intensityStartBand == nil else { throw MP3EncoderError.invalidConfiguration }
            detectors = Array(repeating: AttackDetector(threshold: attack), count: channels)
            classifiers = Array(repeating: MixedClassifier(threshold: mixed ?? 4), count: channels)
            settings.blockMode = .automatic(
                threshold: detectors[0].threshold,
                mixedThreshold: mixed.map { _ in classifiers[0].threshold })
        } else {
            settings.blockMode = mode
        }
        schedulers = Array(repeating: BlockTypeStateMachine(), count: channels)
    }

    public func setQualityPreset(_ preset: QualityPreset) throws {
        guard settings.outerLoopThreshold != nil else { throw MP3EncoderError.invalidConfiguration }
        let params = preset.params
        if settings.blockMode == .model2 { try setBlockMode(.long) }
        if params.model2Threshold && [32000, 44100, 48000].contains(rate) {
            try enableModel2()
            offsetDB = params.thresholdOffsetDB
            if params.model2BlockType { try setBlockMode(.model2) }
        } else {
            try setPerBandThresholds(
                .thresholdInQuiet(
                    sampleRate: rate, version: version,
                    offsetDB: params.thresholdOffsetDB))
        }
        settings.qualityPreset = preset
    }

    public func enableVBR(minimum: Int, maximum: Int) throws {
        guard minimum <= maximum, maximum <= settings.bitrateKbps,
            ladder.contains(minimum), ladder.contains(maximum)
        else { throw MP3EncoderError.invalidConfiguration }
        settings.vbr = minimum...maximum
    }

    public func enableInfoFrame() { settings.infoFrameEnabled = true }

    public func enableXingInfo(_ template: XingTag) { settings.xingTag = template }

    public func setProtectionBit(_ enabled: Bool) { settings.crcEnabled = enabled }
    public func setSCFSIReuse(_ enabled: Bool) { settings.scfsiReuse = enabled }

    public func setAutomaticStereoThreshold(_ threshold: Double) {
        if case .automatic = settings.stereo {
            settings.stereo = .automatic(threshold: threshold.isNaN ? threshold : min(1, max(0, threshold)))
        }
    }

    public func setAutomaticIntensityThreshold(_ threshold: Double) {
        if settings.intensityAutoThreshold != nil {
            settings.intensityAutoThreshold = threshold.isNaN ? threshold : min(1, max(0, threshold))
        }
    }

    public func enableIntensityStereo(startBand: Int) throws {
        guard channels == 2, (1...20).contains(startBand) else { throw MP3EncoderError.invalidConfiguration }
        settings.intensityStartBand = startBand
        settings.channelMode = .jointStereo
        template = try MP3FrameHeader(rawValue: template.rawValue & ~0xf0 | 0x50)
    }
}
