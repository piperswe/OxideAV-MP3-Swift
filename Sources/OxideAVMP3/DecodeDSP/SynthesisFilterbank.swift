import Foundation

struct SynthState {
    // Store sixteen adjacent delay values per vector. The logical ring still
    // advances by 64 scalar values per synthesis row.
    fileprivate var delay = [SIMD16<Double>](repeating: .zero, count: 64)
    fileprivate var position = 0

    func v(_ index: Int) -> Double {
        guard (0..<1024).contains(index) else { return 0 }
        return delay[(position + index / 16) & 63][index % 16]
    }
}

func synthesisCoefficient(_ i: Int, _ k: Int) -> Double {
    cos(Double(16 + i) * Double(2 * k + 1) * Double.pi / 64)
}

private let synthesisMatrix = TransformMatrix<SIMD16<Double>>(inputs: 32, outputs: 64, coefficient: synthesisCoefficient)
private let packedSynthesisWindow = stride(from: 0, to: synthesisWindow.count, by: 16).map { i in
    var vector = SIMD16<Double>.zero
    for lane in 0..<16 { vector[lane] = synthesisWindow[i + lane] }
    return vector
}

@inline(__always)
private func updateSynthesisDelay(_ state: inout SynthState, activeInputs: Int, sample: (Int) -> Double) {
    let position = (state.position + 64 - 4) & 63
    state.position = position
    for group in 0..<4 {
        state.delay[position + group] = synthesisMatrix.group(group, activeInputs: activeInputs, sample: sample)
    }
}

// Figure A.2: alternating runs take the first half of one delay row
// and the second half of the following row. Sum in window order.
@inline(__always)
private func synthesisWindowGroup(_ group: Int, _ state: SynthState) -> SIMD16<Double> {
    let coefficients = packedSynthesisWindow
    var sum = SIMD16<Double>.zero
    for row in 0..<16 {
        let delay = (state.position + 8 * (row / 2) + 6 * (row % 2)) & 63
        sum += state.delay[delay + group] * coefficients[2 * row + group]
    }
    return sum
}

func synthRow(_ samples: [Double], _ state: inout SynthState) -> [Double] {
    updateSynthesisDelay(&state, activeInputs: 32) { samples[$0] }
    return (0..<2).flatMap { group in
        let vector = synthesisWindowGroup(group, state)
        return (0..<16).map { vector[$0] }
    }
}

@inline(__always)
func synthesize<Sample>(
    _ timeRows: [Double], activeSubbands: Int, _ state: inout SynthState,
    into output: inout [Sample], convert: (Float) -> Sample
) {
    for offset in stride(from: 0, to: 576, by: 32) {
        updateSynthesisDelay(&state, activeInputs: activeSubbands) { timeRows[offset + $0] }
        for group in 0..<2 {
            let vector = synthesisWindowGroup(group, state)
            for lane in 0..<16 { output.append(convert(Float(vector[lane]))) }
        }
    }
}

func synthGranule(_ subbandTime: [[Float]], _ state: inout SynthState) -> [Float] {
    let rows = (0..<18).flatMap { t in subbandTime.map { Double($0[t]) } }
    var output = [Float]()
    output.reserveCapacity(576)
    synthesize(rows, activeSubbands: 32, &state, into: &output) { $0 }
    return output
}

func pcmFloatToInt16(_ sample: Float) -> Int16 {
    if sample.isNaN { return 0 }
    let scaled = Double(sample) * 32768
    if scaled >= 32767 { return .max }
    if scaled <= -32768 { return .min }
    // Bias before truncation to round ties away from zero. Double keeps
    // enough precision to distinguish the Float samples next to a tie.
    return Int16(scaled + (scaled < 0 ? -0.5 : 0.5))
}
