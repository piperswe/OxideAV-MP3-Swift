import Foundation

public enum MP3MuxerError: Error, Equatable {
    case headerAlreadyWritten, missingHeader, alreadyFinished, invalidStream, outputFailed
}

/// Writes MPEG audio packets immediately. A seekable destination receives a finalized
/// Xing/Info frame when the trailer is written. Pipes retain the placeholder totals.
public class MP3StreamMuxer {
    private let append: (Data) throws -> Void
    private let patchCarrier: (Data) throws -> Void
    private var headerWritten = false
    private var finished = false
    private var failed = false
    private var byteCount = 0
    private var offsets: [Int] = []
    private var carrier: (header: MP3FrameHeader, toc: Bool)?
    private var initialIndex: Int?
    private var variableBitrate = false

    fileprivate init(append: @escaping (Data) throws -> Void, patchCarrier: @escaping (Data) throws -> Void) {
        self.append = append
        self.patchCarrier = patchCarrier
    }

    fileprivate static func validate(_ streamCodecs: [String]) throws {
        guard streamCodecs.count == 1, ["mp1", "mp2", "mp3"].contains(streamCodecs[0]) else {
            throw MP3MuxerError.invalidStream
        }
    }

    /// The caller owns the handle and keeps its position under the muxer's control
    /// from initialization through the trailer. Existing data before that position is preserved.
    @available(macOS 10.15.4, iOS 13.4, tvOS 13.4, watchOS 6.2, *)
    public convenience init(output: FileHandle, streamCodecs: [String] = ["mp3"]) throws {
        try Self.validate(streamCodecs)
        let start = try? output.offset()
        self.init(append: { try output.write(contentsOf: $0) }, patchCarrier: { data in
            guard let start else { return }
            let end = try output.offset()
            do { try output.seek(toOffset: start) } catch { return }
            try output.write(contentsOf: data)
            try output.seek(toOffset: end)
        })
    }

    public func writeHeader() throws {
        guard !headerWritten else { throw MP3MuxerError.headerAlreadyWritten }
        headerWritten = true
    }

    public func writePacket(_ packet: MP3Packet) throws {
        try writeFrame(packet.data)
    }

    public func writeFrame(_ bytes: [UInt8]) throws {
        guard headerWritten else { throw MP3MuxerError.missingHeader }
        guard !failed else { throw MP3MuxerError.outputFailed }
        guard !finished else { throw MP3MuxerError.alreadyFinished }
        guard !bytes.isEmpty else { return }
        let header = try MP3FrameHeader.parse(bytes)
        if offsets.isEmpty {
            initialIndex = header.bitrateIndex
            if header.layer == .layerIII, header.frameLength != nil {
                let clean = try MP3FrameHeader(rawValue: (header.rawValue | 0x10000) & ~0x200)
                for wantsTOC in [true, false] {
                    let tag = XingTag(id: .info, frames: 0, bytes: 0, toc: wantsTOC ? Array(repeating: 0, count: 100) : nil)
                    if let frame = try? tag.buildInfoFrame(header: clean) {
                        try writeBytes(frame)
                        carrier = (clean, wantsTOC)
                        break
                    }
                }
            }
        } else if initialIndex != header.bitrateIndex {
            variableBitrate = true
        }
        let offset = byteCount
        try writeBytes(bytes)
        offsets.append(offset)
    }

    private func writeBytes(_ bytes: [UInt8]) throws {
        do {
            try append(Data(bytes))
            byteCount += bytes.count
        } catch {
            failed = true
            throw error
        }
    }

    static func seekTable(offsets: [Int], total: Int) -> [UInt8] {
        var toc = Array(repeating: UInt8(0), count: 100)
        guard total > 0, !offsets.isEmpty else { return toc }
        for i in 1..<100 {
            let frame = (i * offsets.count) / 100
            let product = UInt64(offsets[frame]).multipliedFullWidth(by: 256)
            toc[i] = UInt8(clamping: UInt64(total).dividingFullWidth(product).quotient)
        }
        return toc
    }

    public func writeTrailer() throws {
        guard !failed else { throw MP3MuxerError.outputFailed }
        guard !finished else { return }
        if let carrier {
            let tag = XingTag(id: variableBitrate ? .xing : .info, frames: UInt32(clamping: offsets.count),
                              bytes: UInt32(clamping: byteCount),
                              toc: carrier.toc ? Self.seekTable(offsets: offsets, total: byteCount) : nil)
            let frame = try tag.buildInfoFrame(header: carrier.header)
            do { try patchCarrier(Data(frame)) } catch {
                failed = true
                throw error
            }
        }
        finished = true
    }
}

/// Collects the complete MPEG audio stream in memory.
public final class MP3Muxer: MP3StreamMuxer {
    private final class Buffer { var data = Data() }
    private let buffer: Buffer

    public init() {
        let buffer = Buffer()
        self.buffer = buffer
        super.init(append: { buffer.data.append($0) }, patchCarrier: { frame in
            buffer.data.replaceSubrange(0..<frame.count, with: frame)
        })
    }

    public convenience init(streamCodecs: [String]) throws {
        try Self.validate(streamCodecs)
        self.init()
    }

    public func finish() throws -> Data {
        try writeTrailer()
        return buffer.data
    }

    public func finish(to url: URL) throws {
        try finish().write(to: url, options: .atomic)
    }
}
