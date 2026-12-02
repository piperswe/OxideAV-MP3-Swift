import Foundation

public struct Model2Layer3Granule: Sendable {
    public let pe: Double
    public let attack: Bool
    public let en, thm, ratio: [Double]
    public let thmShort, ratioShort: [[Double]]
}

enum Layer3Masking {
    static func snrDB(_ tonality: Double, _ minimum: Double) -> Double {
        fmax(minimum, tonality * MODEL2_LAYER3_TMN_DB + (1 - tonality) * MODEL2_LAYER3_NMT_DB)
    }

    static func noise(_ energy: Double, _ norm: Double, _ snr: Double) -> Double {
        energy * norm * pow(10, snr / 10)
    }

    static func shortThreshold(_ quiet: Double, _ noise: Double) -> Double { fmax(quiet, noise) }

    static func preEchoThreshold(_ quiet: Double, _ noise: Double, _ last: Double, _ beforeLast: Double) -> Double {
        fmax(fmax(quiet, noise), fmax(MODEL2_LAYER3_RPELEV * last, MODEL2_LAYER3_RPELEV2 * beforeLast))
    }

    static func attack(_ pe: Double) -> Bool { pe > LAYER3_PE_SWITCH_THRESHOLD }

    static func compose(long: [Double], short: [Double]) -> [Double]? {
        guard long.count >= MODEL2_LAYER3_CW_LONG_LINES, short.count > (MODEL2_LAYER3_CW_CALC_LINES + 1) / 4 else { return nil }
        return (0..<MODEL2_FFT_LINES).map { line in
            if line < MODEL2_LAYER3_CW_LONG_LINES { return long[line] }
            if line < MODEL2_LAYER3_CW_CALC_LINES { return short[(line + 2) / 4] }
            return MODEL2_LAYER3_CW_ABOVE
        }
    }

    static func energy(_ magnitude: [Double], weights: [Double]? = nil, widths: [Int]) -> [Double]? {
        let count = widths.reduce(0, +)
        guard !widths.isEmpty, widths.allSatisfy({ $0 >= 0 }), count <= magnitude.count,
              count <= (weights?.count ?? magnitude.count) else { return nil }
        var line = 0
        return widths.map { width in
            var sum = 0.0
            for i in line..<(line + width) {
                let r = magnitude[i]
                if let weights { sum += weights[i] * r * r } else { sum += r * r }
            }
            line += width
            return sum
        }
    }

    static func spreadDB(_ i: Int, _ j: Int) -> Double {
        (j >= i ? 3 : 1.5) * Double(j - i)
    }

    static func spreadLinear(_ i: Int, _ j: Int) -> Double {
        let line = pow(10, spreadDB(i, j) / 10)
        return line > MODEL2_LAYER3_SPREAD_LINEAR_MIN ? line : 0
    }

    // The window geometry is fixed for a session. Compute its spreading matrix once.
    static func spreadingMatrix(_ count: Int) -> [[Double]] {
        (0..<count).map { j in (0..<count).map { i in spreadLinear(i, j) } }
    }

    static func spread(_ values: [Double], matrix: [[Double]]) -> [Double] {
        matrix.map { row in
            zip(row, values).reduce(0) { $0 + $1.0 * $1.1 }
        }
    }

    static func partitionsToBands(_ values: [Double], conversion: [Layer3SfbConversion]) -> [Double]? {
        var bands = [Double]()
        for row in conversion {
            guard row.bu >= 0, row.bo > row.bu, row.bo < values.count else { return nil }
            let middle = values[(row.bu + 1)..<row.bo].reduce(0, +)
            bands.append(row.w1 * values[row.bu] + middle + row.w2 * values[row.bo])
        }
        return bands
    }

    static func ratio(threshold: [Double], energy: [Double]) -> [Double]? {
        guard threshold.count == energy.count else { return nil }
        return zip(threshold, energy).map { $1 > 0 ? $0 / $1 : 0 }
    }

    static func perceptualEntropy(energy: [Double], threshold: [Double], widths: [Int]) -> Double? {
        guard energy.count == threshold.count, energy.count == widths.count else { return nil }
        return -energy.indices.reduce(0) { $0 + Double(widths[$1]) * log(threshold[$1] / (energy[$1] + 1)) }
    }

    static func tonality(_ cb: Double) -> Double {
        let value = MODEL2_LAYER3_CONV1 + MODEL2_LAYER3_CONV2 * log(cb)
        return value.isNaN ? value : max(0, min(1, value))
    }
}

struct Model2Layer3PreEcho: Equatable {
    private var last, beforeLast: [Double]
    var partitionCount: Int { last.count }

    init(partitions: Int) {
        last = Array(repeating: 0, count: partitions)
        beforeLast = last
    }

    mutating func step(quiet: [Double], noise: [Double]) -> [Double]? {
        guard quiet.count == partitionCount, noise.count == partitionCount else { return nil }
        let output = noise.indices.map { i in Layer3Masking.preEchoThreshold(quiet[i], noise[i], last[i], beforeLast[i]) }
        beforeLast = last
        last = noise
        return output
    }
}

/// Annex C Model 2 analysis of successive 576-sample granules of one channel.
public struct Model2Layer3State: Equatable {
    private let rate: AnnexDSamplingRate
    private var longWindow = Array(repeating: 0.0, count: 1024)
    private var longPrev = Model2Polar.zeroed(), longPrev2 = Model2Polar.zeroed()
    private var shortWindow = Array(repeating: 0.0, count: 256)
    private var shortPrev = Model2Polar.zeroed(lines: MODEL2_LAYER3_FFT_LINES_SHORT), shortPrev2 = Model2Polar.zeroed(lines: MODEL2_LAYER3_FFT_LINES_SHORT)
    private var preEcho: Model2Layer3PreEcho
    private let longSpread, shortSpread: [[Double]]

    public init?(sampleRate: Int) {
        guard let rate = AnnexDSamplingRate(rawValue: sampleRate) else { return nil }
        self.rate = rate
        preEcho = Model2Layer3PreEcho(partitions: rate.longPartitions.count)
        longSpread = Layer3Masking.spreadingMatrix(rate.longPartitions.count)
        shortSpread = Layer3Masking.spreadingMatrix(rate.shortPartitions.count)
    }

    public var sampleRate: Int { rate.rawValue }

    public mutating func process(_ granule: [Double]) -> Model2Layer3Granule? {
        guard granule.count == MODEL2_LAYER3_SHIFT_LONG else { return nil }
        var shortMagnitudes = [[Double]]()
        var secondCW = [Double]()
        for k in 0..<3 {
            let samples = Array(granule[(k * MODEL2_LAYER3_SHIFT_SHORT)..<((k + 1) * MODEL2_LAYER3_SHIFT_SHORT)])
            shortWindow = model2Reconstruct(window: shortWindow, samples: samples, length: MODEL2_LAYER3_FFT_LEN_SHORT)!
            let spectrum = Model2Polar.spectrum(shortWindow, length: MODEL2_LAYER3_FFT_LEN_SHORT)!
            if k == 1 {
                let predicted = Model2Polar.predict(shortPrev, shortPrev2)!
                secondCW = spectrum.unpredictability(predicted: predicted)!
            }
            shortMagnitudes.append(spectrum.r)
            shortPrev2 = shortPrev
            shortPrev = spectrum
        }

        longWindow = model2Reconstruct(window: longWindow, samples: granule, length: MODEL2_FFT_LEN)!
        let polar = Model2Polar.spectrum(longWindow, length: MODEL2_FFT_LEN)!
        let predicted = Model2Polar.predict(longPrev, longPrev2)!
        let longCW = polar.unpredictability(predicted: predicted, through: MODEL2_LAYER3_CW_LONG_LINES)!
        let cw = Layer3Masking.compose(long: longCW, short: secondCW)!
        longPrev2 = longPrev
        longPrev = polar

        let partitions = rate.longPartitions
        let widths = rate.longPartitionWidths
        let energy = Layer3Masking.energy(polar.r, widths: widths)!
        let weighted = Layer3Masking.energy(polar.r, weights: cw, widths: widths)!
        let ecbb = Layer3Masking.spread(energy, matrix: longSpread)
        let ctb = Layer3Masking.spread(weighted, matrix: longSpread)
        let noise = partitions.indices.map { i in
            let tonality = Layer3Masking.tonality(ecbb[i] > 0 ? ctb[i] / ecbb[i] : 0)
            let snr = Layer3Masking.snrDB(tonality, partitions[i].minvalDB)
            return Layer3Masking.noise(ecbb[i], partitions[i].norm, snr)
        }
        let threshold = preEcho.step(quiet: partitions.map(\.qthr), noise: noise)!
        let pe = Layer3Masking.perceptualEntropy(energy: energy, threshold: threshold, widths: widths)!
        let en = Layer3Masking.partitionsToBands(energy, conversion: rate.longConversion)!
        let thm = Layer3Masking.partitionsToBands(threshold, conversion: rate.longConversion)!
        let ratio = Layer3Masking.ratio(threshold: thm, energy: en)!

        let short = rate.shortPartitions
        let shortWidths = rate.shortPartitionWidths
        var shortThreshold = [[Double]](), shortRatio = [[Double]]()
        for magnitude in shortMagnitudes {
            let shortEnergy = Layer3Masking.energy(magnitude, widths: shortWidths)!
            let spread = Layer3Masking.spread(shortEnergy, matrix: shortSpread)
            let threshold = short.indices.map { i in Layer3Masking.shortThreshold(short[i].qthr, Layer3Masking.noise(spread[i], short[i].norm, short[i].snrDB)) }
            let bandThreshold = Layer3Masking.partitionsToBands(threshold, conversion: rate.shortConversion)!
            let bandEnergy = Layer3Masking.partitionsToBands(shortEnergy, conversion: rate.shortConversion)!
            shortThreshold.append(bandThreshold)
            shortRatio.append(Layer3Masking.ratio(threshold: bandThreshold, energy: bandEnergy)!)
        }
        return Model2Layer3Granule(pe: pe, attack: Layer3Masking.attack(pe), en: en, thm: thm, ratio: ratio,
                                  thmShort: shortThreshold, ratioShort: shortRatio)
    }
}

struct Layer3WindowSwitcher {
    private var state: BlockType = .long
    private var pending: BlockType?

    static func next(_ current: BlockType, attack: Bool) -> BlockType {
        switch current {
        case .long, .end: attack ? .start : .long
        case .start: .short
        case .short: attack ? .short : .end
        }
    }

    static func retrofit(_ previous: BlockType, current: BlockType) -> BlockType {
        current == .short && previous == .long ? .start : previous
    }

    mutating func push(_ pe: Double) -> BlockType? {
        state = Self.next(state, attack: Layer3Masking.attack(pe))
        let emitted = pending.map { Self.retrofit($0, current: state) }
        pending = state
        return emitted
    }

    mutating func finish() -> BlockType? {
        defer { pending = nil }
        return pending
    }
}
