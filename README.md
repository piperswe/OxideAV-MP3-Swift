# OxideAV MP3 for Swift

A native Swift port of OxideAV MP3 v0.1.4. The `OxideAVMP3` library encodes and decodes MPEG-1, MPEG-2, and MPEG-2.5 Layer III. Its elementary-stream demuxer also reads MPEG Layers I and II. The dependency-free package requires Swift 6.1 or newer and builds on Linux and macOS 10.15.4 or newer. [Upstream source](https://github.com/OxideAV/oxideav-mp3/tree/9c8508ecef43080d155950c161bd7ab0dafff345)

Add this directory as a local Swift package and add the `OxideAVMP3` library product to the consuming target.

## Encode PCM

Feed interleaved, signed 16-bit samples at the configured sample rate. Each call starts at channel zero. Split stereo PCM between complete left/right pairs to preserve channel alignment. `finish()` schedules the bit reservoir across frames and returns the completed stream. Memory usage grows with stream length. Use `finish(to:)` to write a file.

```swift
import Foundation
import OxideAVMP3

func encode(stereo samples: [Int16]) throws -> Data {
    var settings = MP3Encoder.Settings(sampleRate: 44_100, bitrateKbps: 128, channelMode: .stereo)
    settings.infoFrameEnabled = true
    let encoder = try MP3Encoder(settings: settings)
    try encoder.pushSamples(samples)
    return Data(try encoder.finish())
}
```

`MP3Encoder.Settings` selects CBR or bounded VBR, stereo coding, block switching, CRC protection, and psychoacoustic quality presets. Enabling the information frame writes the delay and end padding used for gapless playback. The packet encoder obtained from `MP3Registry` releases packets at flush. Passing those packets to `MP3Muxer` writes stream counts and a seek table where space permits. The packet interface carries no encoder delay or end padding.

## Decode an elementary stream

```swift
import Foundation
import OxideAVMP3

func readAudio(from url: URL, consume: (MP3PCMFrame) throws -> Void) throws {
    let demuxer = try MP3Demuxer(contentsOf: url)
    let decoder = MP3Decoder()

    func drain() throws {
        while true {
            let event: MP3DecodeEvent
            do {
                event = try decoder.receiveFrame()
            } catch MP3DecoderError.needMore {
                return
            } catch MP3DecoderError.endOfStream {
                return
            }
            if case .audio(let frame) = event { try consume(frame) }
        }
    }

    while let packet = demuxer.nextPacket() {
        try decoder.sendPacket(packet)
        try drain()
    }
    decoder.flush()
    try drain()
}
```

Each `MP3PCMFrame` has one `[Int16]` plane per channel and carries its own format. A change in sampling frequency or channel layout produces a `.streamParameters` event before the first audio frame of the new format. The decoder emits the complete frame timeline. The demuxer exposes playable duration, encoder delay, and zero padding separately. For shorter recordings, `MP3Decoder.decode(data:)` and `decode(contentsOf:)` collect the frames into an array.

`MP3Demuxer.seek(to:)` accepts integer ticks in the initial sample rate or an `MP3Timestamp` with its own time base. It returns the timestamp of the frame reached. Call `decoder.reset()` after seeking to discard the prior segment’s codec state. Inspect a packet’s `isKeyframe` to see if its main data depends on a previous frame.

## Verification

Run `swift test` for the offline suite and `swift test -c release` for its optimized build. The verification guide covers the same-host Rust comparison, independently measured fixtures, optional external corpus, black-box codec tests, and the audit against every upstream test declaration. [Verification guide](Verification/README.md)

The port and bundled upstream fixtures retain the upstream MIT license. [License](LICENSE)
