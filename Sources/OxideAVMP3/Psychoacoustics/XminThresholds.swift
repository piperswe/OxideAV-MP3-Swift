import Foundation

func dbToXfsfEnergy(_ db: Double) -> Double { DEFAULT_XMIN_DB_TO_OUTER_LOOP_SCALE * pow(10, db / 10) }

/// Quantization distortion limits in scalefactor-band order. Short blocks carry three windows per band.
public struct XminThresholds: Equatable, Sendable {
    public let long: [Double]
    public let short: [[Double]]
    public let mixedLong: [Double]
    public let mixedShort: [[Double]]

    public enum DimensionError: Error, Equatable, Sendable {
        case longBandCount(mixed: Bool, actual: Int)
        case shortBandCount(mixed: Bool, actual: Int)
        case shortWindowCount(mixed: Bool, band: Int, actual: Int)
    }

    /// Constructs per-band thresholds. Each long array has 21 bands. Each short
    /// array has 12 bands, each containing the three window thresholds in order.
    public init(long: [Double], short: [[Double]], mixedLong: [Double], mixedShort: [[Double]]) throws {
        for (mixed, longBands, shortBands) in [(false, long, short), (true, mixedLong, mixedShort)] {
            guard longBands.count == LAYER3_SFB_CONV_LONG_BANDS else {
                throw DimensionError.longBandCount(mixed: mixed, actual: longBands.count)
            }
            guard shortBands.count == LAYER3_SFB_CONV_SHORT_BANDS else {
                throw DimensionError.shortBandCount(mixed: mixed, actual: shortBands.count)
            }
            for (band, windows) in shortBands.enumerated() where windows.count != 3 {
                throw DimensionError.shortWindowCount(mixed: mixed, band: band, actual: windows.count)
            }
        }
        self.init(uncheckedLong: long, short: short, mixedLong: mixedLong, mixedShort: mixedShort)
    }

    private init(uncheckedLong: [Double], short: [[Double]], mixedLong: [Double], mixedShort: [[Double]]) {
        self.long = uncheckedLong
        self.short = short
        self.mixedLong = mixedLong
        self.mixedShort = mixedShort
    }

    public static func uniform(_ value: Double) -> Self {
        let long = Array(repeating: value, count: 21)
        let short = Array(repeating: Array(repeating: value, count: 3), count: 12)
        return Self(uncheckedLong: long, short: short, mixedLong: long, mixedShort: short)
    }

    public static func thresholdInQuietLong(
        sampleRate: Int, version: MPEGVersion, bitrateKbpsPerChannel: Int, shortUniformFallback: Double
    ) -> Self {
        let bands = quietBands(starts: longBandStarts(sampleRate, version), sampleRate: sampleRate,
                               transformLength: 1152, count: 21, offsetDB: bitrateKbpsPerChannel >= 96 ? -12 : 0)
        let fallback = uniform(shortUniformFallback)
        return Self(uncheckedLong: bands, short: fallback.short, mixedLong: fallback.long, mixedShort: fallback.short)
    }

    public static func thresholdInQuiet(sampleRate: Int, version: MPEGVersion, bitrateKbpsPerChannel: Int) -> Self {
        thresholdInQuiet(sampleRate: sampleRate, version: version, offsetDB: bitrateKbpsPerChannel >= 96 ? -12 : 0)
    }

    public static func thresholdInQuiet(sampleRate: Int, version: MPEGVersion, offsetDB: Double) -> Self {
        let long = quietBands(starts: longBandStarts(sampleRate, version), sampleRate: sampleRate,
                              transformLength: 1152, count: 21, offsetDB: offsetDB)
        let short = quietBands(starts: shortBandStarts(sampleRate, version), sampleRate: sampleRate,
                               transformLength: 384, count: 12, offsetDB: offsetDB).map { Array(repeating: $0, count: 3) }
        return Self(uncheckedLong: long, short: short, mixedLong: long, mixedShort: short)
    }

    static func quietThresholdDB(at hz: Double) -> Double {
        let anchors = [(62.5, 33.44), (125.0, 19.20), (187.5, 13.87), (250.0, 11.01),
                       (312.5, 9.20), (3375.0, -4.97), (15000.0, 51.04)]
        if hz <= anchors[0].0 { return anchors[0].1 }
        for (low, high) in zip(anchors, anchors.dropFirst()) where hz <= high.0 {
            let t = (log10(hz) - log10(low.0)) / (log10(high.0) - log10(low.0))
            return low.1 + t * (high.1 - low.1)
        }
        return anchors[anchors.count - 1].1
    }

    private static func quietBands(
        starts: [Int], sampleRate: Int, transformLength: Double, count: Int, offsetDB: Double
    ) -> [Double] {
        let lineToHz = Double(sampleRate) / transformLength
        return (0..<count).map { band in
            let centre = sqrt(max(0.5, Double(starts[band])) * max(0.5, Double(starts[band + 1]) - 1))
            return dbToXfsfEnergy(quietThresholdDB(at: centre * lineToHz) + offsetDB)
        }
    }

    public static func fromLayer3Granule(_ granule: Model2Layer3Granule, offsetDB: Double = 0) -> Self {
        let anchor = dbToXfsfEnergy(offsetDB)
        let thresholds = (granule.thm + granule.thmShort.flatMap { $0 }).filter { $0 > 0 }
        guard let smallest = thresholds.min() else { return uniform(anchor) }
        let scale = anchor / exp(thresholds.reduce(0) { $0 + log($1) } / Double(thresholds.count))
        let floor = smallest * scale
        func mapped(_ values: [Double], _ index: Int) -> Double {
            values.indices.contains(index) && values[index] > 0 ? values[index] * scale : floor
        }
        let long = (0..<LAYER3_SFB_CONV_LONG_BANDS).map { mapped(granule.thm, $0) }
        let short = (0..<LAYER3_SFB_CONV_SHORT_BANDS).map { band in
            (0..<3).map { window in
                granule.thmShort.indices.contains(window) ? mapped(granule.thmShort[window], band) : floor
            }
        }
        return Self(uncheckedLong: long, short: short, mixedLong: long, mixedShort: short)
    }
}
