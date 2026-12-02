import Foundation

extension CoderPartitionD5 {
    var omegaHigh: Int { omegaBoundary }
    var omegaLowOfNext: Int { omegaBoundary }
}

struct CoderPartitionD5Span: Equatable {
    let index, omegaLow, omegaHigh, width: Int
}

func coderPartitionD5(_ n: Int) -> CoderPartitionD5? {
    CODER_PARTITION_TABLE_D5.indices.contains(n) ? CODER_PARTITION_TABLE_D5[n] : nil
}

func coderPartitionD5OmegaHigh(_ n: Int) -> Int? { coderPartitionD5(n)?.omegaHigh }
func coderPartitionD5OmegaLow(_ n: Int) -> Int? { n > 0 ? coderPartitionD5(n - 1)?.omegaLowOfNext : nil }
func coderPartitionD5Width(_ n: Int) -> Int? { coderPartitionD5(n)?.width }
func coderPartitionD5LineRange(_ n: Int) -> (Int, Int)? {
    guard let low = coderPartitionD5OmegaLow(n), let high = coderPartitionD5OmegaHigh(n) else { return nil }
    return (low, high)
}
func coderPartitionD5Span(_ n: Int) -> CoderPartitionD5Span? {
    guard let range = coderPartitionD5LineRange(n), let width = coderPartitionD5Width(n) else { return nil }
    return .init(index: n, omegaLow: range.0, omegaHigh: range.1, width: width)
}
func coderPartitionD5OmegaIter(_ n: Int) -> ClosedRange<Int>? {
    coderPartitionD5LineRange(n).map { $0.0...$0.1 }
}
func partitionNContainsLine(_ n: Int, _ line: Int) -> Bool? { coderPartitionD5OmegaIter(n)?.contains(line) }
func coderPartitionD5Spans() -> [CoderPartitionD5Span] { (1...32).compactMap(coderPartitionD5Span) }
func firstPartitionContainingLine(_ line: Int) -> Int? {
    coderPartitionD5Spans().first { $0.omegaLow <= line && line <= $0.omegaHigh }?.index
}

typealias PartitionValues = (Int) -> Double
struct WidthGroups<Value: Equatable>: Equatable {
    let narrowBand, wideBand: [Value]
    init(_ rows: [Value]) {
        narrowBand = Array(rows.prefix(12))
        wideBand = Array(rows.dropFirst(12))
    }
}
struct CoderPartitionD5Reduction: Equatable { let ltminDB: Double; let widthN: Int }
struct CoderPartitionD5Smr: Equatable { let smrDB: Double; let widthN: Int }
struct CoderPartitionD5Mnr: Equatable { var mnrDB, smrDB: Double; let widthN: Int }
struct CoderPartitionD5MinMnr: Equatable { let partitionN: Int; let mnrDB, smrDB: Double; let widthN: Int }

func coderPartitionD5LtgMin(_ n: Int, _ value: PartitionValues) -> Double? {
    coderPartitionD5OmegaIter(n).map { range in range.reduce(Double.infinity) { fmin($0, value($1)) } }
}
func coderPartitionD5LtgMinRowOrder(_ value: PartitionValues) -> [Double] {
    (1...32).map { coderPartitionD5LtgMin($0, value)! }
}
func coderPartitionD5WidthRowOrder() -> [Int] { CODER_PARTITION_TABLE_D5.dropFirst().map(\.width) }
func coderPartitionD5ReductionRowOrder(_ value: PartitionValues) -> [CoderPartitionD5Reduction] {
    zip(coderPartitionD5LtgMinRowOrder(value), coderPartitionD5WidthRowOrder()).map(CoderPartitionD5Reduction.init)
}
func coderPartitionD5ReductionRowOrderByWidth(_ value: PartitionValues) -> WidthGroups<CoderPartitionD5Reduction> {
    WidthGroups(coderPartitionD5ReductionRowOrder(value))
}
func coderPartitionD5LtminDBRowOrderByWidth(_ value: PartitionValues) -> WidthGroups<Double> {
    WidthGroups(coderPartitionD5LtgMinRowOrder(value))
}
func coderPartitionD5LtminLinearRowOrderByWidth(_ value: PartitionValues) -> WidthGroups<Double> {
    WidthGroups(coderPartitionD5LtgMinRowOrder(value).map { pow(10, $0 / 10) })
}
func coderPartitionD5LtminLog2RowOrderByWidth(_ value: PartitionValues) -> WidthGroups<Double> {
    WidthGroups(coderPartitionD5LtgMinRowOrder(value).map { log2(pow(10, $0 / 10)) })
}
func coderPartitionD5LtminLog2WideBandBitBudgetTotal(_ value: PartitionValues) -> Double {
    coderPartitionD5LtminLog2RowOrderByWidth(value).wideBand.reduce(0, +)
}
func coderPartitionD5LtminLog2NarrowBandBitBudgetTotal(_ value: PartitionValues) -> Double {
    coderPartitionD5LtminLog2RowOrderByWidth(value).narrowBand.reduce(0, +)
}
func coderPartitionD5LtminLog2PairedBitBudgetTotals(_ value: PartitionValues) -> (Double, Double) {
    let split = coderPartitionD5LtminLog2RowOrderByWidth(value)
    return (split.narrowBand.reduce(0,+), split.wideBand.reduce(0,+))
}
func coderPartitionD5SmrDBRowOrder(_ lsb: PartitionValues, _ value: PartitionValues) -> [Double] {
    coderPartitionD5LtgMinRowOrder(value).enumerated().map { lsb($0.offset + 1) - $0.element }
}
func coderPartitionD5SmrDBRowOrderByWidth(_ lsb: PartitionValues, _ value: PartitionValues) -> WidthGroups<Double> {
    WidthGroups(coderPartitionD5SmrDBRowOrder(lsb, value))
}
func coderPartitionD5SmrRowOrder(_ lsb: PartitionValues, _ value: PartitionValues) -> [CoderPartitionD5Smr] {
    zip(coderPartitionD5SmrDBRowOrder(lsb, value), coderPartitionD5WidthRowOrder()).map(CoderPartitionD5Smr.init)
}
func coderPartitionD5MnrRowOrder(_ snr: PartitionValues, _ lsb: PartitionValues, _ value: PartitionValues) -> [CoderPartitionD5Mnr] {
    coderPartitionD5SmrRowOrder(lsb, value).enumerated().map { index, row in
        .init(mnrDB: snr(index + 1) - row.smrDB, smrDB: row.smrDB, widthN: row.widthN)
    }
}

func coderPartitionD5MinMnr(_ mnr: [CoderPartitionD5Mnr]) -> CoderPartitionD5MinMnr {
    precondition(mnr.count == 32)
    var best = 0
    for i in 1..<mnr.count where mnr[i].mnrDB < mnr[best].mnrDB { best = i }
    return .init(partitionN: best+1, mnrDB: mnr[best].mnrDB, smrDB: mnr[best].smrDB, widthN: mnr[best].widthN)
}

struct BitAllocPromotion: Equatable { let subband, entry: Int; let advanced: Bool }
struct CoderPartitionD5RecomputedMnr: Equatable { let subband, entry: Int; let mnrDB, smrDB: Double }
struct BitAllocBudget: Equatable { let bspl, bsel, bscf: UInt32; let firstTime: Bool; let adb: UInt32 }
struct BitAllocOverhead: Equatable { let cb, bhdr, bcrc, bbal, banc: UInt32 }

func bitAllocationPromoteEntry(_ subband: Int, _ previous: Int, _ count: Int) -> BitAllocPromotion {
    let next = min(previous + 1, Int(UInt16.max))
    return .init(subband: subband, entry: next < count ? next : previous, advanced: next < count)
}
func bitAllocationRecomputeMnr(_ promotion: BitAllocPromotion, _ smrDB: Double, _ snr: PartitionValues) -> CoderPartitionD5RecomputedMnr {
    .init(subband: promotion.subband, entry: promotion.entry, mnrDB: snr(promotion.entry) - smrDB, smrDB: smrDB)
}
func bitAllocationBudgetUpdate(_ prev: BitAllocBudget, _ sampleBits: UInt32, _ firstTime: Bool,
                               _ selBits: UInt32, _ scfBits: UInt32, _ overhead: BitAllocOverhead) -> BitAllocBudget {
    func add(_ a: UInt32, _ b: UInt32) -> UInt32 { UInt32(clamping: UInt64(a) + UInt64(b)) }
    let bspl = add(prev.bspl, sampleBits)
    let bsel = firstTime ? add(prev.bsel, selBits) : prev.bsel
    let bscf = firstTime ? add(prev.bscf, scfBits) : prev.bscf
    let used = [overhead.bhdr, overhead.bcrc, overhead.bbal, bsel, bscf, bspl, overhead.banc].reduce(0, add)
    return .init(bspl: bspl, bsel: bsel, bscf: bscf, firstTime: firstTime, adb: overhead.cb - min(overhead.cb, used))
}
func bitAllocationShouldIterate(_ available: UInt32, _ maximumIncrease: UInt32) -> Bool { available >= maximumIncrease }
