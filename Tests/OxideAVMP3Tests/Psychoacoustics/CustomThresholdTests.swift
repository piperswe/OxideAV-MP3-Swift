import OxideAVMP3
import XCTest

final class CustomThresholdTests: XCTestCase {
    func testCustomThresholdsPreserveEachBandAndWindow() throws {
        var long = (0..<21).map(Double.init)
        var short = (0..<12).map { band in (0..<3).map { Double(band * 3 + $0) } }
        long[0] = -.infinity
        short[1][2] = .nan
        let mixedLong = long.reversed().map { -$0 }
        let mixedShort = short.reversed().map { $0.map { -$0 } }
        let values = try XminThresholds(long: long, short: short, mixedLong: mixedLong, mixedShort: mixedShort)
        XCTAssertEqual(values.long.map(\.bitPattern), long.map(\.bitPattern))
        XCTAssertEqual(values.mixedLong.map(\.bitPattern), mixedLong.map(\.bitPattern))
        XCTAssertEqual(values.short.map { $0.map(\.bitPattern) }, short.map { $0.map(\.bitPattern) })
        XCTAssertEqual(values.mixedShort.map { $0.map(\.bitPattern) }, mixedShort.map { $0.map(\.bitPattern) })
    }

    func testInvalidGeometryIdentifiesTheAffectedThresholds() {
        let valid = XminThresholds.uniform(1)
        for mixed in [false, true] {
            for count in [20, 22] {
                let long = Array(repeating: 1.0, count: count)
                XCTAssertThrowsError(try XminThresholds(
                    long: mixed ? valid.long : long, short: valid.short,
                    mixedLong: mixed ? long : valid.mixedLong, mixedShort: valid.mixedShort
                )) {
                    XCTAssertEqual($0 as? XminThresholds.DimensionError, .longBandCount(mixed: mixed, actual: count))
                }
            }
            for count in [11, 13] {
                let short = Array(repeating: [1.0, 1.0, 1.0], count: count)
                XCTAssertThrowsError(try XminThresholds(
                    long: valid.long, short: mixed ? valid.short : short, mixedLong: valid.mixedLong,
                    mixedShort: mixed ? short : valid.mixedShort
                )) {
                    XCTAssertEqual($0 as? XminThresholds.DimensionError, .shortBandCount(mixed: mixed, actual: count))
                }
            }
            for count in [2, 4] {
                var short = valid.short
                short[11] = Array(repeating: 1.0, count: count)
                XCTAssertThrowsError(try XminThresholds(
                    long: valid.long, short: mixed ? valid.short : short, mixedLong: valid.mixedLong,
                    mixedShort: mixed ? short : valid.mixedShort
                )) {
                    XCTAssertEqual($0 as? XminThresholds.DimensionError,
                                   .shortWindowCount(mixed: mixed, band: 11, actual: count))
                }
            }
        }
    }
}
