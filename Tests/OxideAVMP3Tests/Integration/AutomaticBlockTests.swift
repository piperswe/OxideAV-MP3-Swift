import Foundation
import Testing

@testable import OxideAVMP3

struct AutomaticBlockTests {
  private let auto = MP3BlockMode.automatic(threshold: 10, mixedThreshold: nil)
  private let autoMixed = MP3BlockMode.automatic(threshold: 10, mixedThreshold: 4)

  private func encoder(
    _ mode: ChannelMode = .mono, stereo: MP3StereoCoding = .independent,
    outer: Bool = false
  ) throws -> MP3Encoder {
    var c = EncoderConfig(sampleRate: 44100, bitrateKbps: 192, channelMode: mode)
    c.stereo = stereo
    if outer { c.outerLoopThreshold = 1e-6 }
    return try MP3Encoder(settings: c)
  }

  private func clicks(count: Int = 44100, carrier: Bool = false) -> [Int16] {
    var pcm =
      carrier
      ? integrationSine(count, frequencies: [50], amplitude: 0.05)
      : [Int16](repeating: 0, count: count)
    for start in stride(from: 6600, to: count - 64, by: 6600) {
      for i in 0..<64 {
        pcm[start + i] = Int16(
          clamping: Int(pcm[start + i]) + (i.isMultiple(of: 2) ? 30000 : -30000))
      }
    }
    return pcm
  }

  private func encode(
    _ samples: [Int16], mixed: Double? = nil, outer: Bool = false,
    stereo: MP3StereoCoding? = nil
  ) throws -> [UInt8] {
    let enc = try encoder(
      stereo == nil ? .mono : .stereo, stereo: stereo ?? .independent, outer: outer)
    #expect(enc.settings.blockMode == .long)
    let mode = MP3BlockMode.automatic(threshold: 10, mixedThreshold: mixed)
    try enc.setBlockMode(mode)
    #expect(enc.settings.blockMode == mode)
    try enc.pushSamples(samples)
    return try enc.finish()
  }

  private func cells(_ bytes: [UInt8]) throws -> [GranuleChannel] {
    let frames = try EncodedFrame.walk(bytes)
    try #require(!frames.isEmpty)
    let cells = frames.flatMap(\.granules).flatMap { $0 }
    try #require(!cells.isEmpty)
    return cells
  }

  private func modes(_ enc: MP3Encoder, _ steps: [MP3BlockMode]) throws {
    #expect(enc.settings.blockMode == .long)
    for step in steps {
      try enc.setBlockMode(step)
      #expect(enc.settings.blockMode == step)
    }
  }

  private func stereoClicks(_ coding: MP3StereoCoding) throws -> [[GranuleChannel]] {
    let pcm = zip(clicks(), integrationSine(44100)).flatMap { [$0, $1] }
    let bytes = try encode(pcm, stereo: coding)
    let frames = try EncodedFrame.walk(bytes)
    #expect(!frames.isEmpty)
    #expect(frames.allSatisfy { $0.header.channels == 2 })
    #expect(try !integrationPackets(bytes).isEmpty)
    return frames.flatMap(\.granules)
  }

  @Test func auto_block_type_on_independent_stereo_runs_per_channel_scheduler() throws {
    let rows = try stereoClicks(.independent)
    #expect(rows.contains { $0[0].windowSwitchingFlag && $0[0].blockType != .long })
    #expect(rows.allSatisfy { !$0[1].windowSwitchingFlag && $0[1].blockType == .long })
  }

  @Test func auto_block_type_on_ms_stereo_agrees_per_granule_and_responds_to_either_channel() throws
  {
    let rows = try stereoClicks(.midSide)
    #expect(rows.contains { $0[0].windowSwitchingFlag && $0[0].blockType != .long })
    for row in rows {
      #expect(row[0].blockType == row[1].blockType)
      #expect(row[0].windowSwitchingFlag == row[1].windowSwitchingFlag)
      #expect(row[0].mixedBlockFlag == row[1].mixedBlockFlag)
    }
  }

  @Test func auto_block_type_on_transient_burst_engages_start_short_sequence() throws {
    let seq = try cells(encode(clicks())).map(\.blockType)
    for bt in [BlockType.start, .short, .end] { #expect(seq.contains(bt)) }
    for (previous, current) in zip(seq, seq.dropFirst()) {
      switch (previous, current) {
      case (.long, .long), (.long, .start), (.start, .short), (.short, .short), (.short, .end),
        (.end, .long):
        break
      default: Issue.record("Unexpected block sequence \(previous) → \(current)")
      }
    }
  }

  @Test func auto_block_type_combines_with_outer_loop_and_roundtrips() throws {
    let bytes = try encode(clicks(), outer: true)
    let all = try cells(bytes)
    #expect(all.contains { $0.shortBlock })
    for cell in all {
      if cell.shortBlock { #expect(!cell.preflag) }
      #expect(cell.subblockGain.allSatisfy { $0 <= 7 })
    }
    #expect(try !integrationPackets(bytes).isEmpty)
  }

  @Test func auto_block_type_outer_loop_dispatches_start_end_through_long_primitive() throws {
    let all = try cells(encode(clicks(), outer: true))
    for bt in [BlockType.start, .end] {
      let transitions = all.filter { $0.blockType == bt }
      #expect(!transitions.isEmpty)
      #expect(transitions.allSatisfy { $0.windowSwitchingFlag && $0.scalefacCompress == 15 })
    }
  }

  @Test func mixed_auto_engages_mixed_block_on_low_band_dc_with_hf_clicks() throws {
    let pcm = clicks(carrier: true)
    let baseline = try cells(encode(pcm))
    #expect(!baseline.contains { $0.shortBlock && $0.mixedBlockFlag })
    let bytes = try encode(pcm, mixed: 8)
    let all = try cells(bytes)
    let mixed = all.filter { $0.shortBlock && $0.mixedBlockFlag }
    #expect(!mixed.isEmpty)
    #expect(mixed.allSatisfy { !$0.preflag })
    #expect(all.flatMap(\.subblockGain).allSatisfy { $0 <= 7 })
    #expect(try !integrationPackets(bytes).isEmpty)
  }

  @Test func mixed_auto_combines_with_outer_loop_and_roundtrips() throws {
    let bytes = try encode(clicks(carrier: true), mixed: 8, outer: true)
    let short = try cells(bytes).filter(\.shortBlock)
    let mixed = short.filter(\.mixedBlockFlag)
    #expect(!mixed.isEmpty)
    #expect(mixed.allSatisfy { $0.scalefacCompress == 15 })
    #expect(short.allSatisfy { !$0.preflag })
    #expect(try !integrationPackets(bytes).isEmpty)
  }

  @Test func mixed_burst_flags_flanking_transition_granules() throws {
    let seq = try cells(encode(clicks(carrier: true), mixed: 8))
    #expect(seq.contains { $0.shortBlock && $0.mixedBlockFlag })
    for (i, cell) in seq.enumerated() {
      if !cell.windowSwitchingFlag || cell.blockType == .long {
        #expect(!cell.mixedBlockFlag)
      } else if cell.blockType == .short {
        try #require(i > 0)
        let prev = seq[i - 1]
        #expect(prev.windowSwitchingFlag && [.start, .short].contains(prev.blockType))
        #expect(prev.mixedBlockFlag == cell.mixedBlockFlag)
        if i + 1 < seq.count {
          let next = seq[i + 1]
          #expect(next.windowSwitchingFlag && [.short, .end].contains(next.blockType))
          #expect(next.mixedBlockFlag == cell.mixedBlockFlag)
        }
      } else if cell.mixedBlockFlag {
        let at = cell.blockType == .start ? i + 1 : i - 1
        if seq.indices.contains(at) { #expect(seq[at].shortBlock && seq[at].mixedBlockFlag) }
      }
    }
  }

  @Test func auto_block_type_accepted_on_ms_stereo_encoder() throws {
    try modes(encoder(.jointStereo, stereo: .midSide), [auto])
  }

  @Test func auto_block_type_accepted_on_ms_auto_stereo_encoder() throws {
    try modes(encoder(.jointStereo, stereo: .automatic(threshold: 0.5)), [auto])
  }

  @Test func auto_block_type_accepted_on_independent_stereo() throws {
    try modes(encoder(.stereo), [auto])
    try modes(encoder(.dualChannel), [auto])
  }

  @Test func enable_auto_block_type_with_mixed_accepted_on_ms_stereo() throws {
    try modes(encoder(.jointStereo, stereo: .midSide), [autoMixed])
  }

  @Test func enable_auto_block_type_with_mixed_accepted_on_ms_auto_stereo() throws {
    try modes(encoder(.jointStereo, stereo: .automatic(threshold: 0.5)), [autoMixed])
  }

  @Test func enable_auto_block_type_with_mixed_accepted_on_independent_stereo() throws {
    try modes(encoder(.stereo), [autoMixed])
    try modes(encoder(.dualChannel), [autoMixed])
  }

  @Test func auto_block_type_default_off() throws {
    try modes(encoder(), [])
  }

  @Test func auto_block_type_enable_disable_round_trip() throws {
    try modes(encoder(), [auto, .long])
  }

  @Test func auto_block_type_mutually_exclusive_with_force_short() throws {
    try modes(encoder(), [auto, .short])
  }

  @Test func auto_block_type_mutually_exclusive_with_force_mixed() throws {
    try modes(encoder(), [auto, .mixed])
  }

  @Test func enable_auto_block_type_with_mixed_thresholds_round_trip() throws {
    try modes(encoder(), [autoMixed])
  }

  @Test func enable_auto_block_type_with_mixed_clears_force_toggles() throws {
    try modes(encoder(), [.short, autoMixed])
  }

  @Test func plain_auto_path_keeps_mixed_threshold_none() throws {
    try modes(encoder(), [auto])
  }

  @Test func auto_block_type_on_pure_sine_stays_long() throws {
    let all = try cells(encode(integrationSine(22050), mixed: nil))
    #expect(all.allSatisfy { !$0.windowSwitchingFlag && $0.blockType == .long })
  }

  @Test func mixed_auto_on_pure_sine_stays_long() throws {
    let all = try cells(encode(integrationSine(22050), mixed: 4))
    #expect(all.allSatisfy { !$0.windowSwitchingFlag && $0.blockType == .long })
  }

  @Test func auto_block_type_stream_is_demuxer_accepted() throws {
    #expect(try !integrationPackets(encode(clicks(count: 22050))).isEmpty)
  }

  @Test func auto_block_type_outer_loop_start_end_stream_is_demuxer_accepted() throws {
    #expect(try !integrationPackets(encode(clicks(), outer: true)).isEmpty)
  }
}
