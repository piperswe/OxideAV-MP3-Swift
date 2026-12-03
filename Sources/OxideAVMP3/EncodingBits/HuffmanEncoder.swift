/// Encoder side of ISO/IEC 11172-3 table B.7. Ties select the lower table number.
struct PartitionSplit: Equatable {
    var bigPairs: Int
    var count1Quads: Int
}

func partitionSplit(_ lines: [Int]) -> PartitionSplit {
    guard let last = lines.lastIndex(where: { $0 != 0 }) else {
        return PartitionSplit(bigPairs: 0, count1Quads: 0)
    }
    let end = min(576, (last + 4) / 4 * 4)
    var start = end
    while start >= 4 && lines[(start - 4)..<start].allSatisfy({ $0.magnitude <= 1 }) {
        start -= 4
    }
    return PartitionSplit(bigPairs: start / 2, count1Quads: (end - start) / 4)
}

let selectableBigTables = (0..<32).filter { $0 != 4 && $0 != 14 }

func bigTableReach(_ index: Int) -> Int {
    guard HuffmanBook.books.indices.contains(index), let book = HuffmanBook.books[index] else { return 0 }
    return book.linbits == 0 ? book.width - 1 : 14 + (1 << book.linbits)
}

// Escape tables 16–23 share one codebook, as do 24–31. Sum each
// codeword once, then add the selected table's escape bits.
private let codebooks = selectableBigTables.filter { $0 < 16 } + [16, 24]
private let tableProperties: [(lane: Int, reach: UInt, linbits: Int)] = (0..<32).map { index in
    let book = index >= 24 ? 24 : (index >= 16 ? 16 : index)
    return (codebooks.firstIndex(of: book) ?? 0, UInt(bigTableReach(index)),
            HuffmanBook.books[index]?.linbits ?? 0)
}

private let pairLengths: [SIMD16<Int32>] = (0..<256).map { cell in
    let x = cell / 16
    let y = cell % 16
    var lengths = SIMD16<Int32>(repeating: 0x4000)
    for (lane, index) in codebooks.enumerated() {
        guard let book = HuffmanBook.books[index], x < book.width, y < book.width else { continue }
        let length = book.entries[x * book.width + y].length
        if length > 0 || cell == 0 { lengths[lane] = Int32(length) }
    }
    return lengths
}

/// The cheapest codeword and escape cost for a pair containing this magnitude.
/// Sign bits are counted separately by the gain search.
func minimumPairBits(_ magnitude: Int) -> Int {
    let cell = min(magnitude, 15)
    var best = Int.max
    for index in selectableBigTables {
        let table = tableProperties[index]
        guard table.reach >= UInt(magnitude) else { continue }
        let escape = magnitude >= 15 ? table.linbits : 0
        for partner in 0..<16 {
            let left = pairLengths[16 * cell + partner][table.lane]
            let right = pairLengths[16 * partner + cell][table.lane]
            let length = min(left, right)
            if length < 0x4000 { best = min(best, Int(length) + escape) }
        }
    }
    return best
}

func regionBitsWithTable(_ lines: [Int], _ start: Int, _ end: Int, _ index: Int) -> Int? {
    guard HuffmanBook.books.indices.contains(index), HuffmanBook.books[index] != nil else { return nil }
    let table = tableProperties[index]
    let lengths = pairLengths
    var bits = 0
    let limit = min(end, lines.count)
    var i = start
    while i + 1 < limit {
        let x = lines[i].magnitude
        let y = lines[i + 1].magnitude
        let length = lengths[Int(min(x, 15) * 16 + min(y, 15))][table.lane]
        guard length < 0x4000 else { return nil }
        bits += Int(length) + (x != 0 ? 1 : 0) + (y != 0 ? 1 : 0)
        bits += ((x >= 15 ? 1 : 0) + (y >= 15 ? 1 : 0)) * table.linbits
        i += 2
    }
    return bits
}

func chooseBestTableForRegion(_ lines: [Int], _ start: Int, _ end: Int) -> (Int, Int)? {
    guard end > start else { return (0, 0) }
    let limit = min(end, lines.count)
    let costs = pairLengths
    var peak: UInt = 0
    var signs = 0
    var escapes = 0
    var i = start
    var lengths = SIMD16<Int32>.zero
    while i + 1 < limit {
        let x = lines[i].magnitude
        let y = lines[i + 1].magnitude
        peak = max(peak, x, y)
        signs += (x != 0 ? 1 : 0) + (y != 0 ? 1 : 0)
        escapes += (x >= 15 ? 1 : 0) + (y >= 15 ? 1 : 0)
        lengths &+= costs[Int(min(x, 15) * 16 + min(y, 15))]
        i += 2
    }
    if i < limit { peak = max(peak, lines[i].magnitude) }
    let tables = tableProperties
    var best: (Int, Int)?
    for index in selectableBigTables {
        let table = tables[index]
        guard peak <= table.reach else { continue }
        let length = lengths[table.lane]
        guard length < 0x4000 else { continue }
        let bits = Int(length) + escapes * table.linbits + signs
        if bits < (best?.1 ?? .max) { best = (index, bits) }
    }
    return best
}

private func quadPattern(_ lines: [Int], _ i: Int) -> Int {
    (lines[i] == 0 ? 0 : 8) | (lines[i + 1] == 0 ? 0 : 4)
        | (lines[i + 2] == 0 ? 0 : 2) | (lines[i + 3] == 0 ? 0 : 1)
}

func count1Bits(_ lines: [Int], _ start: Int, _ end: Int, _ tableB: Bool) -> Int {
    var count = 0
    var i = start
    while i + 4 <= min(end, lines.count) {
        let pattern = quadPattern(lines, i)
        count += (tableB ? 4 : HuffmanBook.quads[pattern].length) + pattern.nonzeroBitCount
        i += 4
    }
    return count
}

func chooseBestCount1Table(_ lines: [Int], _ start: Int, _ end: Int) -> (Bool, Int) {
    let limit = min(end, lines.count)
    let quads = HuffmanBook.quads
    var codeBits = 0
    var signs = 0
    var i = start
    while i + 4 <= limit {
        let pattern = quadPattern(lines, i)
        codeBits += quads[pattern].length
        signs += pattern.nonzeroBitCount
        i += 4
    }
    let fixedBits = i - start
    return fixedBits < codeBits ? (true, fixedBits + signs) : (false, codeBits + signs)
}

func encoderRegionBoundaries(_ gc: GranuleChannel, _ pairs: Int, _ rate: Int, _ version: MPEGVersion) -> (Int, Int)
{
    let (first, second) = huffmanRegionBoundaries(gc, rate, version)
    return (min(first, pairs * 2), min(second, pairs * 2))
}

func countHuffmanBits(
    _ lines: [Int], _ pairs: Int, _ regions: (Int, Int), _ tables: [Int],
    _ quads: Int, _ tableB: Bool
) -> Int? {
    let end = min(lines.count, pairs * 2)
    let r0 = min(regions.0, end)
    let r1 = min(max(r0, regions.1), end)
    guard let a = regionBitsWithTable(lines, 0, r0, tables[0]),
        let b = regionBitsWithTable(lines, r0, r1, tables[1]),
        let c = regionBitsWithTable(lines, r1, end, tables[2])
    else { return nil }
    return a + b + c + count1Bits(lines, end, end + 4 * quads, tableB)
}

enum HuffmanEncodeError: Error, Equatable {
    case pairNotCodable(Int)
    case unusedTable(Int)
    case bigValuesTooLarge
}

@discardableResult
func emitHuffman(
    _ writer: inout MainDataWriter, _ lines: [Int], _ pairs: Int, _ regions: (Int, Int),
    _ tables: [Int], _ quads: Int, _ tableB: Bool
) throws -> Int {
    guard pairs >= 0, pairs <= 288, pairs * 2 <= lines.count else { throw HuffmanEncodeError.bigValuesTooLarge }
    let end = pairs * 2
    let r0 = min(end, regions.0)
    let r1 = min(end, max(regions.0, regions.1))
    let bounds = [0, r0, r1, end]
    let startBit = writer.bitPosition
    for region in 0..<3 {
        let table = tables[region]
        guard HuffmanBook.books.indices.contains(table), let book = HuffmanBook.books[table] else {
            throw HuffmanEncodeError.unusedTable(table)
        }
        var i = bounds[region]
        while i + 1 < bounds[region + 1] {
            let x = min(15, Int(lines[i].magnitude))
            let y = min(15, Int(lines[i + 1].magnitude))
            guard x < book.width && y < book.width else { throw HuffmanEncodeError.pairNotCodable(table) }
            let entry = book.entries[x * book.width + y]
            guard entry.length != 0 || (x == 0 && y == 0) else { throw HuffmanEncodeError.pairNotCodable(table) }
            writer.write(entry.bits, entry.length)
            for value in lines[i...i + 1] {
                let magnitude = Int(value.magnitude)
                if magnitude >= 15 && book.linbits > 0 { writer.write(magnitude - 15, book.linbits) }
                if value != 0 { writer.write(value < 0 ? 1 : 0, 1) }
            }
            i += 2
        }
    }
    var i = end
    while i + 4 <= min(lines.count, end + quads * 4) {
        let pattern = quadPattern(lines, i)
        if tableB {
            writer.write(15 ^ pattern, 4)
        } else {
            let code = HuffmanBook.quads[pattern]
            writer.write(code.bits, code.length)
        }
        for value in lines[i..<i + 4] where value != 0 { writer.write(value < 0 ? 1 : 0, 1) }
        i += 4
    }
    return writer.bitPosition - startBit
}

func encodeHuffman(
    _ lines: [Int], _ pairs: Int, _ regions: (Int, Int), _ tables: [Int],
    _ quads: Int, _ tableB: Bool
) throws -> (bytes: [UInt8], bitLength: Int) {
    var writer = MainDataWriter()
    let count = try emitHuffman(&writer, lines, pairs, regions, tables, quads, tableB)
    return (writer.finish(), count)
}
