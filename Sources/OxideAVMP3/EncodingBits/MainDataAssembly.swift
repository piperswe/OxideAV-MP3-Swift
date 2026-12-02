struct GranuleChannelData {
    var lines = [Int](repeating: 0, count: 576)
    var bigPairs = 0
    var count1Quads = 0
}

struct AssembledMainData {
    let bytes: [UInt8]
    let mainDataBegin: Int
    let part23Lengths: [[Int]]
    let totalBits: Int
}

func assembleMainData(
    _ header: MP3FrameHeader, _ side: inout SideInfo, _ sf: [[ScaleFactors]],
    _ data: [[GranuleChannelData]]
) throws -> AssembledMainData {
    var writer = MainDataWriter()
    var lengths = [[0, 0], [0, 0]]
    let intensity = header.channelMode == .jointStereo && header.modeExtension & 1 != 0
    for granule in 0..<side.granuleCount {
        for channel in 0..<side.channels {
            let gc = side.granules[granule][channel]
            let start = writer.bitPosition
            if header.version == .mpeg1 {
                _ = writeMPEG1Scalefactors(&writer, gc, sf[granule][channel], side.scfsi[channel], granule)
            } else {
                _ = writeLSFScalefactors(&writer, gc, sf[granule][channel], intensity && channel == 1)
            }
            let d = data[granule][channel]
            let ends = encoderRegionBoundaries(gc, d.bigPairs, header.sampleRate, header.version)
            try emitHuffman(
                &writer, d.lines, d.bigPairs, ends, gc.tableSelect, d.count1Quads, gc.count1tableSelect)
            lengths[granule][channel] = writer.bitPosition - start
        }
    }
    for gr in 0..<side.granuleCount {
        for ch in 0..<side.channels { side.granules[gr][ch].part23Length = lengths[gr][ch] }
    }
    side.mainDataBegin = 0
    return .init(bytes: writer.finish(), mainDataBegin: 0, part23Lengths: lengths, totalBits: writer.bitPosition)
}

struct ReservoirFrame {
    let mainData: [UInt8]
    let slotBytes: Int
    let lsf: Bool
}

struct ScheduledFrame: Equatable {
    let slot: [UInt8]
    let mainDataBegin: Int
}

enum ReservoirError: Error, Equatable {
    case reservoirOverflow(frame: Int, attempted: Int, cap: Int)
    case slotUnderflow(frame: Int, mainDataLength: Int, slotBytes: Int, priorReservoir: Int)
}

let mpeg1ReservoirCapacity = (1 << 9) - 1
let lsfReservoirCapacity = (1 << 8) - 1

func scheduleReservoir(_ frames: [ReservoirFrame]) throws -> [ScheduledFrame] {
    var bytes = [UInt8]()
    var total = 0
    var pointers = [Int]()
    for (index, frame) in frames.enumerated() {
        let available = total - bytes.count
        let cap = frame.lsf ? lsfReservoirCapacity : mpeg1ReservoirCapacity
        guard available <= cap else {
            throw ReservoirError.reservoirOverflow(frame: index, attempted: available, cap: cap)
        }
        guard frame.mainData.count <= available + frame.slotBytes else {
            throw ReservoirError.slotUnderflow(
                frame: index, mainDataLength: frame.mainData.count,
                slotBytes: frame.slotBytes, priorReservoir: available)
        }
        pointers.append(available)
        total += frame.slotBytes
        bytes.append(contentsOf: frame.mainData)
    }
    bytes.append(contentsOf: repeatElement(0, count: total - bytes.count))
    var start = 0
    return zip(frames, pointers).map { frame, pointer in
        let end = start + frame.slotBytes
        defer { start = end }
        return .init(slot: Array(bytes[start..<end]), mainDataBegin: pointer)
    }
}

func scheduleReservoir(_ frames: [ReservoirFrame], sideInfos: inout [SideInfo]) throws -> [ScheduledFrame] {
    precondition(frames.count == sideInfos.count)
    let scheduled = try scheduleReservoir(frames)
    for i in scheduled.indices { sideInfos[i].mainDataBegin = scheduled[i].mainDataBegin }
    return scheduled
}

struct ReservoirScheduler {
    private(set) var frames: [ReservoirFrame] = []
    mutating func push(_ frame: ReservoirFrame) { frames.append(frame) }
    func finish(sideInfos: inout [SideInfo]) throws -> [ScheduledFrame] {
        try scheduleReservoir(frames, sideInfos: &sideInfos)
    }
    func finish() throws -> [ScheduledFrame] { try scheduleReservoir(frames) }
}
