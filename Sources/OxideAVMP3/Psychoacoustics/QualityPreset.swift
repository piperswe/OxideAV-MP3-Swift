/// Controls psychoacoustic noise shaping while retaining the selected channel mode and rate.
public enum QualityPreset: String, CaseIterable, Sendable {
    case transparent, high, standard, fast

    public init() { self = .high }

    public static let defaultPreset: QualityPreset = .high

    public var params: QualityPresetParams {
        switch self {
        case .transparent: .init(thresholdOffsetDB: -24, model2Threshold: true, model2BlockType: true)
        case .high: .init(thresholdOffsetDB: -12, model2Threshold: true, model2BlockType: true)
        case .standard: .init(thresholdOffsetDB: 0, model2Threshold: true, model2BlockType: false)
        case .fast: .init(thresholdOffsetDB: 6, model2Threshold: false, model2BlockType: false)
        }
    }
}

public struct QualityPresetParams: Equatable, Sendable {
    public let thresholdOffsetDB: Double
    public let model2Threshold: Bool
    public let model2BlockType: Bool
}
