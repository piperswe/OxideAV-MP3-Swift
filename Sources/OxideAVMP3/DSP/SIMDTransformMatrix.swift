typealias SIMDTransformMatrix = TransformMatrix<SIMD4<Double>>

/// Adjacent outputs share one accumulator. Each lane sums inputs in scalar order.
struct TransformMatrix<Vector: SIMD & Sendable>: Sendable where Vector.Scalar == Double {
    let coefficients: [Vector]
    private let inputCount: Int
    private let outputCount: Int

    init(inputs: Int, outputs: Int, coefficient: (_ output: Int, _ input: Int) -> Double) {
        let lanes = Vector.scalarCount
        precondition(outputs.isMultiple(of: lanes))
        inputCount = inputs
        outputCount = outputs
        var packed = [Vector]()
        packed.reserveCapacity(outputs / lanes * inputs)
        for output in stride(from: 0, to: outputs, by: lanes) {
            for input in 0..<inputs {
                var values = Vector.zero
                for lane in 0..<lanes { values[lane] = coefficient(output + lane, input) }
                packed.append(values)
            }
        }
        coefficients = packed
    }

    @inline(__always)
    func group(_ group: Int, activeInputs: Int? = nil, sample: (Int) -> Double) -> Vector {
        let start = group * inputCount
        var sum = Vector.zero
        for k in 0..<(activeInputs ?? inputCount) {
            sum += coefficients[start + k] * Vector(repeating: sample(k))
        }
        return sum
    }

    @inline(__always)
    func transform(into output: inout [Double], sample: (Int) -> Double) {
        let lanes = Vector.scalarCount
        for groupIndex in 0..<outputCount / lanes {
            let sum = group(groupIndex, sample: sample)
            let base = groupIndex * lanes
            for lane in 0..<lanes { output[base + lane] = sum[lane] }
        }
    }

    func transform(_ input: [Double], into output: inout [Double]) {
        transform(into: &output) { input[$0] }
    }
}
