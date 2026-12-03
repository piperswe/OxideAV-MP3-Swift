use super::{ChannelMode, CodecId, CodecParameters, Decoder, Demuxer, Error, Frame};
use super::{Mp3Demuxer, Mp3Encoder, Result, make_decoder};
use std::{fs, io::Cursor, sync::Arc, time::Instant};

fn drain(decoder: &mut dyn Decoder) -> Result<usize> {
    let mut samples = 0;
    loop {
        match decoder.receive_frame() {
            Ok(Frame::Audio(frame)) => {
                samples += frame.data.iter().map(|p| p.len() / 2).sum::<usize>()
            }
            Ok(Frame::StreamParams(_)) => {}
            Ok(_) => return Err("unexpected frame type".into()),
            Err(Error::NeedMore | Error::Eof) => return Ok(samples),
            Err(error) => return Err(error.into()),
        }
    }
}

fn decode(input: &Arc<[u8]>) -> Result<usize> {
    let mut demuxer = Mp3Demuxer::open(Box::new(Cursor::new(Arc::clone(input))))?;
    let mut decoder = make_decoder(&CodecParameters::audio(CodecId::new("mp3")))?;
    let mut samples = 0;
    loop {
        match demuxer.next_packet() {
            Ok(packet) => {
                decoder.send_packet(&packet)?;
                samples += drain(decoder.as_mut())?;
            }
            Err(Error::Eof) => break,
            Err(error) => return Err(error.into()),
        }
    }
    decoder.flush()?;
    Ok(samples + drain(decoder.as_mut())?)
}

fn measure(
    mut operation: impl FnMut() -> Result<usize>,
    iterations: usize,
    warmup: usize,
) -> Result<()> {
    for _ in 0..warmup {
        operation()?;
    }
    let start = Instant::now();
    let mut count = 0;
    for _ in 0..iterations {
        count += operation()?;
    }
    println!("{} {count}", start.elapsed().as_nanos());
    Ok(())
}

pub fn run(args: &[String]) -> Result<()> {
    let [mode, path, iterations, rate, channels, kbps, warmup] = args else {
        return Err("usage: benchmark MODE INPUT ITERATIONS RATE CHANNELS KBPS WARMUP".into());
    };
    let iterations = iterations.parse()?;
    let warmup = warmup.parse()?;
    let input = fs::read(path)?;
    match mode.as_str() {
        "decode" => {
            let input = Arc::from(input);
            measure(|| decode(&input), iterations, warmup)
        }
        "encode" => {
            let channels = channels.parse::<usize>()?;
            if !matches!(channels, 1 | 2) || input.len() % (2 * channels) != 0 {
                return Err("incomplete input PCM".into());
            }
            let rate = rate.parse()?;
            let kbps = kbps.parse()?;
            let mode = if channels == 1 {
                ChannelMode::SingleChannel
            } else {
                ChannelMode::Stereo
            };
            let pcm: Vec<_> = input
                .chunks_exact(2)
                .map(|s| i16::from_le_bytes([s[0], s[1]]))
                .collect();
            measure(
                || {
                    let mut encoder = Mp3Encoder::new(kbps, rate, mode)?;
                    encoder.push_samples(&pcm)?;
                    let mut output = Vec::new();
                    encoder.finish(&mut output)?;
                    Ok(output.len())
                },
                iterations,
                warmup,
            )
        }
        _ => Err("expected encode or decode".into()),
    }
}
