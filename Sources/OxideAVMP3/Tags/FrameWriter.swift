public enum MP3FrameEncodingError: Error, Equatable {
    case notLayerIII, freeFormat, frameTooSmall, invalidSideInformation
}

extension FixedWidthInteger {
    var mpegBigEndianBytes: [UInt8] {
        stride(from: 0, to: Self.bitWidth, by: 8).reversed().map { shift in
            UInt8(truncatingIfNeeded: self >> shift)
        }
    }
}

func writeHeader(_ header: MP3FrameHeader) -> [UInt8] {
    header.rawValue.mpegBigEndianBytes
}

public func makeSilentHeader(sampleRate: Int, bitrateKbps: Int, mode: ChannelMode) throws -> MP3FrameHeader {
    let rates = [44100, 48000, 32000, 22050, 24000, 16000, 11025, 12000, 8000]
    guard let index = rates.firstIndex(of: sampleRate) else { throw MP3FrameEncodingError.freeFormat }
    let version = [3, 2, 0][index / 3]
    let ladder = MP3FrameHeader.bitrateTables[version == 3 ? 2 : 4]
    guard let bitrate = ladder.firstIndex(of: bitrateKbps) else { throw MP3FrameEncodingError.freeFormat }
    var raw = UInt32(0xffe3_0004)
    raw |= UInt32(version << 19)
    raw |= UInt32((bitrate + 1) << 12)
    raw |= UInt32((index % 3) << 10)
    raw |= UInt32(mode.rawValue << 6)
    return try MP3FrameHeader(rawValue: raw)
}

func writeSideInfo(_ side: SideInfo, version: MPEGVersion, channels: Int) throws -> [UInt8] {
    let lsf = version != .mpeg1
    let mono = channels == 1
    guard (1...2).contains(channels), side.channels == channels, side.lsf == lsf,
          side.granules.count >= side.granuleCount else { throw MP3FrameEncodingError.invalidSideInformation }
    var writer = MainDataWriter()
    writer.write(side.mainDataBegin, lsf ? 8 : 9)
    writer.write(side.privateBits, lsf ? (mono ? 1 : 2) : (mono ? 5 : 3))
    if !lsf {
        guard side.scfsi.count >= channels else { throw MP3FrameEncodingError.invalidSideInformation }
        for flags in side.scfsi.prefix(channels) {
            guard flags.count == 4 else { throw MP3FrameEncodingError.invalidSideInformation }
            for flag in flags { writer.write(flag ? 1 : 0, 1) }
        }
    }
    for row in side.granules.prefix(side.granuleCount) {
        guard row.count >= channels else { throw MP3FrameEncodingError.invalidSideInformation }
        for gc in row.prefix(channels) {
            writer.write(gc.part23Length, 12)
            writer.write(gc.bigValues, 9)
            writer.write(gc.globalGain, 8)
            writer.write(gc.scalefacCompress, lsf ? 9 : 4)
            writer.write(gc.windowSwitchingFlag ? 1 : 0, 1)
            guard gc.tableSelect.count == 3, gc.subblockGain.count == 3 else {
                throw MP3FrameEncodingError.invalidSideInformation
            }
            if gc.windowSwitchingFlag {
                writer.write(gc.blockType.rawValue, 2)
                writer.write(gc.mixedBlockFlag ? 1 : 0, 1)
                for table in gc.tableSelect.prefix(2) { writer.write(table, 5) }
                for gain in gc.subblockGain { writer.write(gain, 3) }
            } else {
                for table in gc.tableSelect { writer.write(table, 5) }
                writer.write(gc.region0Count, 4)
                writer.write(gc.region1Count, 3)
            }
            if !lsf { writer.write(gc.preflag ? 1 : 0, 1) }
            writer.write(gc.scalefacScale ? 1 : 0, 1)
            writer.write(gc.count1tableSelect ? 1 : 0, 1)
        }
    }
    return writer.finish()
}

func silentSideInfo(_ header: MP3FrameHeader) -> SideInfo {
    SideInfo(channels: header.channels, granuleCount: header.version == .mpeg1 ? 2 : 1)
}

/// A single Layer III frame with empty spectral data and no CRC, at the given header geometry.
public func encodeSilentFrame(_ header: MP3FrameHeader) throws -> [UInt8] {
    guard header.layer == .layerIII else { throw MP3FrameEncodingError.notLayerIII }
    guard let length = header.frameLength else { throw MP3FrameEncodingError.freeFormat }
    guard length >= 4 + header.sideInfoLength else { throw MP3FrameEncodingError.frameTooSmall }
    return (header.rawValue | 0x10000).mpegBigEndianBytes + [UInt8](repeating: 0, count: length - 4)
}
