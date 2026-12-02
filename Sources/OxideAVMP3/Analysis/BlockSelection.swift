import Foundation

/// Compares the strongest subframe against the channel's ambient energy.
struct AttackDetector {
    static let silenceFloor = 1.0e-30
    let threshold: Double
    let leak: Double
    private(set) var ambient = 0.0

    init(threshold: Double = 10, leak: Double = 0.5) {
        self.threshold = threshold.isFinite && threshold > 0 ? threshold : 10
        self.leak = leak.isFinite && leak > 0 && leak < 1 ? leak : 0.5
    }

    static func energy(_ samples: ArraySlice<Float>) -> Double {
        samples.reduce(0) { $0 + Double($1) * Double($1) }
    }

    static func energies(_ pcm: [Float]) -> [Double] {
        precondition(pcm.count == 576)
        return [0, 192, 384].map { energy(pcm[$0..<$0 + 192]) }
    }

    mutating func classify(_ pcm: [Float]) -> Bool {
        let energies = Self.energies(pcm)
        let strongest = energies.reduce(0.0) { $1 > $0 ? $1 : $0 }
        let weakest = energies.reduce(Double.infinity) { $1 < $0 ? $1 : $0 }
        let attack = strongest / max(ambient, Self.silenceFloor) > threshold
        if ambient == 0 {
            ambient = max(weakest, Self.silenceFloor)
        } else {
            ambient = leak * weakest + (1 - leak) * ambient
        }
        return attack
    }

    mutating func reset() { ambient = 0 }
}

/// Tests whether the low band stays stationary through an attack.
struct MixedClassifier {
    let threshold: Double
    private(set) var previousLast: Float = 0

    init(threshold: Double = 4) {
        self.threshold = threshold.isFinite && threshold > 0 ? threshold : 4
    }

    static func lowPass(_ pcm: [Float], previousLast: Float) -> [Float] {
        var previous = previousLast
        return pcm.map { x in
            defer { previous = x }
            return 0.5 * (x + previous)
        }
    }

    static func stability(_ pcm: [Float], previousLast: Float) -> Double {
        let energies = AttackDetector.energies(lowPass(pcm, previousLast: previousLast))
        let strongest = energies.reduce(0.0) { $1 > $0 ? $1 : $0 }
        let weakest = energies.reduce(Double.infinity) { $1 < $0 ? $1 : $0 }
        return strongest / max(weakest, AttackDetector.silenceFloor)
    }

    mutating func classifyMixed(_ pcm: [Float]) -> Bool {
        let ratio = Self.stability(pcm, previousLast: previousLast)
        previousLast = pcm[575]
        return ratio <= threshold
    }

    mutating func reset() { previousLast = 0 }
}

struct BlockTypeStateMachine {
    private(set) var previous: BlockType = .long
    private var mixedBurst = false

    mutating func reset() {
        previous = .long
        mixedBurst = false
    }

    mutating func step(_ currentAttack: Bool, _ nextAttack: Bool) -> BlockType {
        step(currentAttack, nextAttack, mixed: false).0
    }

    mutating func step(_ currentAttack: Bool, _ nextAttack: Bool, mixed nextPrefersMixed: Bool) -> (BlockType, Bool) {
        switch previous {
        case .long:
            if nextAttack {
                mixedBurst = nextPrefersMixed
                previous = .start
            }
        case .start: previous = .short
        case .short: previous = currentAttack || nextAttack ? .short : .end
        case .end:
            previous = .long
            mixedBurst = false
        }
        return (previous, mixedBurst)
    }
}
