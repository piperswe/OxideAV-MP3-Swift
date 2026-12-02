#if os(macOS) || os(Linux)
import Foundation
import XCTest
@testable import OxideAVMP3

private enum ForeignVerdict { case passed, split, unavailable }

private struct ForeignCase {
    enum Damage { case none, cutTail(Int), cutHead, junkHead, append(Int, String) }
    let label: String, rate: Int, channels: Int, samples: Int, args: [String]
    var damage = Damage.none
    var useFFmpeg = true

    static func matrix() -> [Self] {
        var cells = [Self]()
        func append(_ label: String, _ rate: Int, _ channels: Int, _ seconds: Double, _ options: [String],
                    _ damage: Damage = .none, ffmpeg: Bool = true) {
            let args = options + ["--resample", String(Double(rate) / 1000.0)]
            cells.append(Self(label: label, rate: rate, channels: channels, samples: Int(seconds * Double(rate)),
                              args: args, damage: damage, useFFmpeg: ffmpeg))
        }
        for rate in MatrixAudio.rates {
            for kbps in MatrixAudio.ladder(rate, foreign: true) {
                for mode in ["j","s","f","d","m"] {
                    append("cbr-\(rate)-\(kbps)k-\(mode)", rate, mode == "m" ? 1 : 2, 1.3,
                           ["--cbr","-b",String(kbps),"-m",mode])
                }
            }
        }
        for rate in MatrixAudio.rates {
            let rates = rate >= 32000 ? [20,100,300,420,600] : rate >= 16000 ? [12,100,200,300] : [12,36,100,150]
            for kbps in rates {
                for mode in ["j","m"] {
                    append("free-\(rate)-\(kbps)k-\(mode)", rate, mode == "m" ? 1 : 2, 1.3,
                           ["--freeformat","-b",String(kbps),"-m",mode], ffmpeg: false)
                }
            }
        }
        for rate in MatrixAudio.rates {
            for quality in [0,2,4,6,9] {
                for routine in ["--vbr-new","--vbr-old"] {
                    for mode in ["j","m"] {
                        append("vbr-\(rate)-V\(quality)\(routine)-\(mode)", rate, mode == "m" ? 1 : 2, 1.3,
                               [routine,"-V",String(quality),"-m",mode])
                    }
                }
            }
            let ladder = MatrixAudio.ladder(rate, foreign: true)
            for abr in [ladder[1],ladder[ladder.count / 2],ladder[ladder.count - 2]] {
                append("abr-\(rate)-\(abr)k",rate,2,1.3,["--abr",String(abr)])
            }
        }
        let flags = [
            ["-p"], ["--nores"], ["--strictly-enforce-ISO"], ["--buffer-constraint","strict"],
            ["--buffer-constraint","maximum"], ["-t"], ["-q","0"], ["-q","9"], ["-c","-o"],
            ["-e","5"], ["-e","c"], ["--scale","3"], ["--scale","0.01"], ["--lowpass","3"],
            ["--tt","title","--ta","artist","--id3v1-only"], ["--tt","title","--ta","artist","--id3v2-only"],
            ["--tt","title","--add-id3v2","--pad-id3v2-size","3000"],
            ["--tt","title","--add-id3v2","--id3v2-utf16"], ["-p","--nores","-m","s"],
            ["-p","-m","m"], ["-p","-V","3"], ["-V","5","-t"], ["-V","2","-b","128","-F"],
            ["-V","8","-B","64"], ["-V","4","-T"],
        ]
        for (rate,kbps) in [(44100,128),(22050,64),(11025,32)] {
            for f in flags {
                let args = (f.contains("-V") ? [] : ["-b",String(kbps)]) + f
                append("opt-\(rate)-\(f.joined())",rate,f.contains("m") ? 1 : 2,1.3,args)
            }
        }
        for rate in [44100,22050,8000] {
            for n in [1,100,576,1152,1153,2305] {
                for mode in ["j","m"] {
                    append("tiny-\(rate)-\(n)-\(mode)",rate,mode == "m" ? 1 : 2,Double(n) / Double(rate),
                           ["-m",mode,"-b",rate > 30000 ? "128" : "32"])
                }
            }
        }
        append("long-44100-V4",44100,2,40,["-V","4"])
        append("long-44100-cbr128",44100,2,40,["-b","128"])
        let damage: [(String,Damage)] = [("cut-tail-1",.cutTail(1)),("cut-tail-200",.cutTail(200)),
                                          ("cut-head-1500",.cutHead),("junk-head",.junkHead)]
        for (rate,br) in [(44100,"128"),(22050,"64"),(8000,"24")] {
            for (name,damage) in damage {
                for tag in ["-t","-T"] {
                    append("damaged-\(rate)-\(name)\(tag)",rate,2,1.6,["-b",br,tag],damage)
                }
            }
        }
        for (r1,r2) in [(44100,44100),(44100,22050),(48000,8000),(16000,32000)] {
            for tag in ["-t","-T"] {
                append("concat-\(r1)-\(r2)\(tag)",r1,2,1.2,["-V","5",tag],.append(r2,tag),ffmpeg: r1 == r2)
            }
        }
        return cells
    }

    func run(in tools: BlackBoxTools, index: Int) throws -> ForeignVerdict {
        func lame(rate: Int, count: Int, args: [String]) throws -> [UInt8]? {
            let pcm = MatrixAudio.material(rate: rate, channels: channels, samples: count, seed: index)
            try tools.writeWAV(pcm, rate: rate, channels: channels)
            let out = tools.file("lame.mp3")
            let result = try tools.run("lame", ["--quiet"] + args + [tools.file("source.wav").path, out.path])
            guard result.status == 0 else { return nil }
            return try Array(Data(contentsOf: out))
        }
        guard var bytes = try lame(rate: rate, count: samples, args: args) else { return .unavailable }
        let intact: Bool
        switch damage {
        case .none: intact = true
        case .cutTail(let n): bytes.removeLast(n); intact = false
        case .cutHead: bytes = Array(bytes.dropFirst(1500)); intact = false
        case .junkHead: bytes = (0..<777).map { UInt8($0 * 37 % 251) } + bytes; intact = false
        case .append(let secondRate, let tag):
            let args = ["-V","5",tag,"--resample",String(Double(secondRate) / 1000)]
            guard let second = try lame(rate: secondRate, count: Int(1.2 * Double(secondRate)), args: args) else {
                return .unavailable
            }
            bytes += second
            intact = false
        }
        try Data(bytes).write(to: tools.file("input.mp3"))
        let (ours, firstWidth) = try MatrixAudio.ours(bytes), width = max(channels, firstWidth)
        if intact {
            let demux = try MP3Demuxer(data: Data(bytes))
            if demux.xing != nil && demux.trimmedDurationSamples != Int64(samples) {
                throw IntegrationFailure("Trimmed duration \(demux.trimmedDurationSamples), input \(samples)")
            }
        }
        func discrepancy(_ a: [Double], _ b: [Double], exact: Bool) -> String? {
            let af = a.count / width, bf = b.count / width
            if af == 0 && bf == 0 { return nil }
            let spf = rate >= 32000 ? 1152 : 576
            let allowed = intact ? 3456 : 2 * spf + 1752
            guard af > 0 && bf > 0 && abs(af - bf) <= allowed && (!exact || af == bf) else {
                return "length \(af) vs \(bf)"
            }
            let segment = min(samples,bf)
            let lag = exact ? 0 : AudioDifference.bestLag(a,b,channels: width,
                                                         span: (intact ? 2 : 3) * 1152 + 600,
                                                         upto: intact ? .max : segment)
            guard let d = AudioDifference.measure(a,b,channels: width,lag: lag,
                                                  from: intact ? 0 : 4 * spf,
                                                  to: intact ? bf : segment - 5 * spf - 1500) else {
                return "No interior overlap"
            }
            return d.acceptable ? nil : "peak \(d.maximum), rms \(d.rms) LSB, lag \(lag)"
        }
        let m = try tools.decode("mpg123",channels: width,gapless: false).samples
        let mError = discrepancy(ours,m,exact: intact)
        if useFFmpeg {
            let f = try tools.decode("ffmpeg",channels: width,gapless: false).samples
            let fError = discrepancy(ours,f,exact: false)
            if let mError, let fError { throw IntegrationFailure("mpg123 \(mError), ffmpeg \(fError)") }
            if let error = mError ?? fError {
                guard discrepancy(m,f,exact: false) != nil else { throw IntegrationFailure(error) }
                print("\(label): external decoders disagree (\(error))")
                return .split
            }
        } else if let mError { throw IntegrationFailure(mError) }
        return .passed
    }
}

final class ForeignBlackBoxTests: XCTestCase {
    // upstream-test: tests/blackbox_matrix.rs::foreign_streams_decode_like_the_black_box_decoders
    func testForeignStreamsDecodeLikeTheBlackBoxDecoders() throws {
        let tools = try BlackBoxTools()
        defer { try? tools.cleanup() }
        let filter = ProcessInfo.processInfo.environment["OXIDEAV_MP3_MATRIX_ONLY"]
        let all = ForeignCase.matrix()
        XCTAssertEqual(all.count, 970)
        let cases = all.filter { filter == nil || $0.label.contains(filter!) }
        var passed = 0, split = 0, unavailable = 0
        for (index, cell) in cases.enumerated() {
            do {
                switch try cell.run(in: tools, index: index) {
                case .passed: passed += 1
                case .split: split += 1
                case .unavailable: unavailable += 1
                }
            }
            catch { XCTFail("\(cell.label): \(error)") }
        }
        XCTAssertGreaterThan(passed + split, 0, "No foreign streams were compared")
        print("Foreign black-box matrix \(cases.count) configurations: \(passed) agree, \(split) split, \(unavailable) unavailable.")
    }
}
#endif
