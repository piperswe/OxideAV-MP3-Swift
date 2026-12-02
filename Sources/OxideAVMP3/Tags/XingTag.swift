public enum MP3TagError: Error, Equatable {
    case flagFieldMismatch, payloadTooLarge, truncated, missingEncoderString
}

func tagWord32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
    bytes[offset..<(offset + 4)].reduce(0) { ($0 << 8) | UInt32($1) }
}

public struct XingTag: Equatable, Sendable {
    public enum ID: String, Sendable { case xing = "Xing", info = "Info" }
    public var id: ID
    public var flags: UInt32
    public var frames: UInt32?
    public var bytes: UInt32?
    public var toc: [UInt8]?
    public var quality: UInt32?

    /// Supplying explicit flags also allows encoder templates with automatically filled fields.
    public init(id: ID, flags: UInt32? = nil, frames: UInt32? = nil, bytes: UInt32? = nil,
                toc: [UInt8]? = nil, quality: UInt32? = nil) {
        self.id = id
        self.frames = frames
        self.bytes = bytes
        self.toc = toc
        self.quality = quality
        self.flags = flags ?? Self.fieldFlags(frames, bytes, toc, quality)
    }

    private static func fieldFlags(_ frames: UInt32?, _ bytes: UInt32?, _ toc: [UInt8]?, _ quality: UInt32?) -> UInt32 {
        var flags: UInt32 = 0
        if frames != nil { flags |= 1 }
        if bytes != nil { flags |= 2 }
        if toc != nil { flags |= 4 }
        if quality != nil { flags |= 8 }
        return flags
    }

    public var encodedLength: Int {
        let words = (flags & 0xB).nonzeroBitCount
        return 8 + 4 * words + (flags & 4 == 0 ? 0 : 100)
    }

    public func encoded() throws -> [UInt8] {
        guard flags & 15 == Self.fieldFlags(frames, bytes, toc, quality), toc == nil || toc?.count == 100
        else { throw MP3TagError.flagFieldMismatch }
        var payload = Array(id.rawValue.utf8) + flags.mpegBigEndianBytes
        if let frames { payload += frames.mpegBigEndianBytes }
        if let bytes { payload += bytes.mpegBigEndianBytes }
        if let toc { payload += toc }
        if let quality { payload += quality.mpegBigEndianBytes }
        return payload
    }

    public func buildInfoFrame(header: MP3FrameHeader) throws -> [UInt8] {
        var frame = try encodeSilentFrame(header)
        let offset = 4 + header.sideInfoLength
        let payload = try encoded()
        guard frame.count - offset >= payload.count else { throw MP3TagError.payloadTooLarge }
        frame.replaceSubrange(offset..<(offset + payload.count), with: payload)
        return frame
    }

    /// A protected information frame may use either the tabulated offset or the offset after its CRC.
    public static func locate(in frame: [UInt8], header: MP3FrameHeader) -> (offset: Int, tag: Self)? {
        guard header.layer == .layerIII else { return nil }
        let first = 4 + header.sideInfoLength
        for offset in header.crcProtected ? [first, first + 2] : [first] {
            guard frame.count >= offset + 8,
                  let id = ID(rawValue: String(decoding: frame[offset..<(offset + 4)], as: UTF8.self)) else { continue }
            let flags = tagWord32(frame, offset + 4)
            var tag = Self(id: id, flags: flags)
            guard frame.count - offset >= tag.encodedLength else { continue }
            var cursor = offset + 8
            func word() -> UInt32 {
                defer { cursor += 4 }
                return tagWord32(frame, cursor)
            }
            if flags & 1 != 0 { tag.frames = word() }
            if flags & 2 != 0 { tag.bytes = word() }
            if flags & 4 != 0 {
                tag.toc = Array(frame[cursor..<(cursor + 100)])
                cursor += 100
            }
            if flags & 8 != 0 { tag.quality = word() }
            return (offset, tag)
        }
        return nil
    }
}
