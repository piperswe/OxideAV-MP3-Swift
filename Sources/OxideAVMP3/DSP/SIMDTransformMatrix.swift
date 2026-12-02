/// Four adjacent outputs share one accumulator. Each lane sums inputs in scalar order.
struct SIMDTransformMatrix {
    let coefficients: [SIMD4<Double>]
    private let inputCount: Int
    private let outputCount: Int

    init(inputs: Int, outputs: Int, coefficient: (_ output: Int, _ input: Int) -> Double) {
        precondition(outputs.isMultiple(of: 4))
        inputCount = inputs
        outputCount = outputs
        var packed = [SIMD4<Double>]()
        packed.reserveCapacity(outputs / 4 * inputs)
        for output in stride(from: 0, to: outputs, by: 4) {
            for input in 0..<inputs {
                packed.append(SIMD4(coefficient(output, input), coefficient(output + 1, input),
                                    coefficient(output + 2, input), coefficient(output + 3, input)))
            }
        }
        coefficients = packed
    }

    func transform(_ input: [Double], into output: inout [Double], at offset: Int = 0) {
        for group in 0..<outputCount / 4 {
            let start = group * inputCount
            var sum = SIMD4<Double>.zero
            for k in 0..<inputCount {
                sum += coefficients[start + k] * input[k]
            }
            let base = offset + group * 4
            for lane in 0..<4 { output[base + lane] = sum[lane] }
        }
    }
}
