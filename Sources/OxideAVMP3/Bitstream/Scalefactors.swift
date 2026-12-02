// MPEG-1 table B.2 and MPEG-2 LSF scale-factor partitions.
let mpeg1Slen = [(0,0), (0,1), (0,2), (0,3), (3,0), (1,1), (1,2), (1,3),
                 (2,1), (2,2), (2,3), (3,1), (3,2), (3,3), (4,2), (4,3)]

struct ScaleFactors: Equatable, Sendable {
    var long = Array(repeating: 0, count: 21)
    var short = Array(repeating: [0, 0, 0], count: 12)
    var preflag = false
    var intensityScale = false
}

struct FrameScaleFactors {
    var granules = Array(repeating: [ScaleFactors(), ScaleFactors()], count: 2)
    var part2Bits = [[0, 0], [0, 0]]
    let granuleCount: Int
    let channels: Int
}

struct LSFScaleParams {
    let slen: [Int]
    let nrOfSfb: [Int]
    let preflag: Bool
    let intensityScale: Bool
}

func lsfScaleParams(_ compress: Int, _ block: BlockType, _ mixed: Bool, _ intensityRight: Bool) -> LSFScaleParams {
    let row = block == .short ? (mixed ? 2 : 1) : 0
    let sc = intensityRight ? compress >> 1 : compress
    let widths: [Int]
    let counts: [[Int]]
    switch (intensityRight, sc) {
    case (false, ..<400):
        widths = [(sc >> 4) / 5, (sc >> 4) % 5, (sc % 16) >> 2, sc % 4]
        counts = [[6,5,5,5], [9,9,9,9], [6,9,9,9]]
    case (false, ..<500):
        let v = sc - 400
        widths = [(v >> 2) / 5, (v >> 2) % 5, v % 4, 0]
        counts = [[6,5,7,3], [9,9,12,6], [6,9,12,6]]
    case (false, _):
        widths = [(sc - 500) / 3, (sc - 500) % 3, 0, 0]
        counts = [[11,10,0,0], [18,18,0,0], [15,18,0,0]]
    case (true, ..<180):
        widths = [sc / 36, (sc % 36) / 6, sc % 6, 0]
        counts = [[7,7,7,0], [12,12,12,0], [6,15,12,0]]
    case (true, ..<244):
        let v = sc - 180
        widths = [(v % 64) >> 4, (v % 16) >> 2, v % 4, 0]
        counts = [[6,6,6,3], [12,9,9,6], [6,12,9,6]]
    default:
        widths = [(sc - 244) / 3, (sc - 244) % 3, 0, 0]
        counts = [[8,8,5,0], [15,12,9,0], [6,18,9,0]]
    }
    return LSFScaleParams(slen: widths, nrOfSfb: counts[row], preflag: !intensityRight && sc >= 500,
                          intensityScale: intensityRight && compress & 1 == 1)
}

/// Visit scalefactors in transmitted order. A nil window identifies a long band.
private func mpeg1Bands(_ gc: GranuleChannel, _ scfsi: [Bool], _ gr: Int,
                        visit: (Int, Int?, Int, Bool) -> Void) {
    let (slen1, slen2) = mpeg1Slen[gc.scalefacCompress & 15]
    if gc.shortBlock {
        if gc.mixedBlockFlag {
            for band in 0..<8 { visit(band, nil, slen1, false) }
        }
        for band in (gc.mixedBlockFlag ? 3 : 0)..<12 {
            for win in 0..<3 { visit(band, win, band < 6 ? slen1 : slen2, false) }
        }
    } else {
        for (group, bands) in [0..<6, 6..<11, 11..<16, 16..<21].enumerated() {
            for band in bands {
                visit(band, nil, band <= 10 ? slen1 : slen2, gr == 1 && scfsi[group])
            }
        }
    }
}

private func lsfBands(_ gc: GranuleChannel, _ params: LSFScaleParams, visit: (Int, Int?, Int) -> Void) {
    let longCount = gc.shortBlock ? (gc.mixedBlockFlag ? 6 : 0) : 21
    let firstShort = gc.mixedBlockFlag ? 3 : 0
    var index = 0
    for partition in 0..<4 {
        for _ in 0..<params.nrOfSfb[partition] {
            if index < longCount {
                visit(index, nil, params.slen[partition])
            } else {
                let offset = index - longCount
                visit(firstShort + offset / 3, offset % 3, params.slen[partition])
            }
            index += 1
        }
    }
}

func readMPEG1Scalefactors(_ r: inout MainDataReader, _ gc: GranuleChannel, _ scfsi: [Bool],
                           _ gr: Int, _ previous: ScaleFactors?) -> ScaleFactors {
    var sf = ScaleFactors(preflag: gc.preflag && !gc.shortBlock)
    mpeg1Bands(gc, scfsi, gr) { band, win, width, reuse in
        if let win { sf.short[band][win] = r.read(width) }
        else { sf.long[band] = reuse ? (previous?.long[band] ?? 0) : r.read(width) }
    }
    return sf
}

@discardableResult
func writeMPEG1Scalefactors(_ w: inout MainDataWriter, _ gc: GranuleChannel, _ sf: ScaleFactors,
                            _ scfsi: [Bool], _ gr: Int) -> Int {
    let start = w.bitPosition
    mpeg1Bands(gc, scfsi, gr) { band, win, width, reuse in
        if !reuse { w.write(win.map { sf.short[band][$0] } ?? sf.long[band], width) }
    }
    return w.bitPosition - start
}

func readLSFScalefactors(_ r: inout MainDataReader, _ gc: GranuleChannel, _ intensityRight: Bool) -> ScaleFactors {
    let params = lsfScaleParams(gc.scalefacCompress, gc.blockType, gc.mixedBlockFlag, intensityRight)
    var sf = ScaleFactors(preflag: params.preflag, intensityScale: params.intensityScale)
    lsfBands(gc, params) { band, win, width in
        let value = r.read(width)
        if let win { sf.short[band][win] = value } else { sf.long[band] = value }
    }
    return sf
}

@discardableResult
func writeLSFScalefactors(_ w: inout MainDataWriter, _ gc: GranuleChannel, _ sf: ScaleFactors,
                          _ intensityRight: Bool) -> Int {
    let start = w.bitPosition
    let params = lsfScaleParams(gc.scalefacCompress, gc.blockType, gc.mixedBlockFlag, intensityRight)
    lsfBands(gc, params) { band, win, width in
        w.write(win.map { sf.short[band][$0] } ?? sf.long[band], width)
    }
    return w.bitPosition - start
}

func lsfIllegalIntensityPositions(_ gc: GranuleChannel) -> ScaleFactors {
    let params = lsfScaleParams(gc.scalefacCompress, gc.blockType, gc.mixedBlockFlag, true)
    var sf = ScaleFactors(long: Array(repeating: 255, count: 21),
                          short: Array(repeating: [255,255,255], count: 12))
    lsfBands(gc, params) { band, win, width in
        let mark = width == 0 ? 255 : (1 << width) - 1
        if let win { sf.short[band][win] = mark } else { sf.long[band] = mark }
    }
    return sf
}

func decodeScalefactors(_ header: MP3FrameHeader, _ side: SideInfo, _ bytes: [UInt8]) throws -> FrameScaleFactors {
    var output = FrameScaleFactors(granuleCount: side.granuleCount, channels: side.channels)
    var reader = MainDataReader(bytes)
    let intensity = header.channelMode == .jointStereo && header.modeExtension & 1 != 0
    for gr in 0..<side.granuleCount {
        for ch in 0..<side.channels {
            let gc = side.granules[gr][ch]
            let start = reader.bitPosition
            if header.version == .mpeg1 {
                let previous = gr == 1 ? output.granules[0][ch] : nil
                output.granules[gr][ch] = readMPEG1Scalefactors(&reader, gc, side.scfsi[ch], gr, previous)
            } else {
                output.granules[gr][ch] = readLSFScalefactors(&reader, gc, intensity && ch == 1)
            }
            guard !reader.exhausted else { throw ScaleFactorError.outOfData }
            let consumed = reader.bitPosition - start
            output.part2Bits[gr][ch] = consumed
            reader.skipAvailable(max(0, gc.part23Length - consumed))
        }
    }
    return output
}
