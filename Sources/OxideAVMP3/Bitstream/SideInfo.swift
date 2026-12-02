// MPEG Layer III side information, ISO/IEC 11172-3 and 13818-3, section 2.4.1.7.
enum BlockType: Int, CaseIterable, Sendable {
    case long, start, short, end
}

struct GranuleChannel: Equatable, Sendable {
    var part23Length = 0
    var bigValues = 0
    var globalGain = 0
    var scalefacCompress = 0
    var windowSwitchingFlag = false
    var blockType = BlockType.long
    var mixedBlockFlag = false
    var tableSelect = [0, 0, 0]
    var subblockGain = [0, 0, 0]
    var region0Count = 0
    var region1Count = 0
    var preflag = false
    var scalefacScale = false
    var count1tableSelect = false

    var shortBlock: Bool { windowSwitchingFlag && blockType == .short }
}

struct SideInfo: Equatable, Sendable {
    var mainDataBegin = 0
    var privateBits = 0
    var scfsi = Array(repeating: Array(repeating: false, count: 4), count: 2)
    var granules = Array(repeating: [GranuleChannel(), GranuleChannel()], count: 2)
    var channels: Int
    var granuleCount: Int
    var lsf: Bool { granuleCount == 1 }
    var byteLength: Int {
        if lsf { return channels == 1 ? 9 : 17 }
        return channels == 1 ? 17 : 32
    }
}

enum SideInfoError: Error { case notLayerIII, tooShort }

func parseSideInfo(_ header: MP3FrameHeader, _ data: [UInt8]) throws -> SideInfo {
    guard header.layer == .layerIII else { throw SideInfoError.notLayerIII }
    let lsf = header.version != .mpeg1
    let mono = header.channelMode == .mono
    var si = SideInfo(channels: header.channels, granuleCount: lsf ? 1 : 2)
    guard data.count >= si.byteLength else { throw SideInfoError.tooShort }
    var reader = MainDataReader(data)
    si.mainDataBegin = reader.read(lsf ? 8 : 9)
    si.privateBits = reader.read(lsf ? (mono ? 1 : 2) : (mono ? 5 : 3))
    if !lsf {
        for ch in 0..<si.channels {
            for group in 0..<4 { si.scfsi[ch][group] = reader.read(1) != 0 }
        }
    }
    for gr in 0..<si.granuleCount {
        for ch in 0..<si.channels {
            var gc = GranuleChannel()
            gc.part23Length = reader.read(12)
            gc.bigValues = reader.read(9)
            gc.globalGain = reader.read(8)
            gc.scalefacCompress = reader.read(lsf ? 9 : 4)
            gc.windowSwitchingFlag = reader.read(1) != 0
            if gc.windowSwitchingFlag {
                gc.blockType = BlockType(rawValue: reader.read(2))!
                gc.mixedBlockFlag = reader.read(1) != 0
                gc.tableSelect[0] = reader.read(5)
                gc.tableSelect[1] = reader.read(5)
                for i in 0..<3 { gc.subblockGain[i] = reader.read(3) }
                gc.region0Count = gc.blockType == .short && !gc.mixedBlockFlag ? 8 : 7
                gc.region1Count = 63
            } else {
                for i in 0..<3 { gc.tableSelect[i] = reader.read(5) }
                gc.region0Count = reader.read(4)
                gc.region1Count = reader.read(3)
            }
            if !lsf { gc.preflag = reader.read(1) != 0 }
            gc.scalefacScale = reader.read(1) != 0
            gc.count1tableSelect = reader.read(1) != 0
            si.granules[gr][ch] = gc
        }
    }
    return si
}
