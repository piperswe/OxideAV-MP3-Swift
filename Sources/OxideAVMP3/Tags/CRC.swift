/// Polynomial x^16 + x^15 + x^2 + 1, in transmission order, initialized to all ones.
public func crc16Bits(_ bits: some Sequence<UInt8>) -> UInt16 {
    bits.reduce(UInt16.max) { state, bit in
        let feedback = ((state >> 15) ^ UInt16(bit)) & 1
        return (state << 1) ^ (feedback == 1 ? 0x8005 : 0)
    }
}

public func crc16Layer3(header: [UInt8], sideInfo: [UInt8]) -> UInt16 {
    precondition(header.count >= 4)
    let lsf = (header[1] & 0x18) != 0x18
    let mono = (header[3] >> 6) == 3
    let sideBits = lsf ? (mono ? 72 : 136) : (mono ? 135 : 256)
    precondition(sideInfo.count >= (sideBits + 7) / 8)
    var crc = UInt16.max
    for i in 0..<(16 + sideBits) {
        let byte = i < 16 ? header[2 + i / 8] : sideInfo[(i - 16) / 8]
        let bit = UInt16((byte >> (7 - i % 8)) & 1)
        let feedback = (crc >> 15) ^ bit
        crc = (crc << 1) ^ (feedback == 1 ? 0x8005 : 0)
    }
    return crc
}

/// Reflected CRC-16 used by the LAME music and tag checksums.
public func crc16Reflected(_ initial: UInt16, _ bytes: some Sequence<UInt8>) -> UInt16 {
    var crc = initial
    for byte in bytes {
        crc ^= UInt16(byte)
        for _ in 0..<8 { crc = (crc >> 1) ^ (crc & 1 == 1 ? 0xA001 : 0) }
    }
    return crc
}
