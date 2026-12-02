import Foundation

/// Search integer delays by peak normalized cross-correlation on the selected channel,
/// then measure normalized RMS over every channel in the steady-state region.
func compareValidator(_ reference: [[Double]], _ ours: [[Int16]], channel: Int = 0) throws -> (ncc: Double, nrmse: Double, lag: Int) {
    guard reference.count == ours.count, reference.indices.contains(channel) else {
        throw IntegrationFailure("Missing validator channel")
    }
    let a = reference[channel], b = ours[channel]
    let anchor = 3 * 576, window = 8 * 576
    var best = (ncc: -Double.infinity, lag: 0)
    for lag in (-6 * 576)...(6 * 576) {
        let lo = max(anchor, -lag), hi = min(anchor + window, min(a.count,b.count - lag))
        guard hi - lo > 1000 else { continue }
        var dot = 0.0, xx = 0.0, yy = 0.0
        for i in lo..<hi {
            let x = a[i], y = Double(b[i + lag]) / 32768
            dot += x * y; xx += x * x; yy += y * y
        }
        let ncc = dot / max(1e-30, sqrt(xx) * sqrt(yy))
        if ncc > best.ncc { best = (ncc,lag) }
    }
    var error = 0.0, referencePower = 0.0, overlap = 0
    for ch in reference.indices {
        let lo = max(2 * 576, -best.lag)
        let hi = min(reference[ch].count - 2 * 576, ours[ch].count - best.lag)
        if hi <= lo { continue }
        for i in lo..<hi {
            let x = reference[ch][i], y = Double(ours[ch][i + best.lag]) / 32768
            error += (x - y) * (x - y); referencePower += x * x; overlap += 1
        }
    }
    guard overlap > 1000 else { throw IntegrationFailure("Insufficient PCM overlap after alignment") }
    return (best.ncc,sqrt(error / max(1e-30,referencePower)),best.lag)
}

func decodeWave(_ url: URL) throws -> (rate: Int, planes: [[Double]]) {
    let data = Array(try Data(contentsOf: url))
    guard data.count >= 44, data[0..<4].elementsEqual("RIFF".utf8), data[8..<12].elementsEqual("WAVE".utf8) else {
        throw IntegrationFailure("Invalid validator RIFF/WAVE header")
    }
    func u16(_ at: Int) -> Int { Int(data[at]) | Int(data[at + 1]) << 8 }
    func u32(_ at: Int) -> Int { u16(at) | u16(at + 2) << 16 }
    var pos = 12, rate = 0, planes = [[Double]]()
    while pos + 8 <= data.count {
        let kind = String(decoding: data[pos..<pos + 4], as: UTF8.self), length = u32(pos + 4)
        let start = pos + 8, end = start + length
        guard end <= data.count else { throw IntegrationFailure("Truncated WAV \(kind) chunk") }
        if kind == "fmt " {
            guard length >= 16, u16(start) == 1, u16(start + 14) == 16 else { throw IntegrationFailure("Expected PCM16") }
            rate = u32(start + 4)
            planes = Array(repeating: [], count: u16(start + 2))
        } else if kind == "data" {
            guard !planes.isEmpty && length.isMultiple(of: 2 * planes.count) else {
                throw IntegrationFailure("Invalid PCM format or length")
            }
            for i in 0..<length / 2 {
                let sample = Int16(bitPattern: UInt16(u16(start + i * 2)))
                planes[i % planes.count].append(Double(sample) / 32768)
            }
        }
        pos = end + length % 2
    }
    return (rate,planes)
}
