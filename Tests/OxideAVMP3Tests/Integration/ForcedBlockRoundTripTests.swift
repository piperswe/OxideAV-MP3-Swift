import Foundation
import Testing

@testable import OxideAVMP3

struct ForcedBlockRoundTripTests {
  private func encode(
    _ block: MP3BlockMode, stereo: MP3StereoCoding? = nil,
    outer: Bool = false
  ) throws -> [UInt8] {
    var config = EncoderConfig(
      sampleRate: 44100, bitrateKbps: 192, channelMode: stereo == nil ? .mono : .stereo)
    config.stereo = stereo ?? .independent
    config.blockMode = block
    if outer { config.outerLoopThreshold = 1e6 }
    let n = 44100 / 4
    let left = integrationSine(n, frequencies: [block == .mixed && stereo != nil ? 220 : 440])
    let right = integrationSine(n, frequencies: [block == .mixed ? 440 : 660])
    let samples = stereo == nil ? left : zip(left, right).flatMap { [$0, $1] }
    return try integrationEncode(samples, with: config)
  }

  private func checkToggle(_ block: MP3BlockMode, mode: ChannelMode, stereo: MP3StereoCoding) throws
  {
    var config = EncoderConfig(sampleRate: 44100, bitrateKbps: 192, channelMode: mode)
    config.stereo = stereo
    let encoder = try MP3Encoder(settings: config)
    #expect(encoder.settings.blockMode == .long)
    try encoder.setBlockMode(block)
    #expect(encoder.settings.blockMode == block)
  }

  private func checkWire(_ block: MP3BlockMode, stereo: MP3StereoCoding? = nil) throws {
    let bytes = try encode(block, stereo: stereo)
    let frames = try EncodedFrame.walk(bytes)
    #expect(!frames.isEmpty)
    var count = 0
    for f in frames {
      #expect(f.header.channels == (stereo == nil ? 1 : 2))
      #expect(f.side.channels == f.header.channels)
      for row in f.granules {
        for cell in row {
          count += 1
          #expect(cell.windowSwitchingFlag == (block != .long))
          #expect(cell.blockType == (block == .long ? .long : .short))
          #expect(cell.mixedBlockFlag == (block == .mixed))
          if stereo == nil { #expect(cell.subblockGain == [0, 0, 0]) }
        }
      }
    }
    #expect(count >= (stereo == nil ? 1 : 4))
    if stereo != nil { #expect(try !integrationPackets(bytes).isEmpty) }
  }

  private func checkEnergy(_ bytes: [UInt8], crossings: Bool = true) throws {
    let pcm = try #require(try integrationDecode(bytes).first)
    try #require(!pcm.isEmpty)
    let energy = pcm.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(pcm.count)
    #expect(energy.isFinite && energy > 0)
    if crossings {
      #expect(zip(pcm, pcm.dropFirst()).filter { ($0 >= 0) != ($1 >= 0) }.count > 10)
    }
  }

  @Test func force_short_blocks_accepted_on_ms_stereo_encoder() throws {
    try checkToggle(.short, mode: .jointStereo, stereo: .midSide)
  }

  @Test func force_short_blocks_accepted_on_ms_auto_stereo_encoder() throws {
    try checkToggle(.short, mode: .jointStereo, stereo: .automatic(threshold: 0.5))
  }

  @Test func force_short_blocks_accepted_on_independent_stereo_encoder() throws {
    try checkToggle(.short, mode: .stereo, stereo: .independent)
    try checkToggle(.short, mode: .dualChannel, stereo: .independent)
  }

  @Test func force_short_blocks_writes_short_block_side_info() throws {
    try checkWire(.short)
  }

  @Test func force_short_blocks_on_independent_stereo_writes_short_side_info_both_channels() throws
  {
    try checkWire(.short, stereo: .independent)
  }

  @Test func force_short_blocks_on_ms_stereo_writes_short_agreed_side_info() throws {
    try checkWire(.short, stereo: .midSide)
  }

  @Test func force_short_stream_decodes_to_finite_non_silent_pcm() throws {
    try checkEnergy(encode(.short))
  }

  @Test func force_short_stream_passes_demuxer() throws {
    #expect(try !integrationPackets(encode(.short)).isEmpty)
  }

  @Test func force_mixed_blocks_accepted_on_ms_stereo_encoder() throws {
    try checkToggle(.mixed, mode: .jointStereo, stereo: .midSide)
  }

  @Test func force_mixed_blocks_accepted_on_ms_auto_stereo_encoder() throws {
    try checkToggle(.mixed, mode: .jointStereo, stereo: .automatic(threshold: 0.5))
  }

  @Test func force_mixed_blocks_accepted_on_independent_stereo_encoder() throws {
    try checkToggle(.mixed, mode: .stereo, stereo: .independent)
    try checkToggle(.mixed, mode: .dualChannel, stereo: .independent)
  }

  @Test func force_mixed_blocks_writes_mixed_block_side_info() throws {
    try checkWire(.mixed)
  }

  @Test func force_mixed_blocks_on_independent_stereo_writes_mixed_side_info_both_channels() throws
  {
    try checkWire(.mixed, stereo: .independent)
  }

  @Test func force_mixed_blocks_on_ms_stereo_writes_agreed_mixed_side_info() throws {
    try checkWire(.mixed, stereo: .midSide)
  }

  @Test func force_mixed_stream_decodes_to_finite_non_silent_pcm() throws {
    try checkEnergy(encode(.mixed))
  }

  @Test func force_mixed_stream_passes_demuxer() throws {
    #expect(try !integrationPackets(encode(.mixed)).isEmpty)
  }

  @Test func long_block_baseline_carries_only_long_granules() throws {
    try checkWire(.long)
  }

  @Test func force_mixed_default_off() throws {
    let encoder = try MP3Encoder(sampleRate: 44100, bitrateKbps: 192, channelMode: .mono)
    #expect(encoder.settings.blockMode != .mixed)
  }

  @Test func force_mixed_clears_force_short_and_vice_versa() throws {
    let encoder = try MP3Encoder(sampleRate: 44100, bitrateKbps: 192, channelMode: .mono)
    for mode in [MP3BlockMode.short, .mixed, .short] {
      try encoder.setBlockMode(mode)
      #expect(encoder.settings.blockMode == mode)
    }
  }

  @Test func force_mixed_plus_outer_loop_writes_scalefac_compress_15() throws {
    let cells = try EncodedFrame.walk(encode(.mixed, outer: true)).flatMap(\.granules).flatMap {
      $0
    }
    #expect(!cells.isEmpty)
    for cell in cells {
      #expect(cell.shortBlock && cell.mixedBlockFlag)
      #expect(cell.scalefacCompress == 15)
    }
  }

  @Test func force_mixed_plus_outer_loop_subblock_gain_bounded() throws {
    let cells = try EncodedFrame.walk(encode(.mixed, outer: true)).flatMap(\.granules).flatMap {
      $0
    }
    for cell in cells { #expect(cell.subblockGain.allSatisfy { (0...7).contains($0) }) }
  }

  @Test func force_mixed_plus_outer_loop_roundtrips_to_finite_non_silent_pcm() throws {
    try checkEnergy(encode(.mixed, outer: true))
  }

  @Test func force_mixed_plus_outer_loop_demuxer_accepts_stream() throws {
    #expect(try !integrationPackets(encode(.mixed, outer: true)).isEmpty)
  }

  @Test func force_mixed_8k_emits_and_roundtrips() throws {
    var config = EncoderConfig(sampleRate: 8000, bitrateKbps: 32, channelMode: .mono)
    config.blockMode = .mixed
    let bytes = try integrationEncode(
      integrationSine(8000, rate: 8000, frequencies: [101]), with: config)
    let frames = try EncodedFrame.walk(bytes)
    #expect(!frames.isEmpty)
    for frame in frames {
      #expect(frame.header.sampleRate == 8000)
      for cell in frame.granules.flatMap({ $0 }) {
        #expect(cell.shortBlock && cell.mixedBlockFlag)
        #expect(cell.tableSelect[0] == cell.tableSelect[1])
      }
    }
    try checkEnergy(bytes, crossings: false)
    #expect(try !integrationPackets(bytes).isEmpty)
  }

  @Test func mixed_granules_use_one_table_for_both_big_value_regions() throws {
    var state: UInt32 = 0x1357_9bdf
    let noise = (0..<44100).map { _ -> Int16 in
      state = state &* 1_664_525 &+ 1_013_904_223
      return Int16(Double(Int(state >> 16) - 32768) / 32768 * 0.4 * Double(Int16.max))
    }
    for (rate, br) in [(44100, 128), (22050, 48), (8000, 32)] {
      var config = EncoderConfig(sampleRate: rate, bitrateKbps: br, channelMode: .mono)
      config.blockMode = .mixed
      let bytes = try integrationEncode(Array(noise.prefix(rate)), with: config)
      let mixed = try EncodedFrame.walk(bytes).flatMap(\.granules).flatMap { $0 }.filter {
        $0.shortBlock && $0.mixedBlockFlag
      }
      #expect(!mixed.isEmpty)
      for cell in mixed { #expect(cell.tableSelect[0] == cell.tableSelect[1]) }
    }
  }
}
