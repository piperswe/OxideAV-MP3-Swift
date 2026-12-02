import Foundation
import XCTest
@testable import OxideAVMP3

final class ShortBlockAnalysisTests: XCTestCase {
    private var shortChannel: GranuleChannel {
        var channel = GranuleChannel()
        channel.windowSwitchingFlag = true
        channel.blockType = .short
        channel.region0Count = 8
        channel.region1Count = 7
        return channel
    }
    // upstream-test: src/short_block.rs::forward_reorder_is_inverse_of_decoder_reorder_44k
    func testForwardReorderIsInverseOfDecoderReorder44k() {
        let original = (0..<576).map { Float($0) * 0.5 + 1 }
        let encoded = ForwardMDCT.forwardReorder(original, short: true, mixed: false, bandStarts: shortBandStarts(44100, .mpeg1))
        let decoded = reorder(encoded, shortChannel, 44100, .mpeg1)
        XCTAssertEqual(original, decoded)
    }

    // upstream-test: src/short_block.rs::forward_reorder_long_block_is_identity
    func testForwardReorderLongBlockIsIdentity() {
        let original = (0..<576).map { sin(Float($0)) }
        let encoded = ForwardMDCT.forwardReorder(original, short: false, mixed: false, bandStarts: shortBandStarts(44100, .mpeg1))
        XCTAssertEqual(encoded, original)
    }

    // upstream-test: src/short_block.rs::forward_reorder_mixed_preserves_long_region
    func testForwardReorderMixedPreservesLongRegion() {
        let original = (0..<576).map { Float($0) * 1.25 - 3 }
        let encoded = ForwardMDCT.forwardReorder(original, short: true, mixed: true, bandStarts: shortBandStarts(44100, .mpeg1))
        XCTAssertEqual(original.prefix(36), encoded.prefix(36))
    }

    // upstream-test: src/short_block.rs::forward_short_mdct_subband_preserves_energy_across_two_granules
    func testForwardShortMdctSubbandPreservesEnergyAcrossTwoGranules() {
        var state = MDCTState(), inverse = IMDCTState()
        let inputs = [(0..<18).map { sin(Double($0) * 0.3) }, (0..<18).map { cos(Double($0) * 0.41) + 0.2 }]
        var reconstructed = 0.0
        for input in inputs {
            let xr = state.forwardShort(input) + Array(repeating: 0, count: 558)
            let row = imdctGranule(xr, shortChannel, &inverse)[0]
            reconstructed += row.reduce(0.0) { $0 + Double($1) * Double($1) }
        }
        let energy = inputs.flatMap { $0 }.reduce(0.0) { $0 + $1 * $1 }
        XCTAssertGreaterThan(reconstructed, 0)
        XCTAssertLessThan(reconstructed, 10 * energy)
    }

    // upstream-test: src/short_block.rs::forward_short_state_carries_previous_granule
    func testForwardShortStateCarriesPreviousGranule() {
        var state = MDCTState()
        let input = [Double](repeating: 1, count: 18)
        _ = state.forwardShort(input)
        XCTAssertEqual(state.saved, input)
    }
}
