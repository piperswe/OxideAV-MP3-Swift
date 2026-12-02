import Foundation

struct SynthState {
    fileprivate var delay = [Double](repeating: 0, count: 1024)
    fileprivate var position = 0

    func v(_ index: Int) -> Double {
        (0..<1024).contains(index) ? delay[(position + index) & 1023] : 0
    }
}

func synthesisCoefficient(_ i: Int, _ k: Int) -> Double {
    cos(Double(16 + i) * Double(2 * k + 1) * Double.pi / 64)
}

private let synthesisMatrix = (0..<32).flatMap { k in (0..<64).map { i in synthesisCoefficient(i, k) } }

func synthRow(_ samples: [Double], _ state: inout SynthState) -> [Double] {
    state.position = (state.position + 1024 - 64) & 1023
    let position = state.position
    var matrixed = [Double](repeating: 0, count: 64)
    for k in 0..<32 {
        for i in 0..<64 {
            matrixed[i] += synthesisMatrix[k * 64 + i] * samples[k]
        }
    }
    state.delay.replaceSubrange(position..<position + 64, with: matrixed)

    // Figure A.2. Each 64-element segment of U takes the first half of
    // one delay row and the second half of the following row.
    var output = [Double](repeating: 0, count: 32)
    for row in 0..<16 {
        let base = 32 * row
        let delay = (position + 128 * (row / 2) + 96 * (row % 2)) & 1023
        for i in 0..<32 {
            output[i] += state.delay[delay + i] * synthesisWindow[base + i]
        }
    }
    return output
}

func synthGranule(_ subbandTime: [[Float]], _ state: inout SynthState) -> [Float] {
    var output = [Float]()
    output.reserveCapacity(576)
    for t in 0..<18 {
        let row = subbandTime.map { Double($0[t]) }
        output.append(contentsOf: synthRow(row, &state).map(Float.init))
    }
    return output
}

func pcmFloatToInt16(_ sample: Float) -> Int16 {
    if sample.isNaN { return 0 }
    let scaled = (Double(sample) * 32768).rounded(.toNearestOrAwayFromZero)
    return Int16(max(-32768, min(32767, scaled)))
}
