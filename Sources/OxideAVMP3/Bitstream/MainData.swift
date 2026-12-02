enum ScaleFactorError: Error { case reservoirUnderflow, outOfData }

/// The back pointer addresses bytes before the current frame's main-data slot.
/// Even a frame that cannot yet be decoded contributes its slot to later frames.
struct Reservoir {
    private var history: [UInt8] = []
    var count: Int { history.count }
    mutating func clear() { history.removeAll(keepingCapacity: true) }

    mutating func assemble(_ back: Int, _ slot: [UInt8]) throws -> [UInt8] {
        defer {
            if slot.count >= 512 {
                history = Array(slot.suffix(512))
            } else {
                history.removeFirst(max(0, history.count + slot.count - 512))
                history.append(contentsOf: slot)
            }
        }
        guard (0...history.count).contains(back) else { throw ScaleFactorError.reservoirUnderflow }
        return history.suffix(back) + slot
    }
}

/// MSB-first. Lookahead zero-extends; consumed padding sets the sticky exhaustion flag.
struct MainDataReader {
    let bytes: [UInt8]
    private(set) var bitPosition: Int
    private(set) var exhausted = false
    var bitCount: Int { bytes.count * 8 }

    init(_ bytes: [UInt8], bitPosition: Int = 0) {
        self.bytes = bytes
        self.bitPosition = bitPosition
    }

    func peek(_ width: Int) -> Int {
        var position = bitPosition
        var left = width
        var value = 0
        while left > 0 && position < bitCount {
            let available = 8 - (position & 7)
            let take = min(left, available)
            let byte = Int(bytes[position >> 3])
            value = (value << take) | ((byte >> (available - take)) & ((1 << take) - 1))
            position += take
            left -= take
        }
        return value << left
    }

    mutating func read(_ width: Int) -> Int {
        let value = peek(width)
        bitPosition += width
        if width > 0 && bitPosition > bitCount { exhausted = true }
        return value
    }

    mutating func skipAvailable(_ width: Int) {
        bitPosition += min(width, max(0, bitCount - bitPosition))
    }
}

struct MainDataWriter {
    private var bytes: [UInt8] = []
    private(set) var bitPosition = 0

    mutating func write(_ value: Int, _ width: Int) {
        var left = width
        while left > 0 {
            let available = 8 - (bitPosition & 7)
            if available == 8 { bytes.append(0) }
            let take = min(left, available)
            left -= take
            let bits = (value >> left) & ((1 << take) - 1)
            bytes[bytes.count - 1] |= UInt8(bits << (available - take))
            bitPosition += take
        }
    }

    func finish() -> [UInt8] { bytes }
}
