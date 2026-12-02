import Foundation

extension MP3Encoder {
    struct Block {
        var type = BlockType.long
        var mixed = false
        var side: GranuleChannel {
            var gc = GranuleChannel()
            gc.blockType = type
            gc.windowSwitchingFlag = type != .long
            gc.mixedBlockFlag = mixed
            switch type {
            case .long: gc.region0Count = 20
            case .short:
                gc.region0Count = mixed ? 7 : 8
                gc.region1Count = mixed ? 7 : 12
            case .start, .end:
                gc.region0Count = 7
                gc.region1Count = 63
            }
            return gc
        }
    }

    func analyzeBlocks(_ pcm: [[Float]]) -> (blocks: [[Block]], thresholds: [[XminThresholds?]]) {
        var blocks = Array(repeating: Array(repeating: Block(), count: channels), count: granules)
        var bandThreshold = Array(repeating: [XminThresholds?](repeating: nil, count: channels), count: granules)
        var attacks = Array(repeating: Array(repeating: false, count: granules + 1), count: channels)
        var mixed = attacks
        var decisions = Array(repeating: [MP3WindowDecision?](repeating: nil, count: channels), count: granules)
        for ch in 0..<channels {
            for g in 0...granules {
                let start = g * 576
                var slab = start >= pcm[ch].count ? [] : Array(pcm[ch][start..<min(pcm[ch].count, start + 576)])
                slab.append(contentsOf: repeatElement(0, count: 576 - slab.count))
                if !psycho.isEmpty {
                    var state = psycho[ch]
                    if let summary = state.process(slab.map(Double.init)) {
                        if settings.blockMode == .model2 { attacks[ch][g] = summary.attack }
                        if g < granules {
                            bandThreshold[g][ch] = .fromLayer3Granule(summary, offsetDB: offsetDB)
                            decisions[g][ch] = .init(perceptualEntropy: summary.pe, attack: summary.attack)
                        }
                    }
                    if g < granules { psycho[ch] = state }
                }
                if case .automatic(_, let mixedThreshold) = settings.blockMode {
                    var detector = detectors[ch]
                    attacks[ch][g] = detector.classify(slab)
                    if g < granules { detectors[ch] = detector }
                    if mixedThreshold != nil {
                        var classifier = classifiers[ch]
                        mixed[ch][g] = classifier.classifyMixed(slab)
                        if g < granules { classifiers[ch] = classifier }
                    }
                }
            }
        }
        if !psycho.isEmpty { lastWindowDecisions = decisions }
        let coupled = settings.stereo != .independent || settings.intensityStartBand != nil
        for g in 0..<granules {
            for ch in 0..<channels {
                switch settings.blockMode {
                case .short: blocks[g][ch].type = .short
                case .mixed: blocks[g][ch] = Block(type: .short, mixed: true)
                case .long: break
                case .automatic, .model2:
                    if coupled && ch == 1 {
                        blocks[g][ch] = blocks[g][0]
                        continue
                    }
                    let active = attacks[ch][g] || (coupled && attacks[1][g])
                    let next = attacks[ch][g + 1] || (coupled && attacks[1][g + 1])
                    let promote = !version.isLSF && (mixed[ch][g + 1] || (coupled && mixed[1][g + 1]))
                    let pair = schedulers[ch].step(active, next, mixed: promote)
                    blocks[g][ch] = .init(type: pair.0, mixed: pair.1)
                }
            }
        }
        return (blocks, bandThreshold)
    }

    func spectrum(_ input: [Float], channel: Int, block: Block) -> [Float] {
        let subbands = filters[channel].analyzeGranule(input)
        var result = [Float](repeating: 0, count: 576)
        for sb in 0..<32 {
            var samples = subbands[sb].map(Double.init)
            if !sb.isMultiple(of: 2) {
                for t in stride(from: 1, to: 18, by: 2) { samples[t] = -samples[t] }
            }
            let type = block.mixed && sb < 2 ? BlockType.long : block.type
            let bins: [Float]
            if type == .short {
                bins = mdct[channel][sb].forwardShort(samples)
            } else {
                let window = mdct[channel][sb].forwardOverlap(samples)
                bins = ForwardMDCT.transform(ForwardMDCT.longWindow(window, type: type)).map { Float($0 / 9) }
            }
            result.replaceSubrange(sb * 18..<sb * 18 + 18, with: bins)
        }
        if block.type != .short || block.mixed {
            Self.inverseAlias(&result, subbands: block.type == .short ? 2 : 32)
        }
        if block.type == .short {
            return ForwardMDCT.forwardReorder(
                result, short: true, mixed: block.mixed,
                bandStarts: shortBandStarts(rate, version))
        }
        return result
    }

    static func inverseAlias(_ result: inout [Float], subbands: Int) {
        for sb in 1..<subbands {
            for i in 0..<8 {
                let lo = sb * 18 - 1 - i
                let hi = sb * 18 + i
                let left = result[lo]
                let right = result[hi]
                result[lo] = left * aliasCS[i] + right * aliasCA[i]
                result[hi] = right * aliasCS[i] - left * aliasCA[i]
            }
        }
    }

    func assemble(_ pcm: [[Float]]) throws {
        let (blocks, bandThresholds) = analyzeBlocks(pcm)
        var lines = (0..<granules).map { g in
            (0..<channels).map { ch in
                spectrum(Array(pcm[ch][g * 576..<(g + 1) * 576]), channel: ch, block: blocks[g][ch])
            }
        }
        let intensity = (0..<granules).map { g in coupleIntensity(&lines[g], block: blocks[g][0]) }
        let ms = applyMidSide(&lines, regions: intensity.map(\.msEnd))
        var side = SideInfo(channels: channels, granuleCount: granules)
        var sf = Array(repeating: Array(repeating: ScaleFactors(), count: channels), count: granules)
        var data = [[GranuleChannelData]]()
        for g in 0..<granules {
            var payload = [GranuleChannelData]()
            for ch in 0..<channels {
                if let xmin = bandThresholds[g][ch] { thresholds = xmin }
                let unit = encodeGranule(lines[g][ch], block: blocks[g][ch], intensity: ch == 1 ? intensity[g] : nil)
                side.granules[g][ch] = unit.0
                sf[g][ch] = unit.1
                payload.append(unit.2)
            }
            data.append(payload)
        }
        if settings.scfsiReuse && granules == 2 {
            for ch in 0..<channels where blocks[0][ch].type != .short && blocks[1][ch].type != .short {
                side.scfsi[ch] = Self.reuseGroups(sf[0][ch], sf[1][ch])
            }
        }
        let ext: Int
        if case .automatic = settings.stereo {
            ext = (ms ? 2 : 0) | (settings.intensityStartBand == nil ? 0 : 1)
        } else {
            ext = template.modeExtension
        }
        let header = try MP3FrameHeader(rawValue: template.rawValue & ~0x30 | UInt32(ext << 4))
        let main = try assembleMainData(header, &side, sf, data)
        frames.append(.init(header: header, side: side, mainData: main.bytes))
    }

    static func reuseGroups(_ first: ScaleFactors, _ second: ScaleFactors) -> [Bool] {
        [0..<6, 6..<11, 11..<16, 16..<21].map { first.long[$0] == second.long[$0] }
    }
}
