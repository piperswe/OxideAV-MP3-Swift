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
        // Common Huffman and side-info reads fit in one or two bytes.
        let byteIndex = bitPosition >> 3
        let offset = bitPosition & 7
        if width > 0 && width <= 16 - offset && byteIndex < bytes.count {
            let high = Int(bytes[byteIndex])
            let remaining = 8 - offset - width
            if remaining >= 0 { return (high >> remaining) & ((1 << width) - 1) }
            let low = byteIndex + 1 < bytes.count ? Int(bytes[byteIndex + 1]) : 0
            return (((high << 8) | low) >> (remaining + 8)) & ((1 << width) - 1)
        }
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
        advance(width)
        return value
    }

    @inline(__always)
    mutating func readBit() -> Int {
        let position = bitPosition
        bitPosition += 1
        let byte = position >> 3
        guard byte < bytes.count else {
            exhausted = true
            return 0
        }
        return (Int(bytes[byte]) >> (7 - (position & 7))) & 1
    }

    mutating func advance(_ width: Int) {
        bitPosition += width
        if width > 0 && bitPosition > bitCount { exhausted = true }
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
