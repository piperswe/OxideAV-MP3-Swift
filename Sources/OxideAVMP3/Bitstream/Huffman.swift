struct HuffmanCode: Sendable {
    let length: Int
    let bits: Int

    // The leading one preserves the length, including leading zeros in the actual codeword.
    init(packed: Int) {
        length = Int.bitWidth - 1 - packed.leadingZeroBitCount
        bits = packed ^ (1 << length)
    }
}

struct HuffmanBook: Sendable {
    let width: Int
    var linbits: Int
    let entries: [HuffmanCode]

    private struct Node: Sendable {
        var zero = -1
        var one = -1
        var symbol: Int?
    }
    private enum Prefix: Sendable {
        case symbol(Int, width: Int)
        case branch(Int)
        case invalid
    }
    private let prefixes: [Prefix]
    private let prefixWidth: Int
    private let tree: [Node]
    private let maxLength: Int

    init(width: Int, linbits: Int = 0, codes: [Int]) {
        self.width = width
        self.linbits = linbits
        entries = codes.map(HuffmanCode.init)
        maxLength = entries.map(\.length).max() ?? 0
        var nodes = [Node()]
        for (symbol, code) in entries.enumerated() {
            var current = 0
            for shift in (0..<code.length).reversed() {
                let one = (code.bits >> shift) & 1 != 0
                var next = one ? nodes[current].one : nodes[current].zero
                if next == -1 {
                    next = nodes.count
                    if one { nodes[current].one = next } else { nodes[current].zero = next }
                    nodes.append(Node())
                }
                current = next
            }
            nodes[current].symbol = symbol
        }
        tree = nodes
        let lookupWidth = min(maxLength, 8)
        prefixWidth = lookupWidth
        prefixes = (0..<(1 << lookupWidth)).map { bits in
            var current = 0
            for depth in 0...lookupWidth {
                let node = nodes[current]
                if let symbol = node.symbol { return .symbol(symbol, width: depth) }
                if depth == lookupWidth { return .branch(current) }
                current = bits & (1 << (lookupWidth - depth - 1)) == 0 ? node.zero : node.one
                if current < 0 { return .invalid }
            }
            return .invalid
        }
    }

    func decodeSymbol(_ reader: inout MainDataReader) throws -> Int {
        switch prefixes[reader.peek(prefixWidth)] {
        case .symbol(let symbol, let width):
            reader.advance(width)
            return symbol
        case .invalid:
            reader.advance(maxLength)
        case .branch(var current):
            reader.advance(prefixWidth)
            for depth in prefixWidth..<maxLength {
                let node = tree[current]
                current = reader.readBit() == 0 ? node.zero : node.one
                if current < 0 {
                    reader.advance(maxLength - depth - 1)
                    break
                }
                if let symbol = tree[current].symbol { return symbol }
            }
        }
        throw HuffmanDecodingError.invalidCode
    }

    static let quadA = HuffmanBook(width: 4, codes: [3,21,20,37,22,69,36,68,23,35,38,64,39,66,67,65])
    static var quads: [HuffmanCode] { quadA.entries }
}

enum HuffmanDecodingError: Error, Equatable {
    case bigValuesTooLarge, unusedTable(Int), invalidCode
}

func huffmanRegionBoundaries(_ gc: GranuleChannel, _ rate: Int, _ version: MPEGVersion) -> (Int, Int) {
    if gc.shortBlock {
        let end = 2 * gc.bigValues
        return (min(3 * shortBandStarts(rate, version)[3], end), end)
    }
    let bands = longBandStarts(rate, version)
    let first = gc.region0Count + 1
    let second = first + gc.region1Count + 1
    return (first < bands.count ? bands[first] : 576, second < bands.count ? bands[second] : 576)
}

func decodeHuffman(_ reader: inout MainDataReader, _ gc: GranuleChannel, _ part3Bits: Int,
                   _ rate: Int, _ version: MPEGVersion) throws -> [Int] {
    guard (0...288).contains(gc.bigValues) else { throw HuffmanDecodingError.bigValuesTooLarge }
    let budgetEnd = reader.bitPosition + part3Bits
    let (first, second) = huffmanRegionBoundaries(gc, rate, version)
    var lines = Array(repeating: 0, count: 576)
    var index = 0
    let bigEnd = 2 * gc.bigValues
    let books = HuffmanBook.books
    for (region, end) in [min(first, bigEnd), min(second, bigEnd), bigEnd].enumerated() where index < end {
        let table = gc.tableSelect[region]
        guard books.indices.contains(table), let book = books[table] else {
            throw HuffmanDecodingError.unusedTable(table)
        }
        if table == 0 {
            index = end
            continue
        }
        while index < end {
            let symbol = try book.decodeSymbol(&reader)
            var x = symbol / book.width
            if x == 15 { x += reader.read(book.linbits) }
            if x != 0 && reader.readBit() == 1 { x = -x }
            var y = symbol % book.width
            if y == 15 { y += reader.read(book.linbits) }
            if y != 0 && reader.readBit() == 1 { y = -y }
            lines[index] = x
            lines[index + 1] = y
            index += 2
        }
    }
    while index + 4 <= 576 && reader.bitPosition < budgetEnd {
        let quad = gc.count1tableSelect ? reader.read(4) ^ 15 : try HuffmanBook.quadA.decodeSymbol(&reader)
        for shift in (0..<4).reversed() {
            if (quad >> shift) & 1 != 0 { lines[index] = reader.readBit() == 0 ? 1 : -1 }
            index += 1
        }
    }
    return lines
}
