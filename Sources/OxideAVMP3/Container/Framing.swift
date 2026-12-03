import Foundation

struct FramingKey: Equatable {
    let version: MPEGVersion
    let layer: MPEGLayer
    let rate: Int
    let free: Bool

    init(_ header: MP3FrameHeader) {
        version = header.version
        layer = header.layer
        rate = header.sampleRate
        free = header.isFreeFormat
    }
}

struct FramerState {
    var key: FramingKey?
    var freeBase: Int?
}

struct LocatedFrame {
    let offset: Int
    let length: Int
    let header: MP3FrameHeader
    let isInformation: Bool
    var end: Int { offset + length }
}

struct MPEGFraming {
    let data: Data
    let end: Int

    func header(at offset: Int) -> MP3FrameHeader? {
        guard offset >= 0, end - offset >= 4, data[offset] == 0xff else { return nil }
        var value = UInt32(data[offset]) << 24
        value |= UInt32(data[offset + 1]) << 16
        value |= UInt32(data[offset + 2]) << 8
        return try? MP3FrameHeader(rawValue: value | UInt32(data[offset + 3]))
    }

    func matches(_ signature: String, at offset: Int) -> Bool {
        let bytes = signature.utf8
        let count = bytes.count
        guard offset >= data.startIndex, count <= end - offset else { return false }
        return data[offset..<(offset + count)].elementsEqual(bytes)
    }

    func id3Length(at offset: Int, validate: Bool = true) -> Int? {
        guard end - offset >= 10, matches("ID3", at: offset) else { return nil }
        let size = data[(offset + 6)..<(offset + 10)]
        if validate && (data[offset + 3] == 255 || data[offset + 4] == 255 || size.contains(where: { $0 >= 128 })) {
            return nil
        }
        return 10 + size.reduce(0) { ($0 << 7) | Int($1) } + (data[offset + 5] & 0x10 == 0 ? 0 : 10)
    }

    private enum Follower {
        case endOrTag, header(MP3FrameHeader), junk
    }

    private func follower(at offset: Int) -> Follower {
        if end - offset < 4 || id3Length(at: offset) != nil || matches("TAG", at: offset) {
            return .endOrTag
        }
        return header(at: offset).map(Follower.header) ?? .junk
    }

    private func confirms(at start: Int, key: FramingKey, base: Int?, depth: Int) -> Bool {
        var offset = start
        for _ in 0..<depth {
            switch follower(at: offset) {
            case .endOrTag: return true
            case .junk: return false
            case .header(let next):
                guard FramingKey(next) == key,
                      let length = next.frameLength ?? base.flatMap(next.frameLength(freeFormatBase:)),
                      length >= next.structuralLength else { return false }
                offset += length
            }
        }
        return true
    }

    private func measureFreeBase(at offset: Int, header: MP3FrameHeader, key: FramingKey) -> Int? {
        let maxRate: Int
        switch header.layer {
        case .layerI: maxRate = header.version.isLSF ? 256 : 448
        case .layerII: maxRate = header.version.isLSF ? 160 : 384
        case .layerIII: maxRate = header.version.isLSF ? 320 : 640
        }
        let slot = header.slotBytes
        let maxLength = (maxRate * 1000 * header.samplesPerFrame / (8 * header.sampleRate * slot) + 1) * slot
        let first = offset + header.structuralLength
        let last = min(offset + maxLength, end - 4)
        guard first <= last else { return nil }
        for nextOffset in first...last {
            guard let next = self.header(at: nextOffset), FramingKey(next) == key else { continue }
            let base = nextOffset - offset - (header.padding ? slot : 0)
            guard base >= header.structuralLength, let length = next.frameLength(freeFormatBase: base) else { continue }
            if confirms(at: nextOffset + length, key: key, base: base, depth: 1) { return base }
        }
        return nil
    }

    private func cutSplice(in range: Range<Int>) -> Int? {
        for offset in range {
            guard let header = header(at: offset), header.emphasis != .reserved,
                  let length = header.frameLength, length >= header.structuralLength, length <= end - offset else { continue }
            if confirms(at: offset + length, key: FramingKey(header), base: nil, depth: 3) { return offset }
        }
        return nil
    }

    func next(from start: Int, state: inout FramerState, maxSkip: Int? = nil) -> LocatedFrame? {
        var offset = start
        var boundary = true
        while end - offset >= 4 {
            if let maxSkip, offset - start > maxSkip { return nil }
            if boundary {
                if let length = id3Length(at: offset), length <= end - offset {
                    offset += length
                    continue
                }
                if matches("TAG", at: offset) {
                    let length = matches("TAG+", at: offset) ? 227 : 128
                    if length <= end - offset {
                        switch follower(at: offset + length) {
                        case .junk: break
                        default: offset += length; continue
                        }
                    }
                }
            }

            let position = offset
            let trusted = boundary
            offset += 1
            boundary = false
            guard let header = header(at: position), trusted || header.emphasis != .reserved else { continue }
            let key = FramingKey(header)
            let sameBoundary = trusted && state.key == key
            var base: Int?
            if header.isFreeFormat {
                if sameBoundary, let saved = state.freeBase, let length = header.frameLength(freeFormatBase: saved),
                   confirms(at: position + length, key: key, base: saved, depth: 1) {
                    base = saved
                } else {
                    base = measureFreeBase(at: position, header: header, key: key) ?? (sameBoundary ? state.freeBase : nil)
                }
            }
            guard let length = header.frameLength ?? base.flatMap(header.frameLength(freeFormatBase:)),
                  length >= header.structuralLength else { continue }
            let nextOffset = position + length
            if nextOffset > end {
                if sameBoundary { return nil }
                continue
            }
            if sameBoundary {
                if case .junk = follower(at: nextOffset), let cut = cutSplice(in: (position + 1)..<nextOffset) {
                    offset = cut
                    continue
                }
            } else if !confirms(at: nextOffset, key: key, base: base, depth: trusted ? 1 : 3) {
                continue
            }
            state = FramerState(key: key, freeBase: base)
            let xingOffset = position + 4 + header.sideInfoLength
            func hasMagic(at atOffset: Int) -> Bool {
                atOffset + 4 <= nextOffset && (matches("Info", at: atOffset) || matches("Xing", at: atOffset))
            }
            let info = header.layer == .layerIII && (hasMagic(at: xingOffset) || header.crcProtected && hasMagic(at: xingOffset + 2))
            return LocatedFrame(offset: position, length: length, header: header, isInformation: info)
        }
        return nil
    }
}
