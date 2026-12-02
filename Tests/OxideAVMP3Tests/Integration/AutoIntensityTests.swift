import Foundation
import Testing

@testable import OxideAVMP3

struct AutoIntensityTests {
  private func encoder(_ coding: MP3StereoCoding) throws -> MP3Encoder {
    var config = EncoderConfig(sampleRate: 44100, bitrateKbps: 192, channelMode: .jointStereo)
    config.stereo = coding
    config.intensityStartBand = 8
    let encoder = try MP3Encoder(settings: config)
    try encoder.setBlockMode(.automatic(threshold: 10, mixedThreshold: nil))
    #expect(encoder.settings.stereo == coding)
    #expect(encoder.settings.intensityStartBand == 8)
    #expect(encoder.settings.blockMode == .automatic(threshold: 10, mixedThreshold: nil))
    return encoder
  }

  private func stream(_ coding: MP3StereoCoding, seconds: Int = 2) throws -> [UInt8] {
    let enc = try encoder(coding)
    var pcm = [Int16]()
    let scale = Float(Int16.max)
    for i in 0..<44100 * seconds {
      let t = Float(i) / 44100
      let low = sin(2 * Float.pi * 440 * t)
      let high = sin(2 * Float.pi * 8000 * t)
      let click: Float = i % 9216 < 64 ? (i.isMultiple(of: 2) ? 0.92 : -0.92) * scale : 0
      pcm.append(Int16(clamping: Int(((low * 0.07 + high * 0.09) * scale + click).rounded())))
      pcm.append(Int16(clamping: Int(((low * 0.05) * scale + click).rounded())))
    }
    try enc.pushSamples(pcm)
    return try enc.finish()
  }

  @Test func auto_ms_intensity_api_acceptance() throws {
    for mode in [MP3StereoCoding.midSide, .automatic(threshold: 0.5), .independent] {
      let enc = try encoder(mode)
      if mode == .independent || mode == .midSide {
        #expect(throws: MP3EncoderError.invalidConfiguration) {
          try enc.setBlockMode(.automatic(threshold: 10, mixedThreshold: 4))
        }
      }
    }
  }

  private func checkBlocks(_ coding: MP3StereoCoding) throws {
    let frames = try EncodedFrame.walk(stream(coding))
    #expect(!frames.isEmpty)
    var sawShort = false
    var sawLong = false
    for frame in frames {
      #expect(frame.header.channelMode == .jointStereo)
      #expect([1, 3].contains(frame.header.modeExtension))
      if coding == .independent { #expect(frame.header.modeExtension == 1) }
      for row in frame.granules {
        #expect(row[0].blockType == row[1].blockType)
        #expect(row[0].windowSwitchingFlag == row[1].windowSwitchingFlag)
        #expect(!row[0].mixedBlockFlag && !row[1].mixedBlockFlag)
        sawLong = sawLong || row[0].blockType == .long
        sawShort = sawShort || row[0].shortBlock
      }
    }
    #expect(sawLong && sawShort)
  }

  private func checkPositions(_ coding: MP3StereoCoding) throws {
    var reservoir = Reservoir()
    var checkedShort = false
    for (i, frame) in try EncodedFrame.walk(stream(coding)).enumerated() {
      let slot = Array(frame.frame.data.dropFirst(4 + frame.side.byteLength))
      let data = try reservoir.assemble(frame.side.mainDataBegin, slot)
      if i < 4 { continue }
      let factors = try decodeScalefactors(frame.header, frame.side, data)
      for (gr, row) in frame.granules.enumerated() {
        let sf = factors.granules[gr][1]
        if row[1].shortBlock && !row[1].mixedBlockFlag {
          checkedShort = true
          #expect(sf.short.flatMap { $0 }.allSatisfy { $0 <= 7 })
        } else {
          #expect(sf.long.allSatisfy { $0 <= 7 })
        }
      }
    }
    #expect(checkedShort)
  }

  private func checkStereoImage(_ coding: MP3StereoCoding) throws {
    let planes = try integrationDecode(stream(coding))
    let start = 4 * 1152 + 1057
    try #require(planes.count == 2 && planes.allSatisfy { $0.count > start + 8192 })
    func power(_ samples: [Int16]) -> Double {
      let coeff = 2 * cos(2 * Double.pi * 8000 / 44100)
      var s1 = 0.0
      var s2 = 0.0
      for sample in samples[start..<start + 8192] {
        let s0 = Double(sample) + coeff * s1 - s2
        s2 = s1
        s1 = s0
      }
      return s1 * s1 + s2 * s2 - coeff * s1 * s2
    }
    let left = power(planes[0])
    let right = power(planes[1])
    #expect(left > 0)
    #expect(sqrt(left / max(1, right)) > 1.8)
  }

  @Test func auto_ms_intensity_stream_mixes_block_types() throws { try checkBlocks(.midSide) }
  @Test func auto_is_only_stream_mixes_block_types_and_agrees() throws {
    try checkBlocks(.independent)
  }
  @Test func auto_ms_intensity_short_positions_in_range() throws { try checkPositions(.midSide) }
  @Test func auto_is_only_short_positions_in_range() throws { try checkPositions(.independent) }
  @Test func auto_ms_intensity_self_decode_left_leaning() throws { try checkStereoImage(.midSide) }
  @Test func auto_is_only_self_decode_left_leaning() throws { try checkStereoImage(.independent) }
  @Test func auto_ms_intensity_encode_is_bit_exact() throws {
    let a = try stream(.midSide, seconds: 1)
    #expect(try a == stream(.midSide, seconds: 1))
  }
  @Test func auto_is_only_encode_is_bit_exact() throws {
    let a = try stream(.independent, seconds: 1)
    #expect(try a == stream(.independent, seconds: 1))
  }
}
