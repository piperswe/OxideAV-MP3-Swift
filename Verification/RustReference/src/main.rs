// Reference driver for oxideav-mp3 v0.1.4. All codec work happens in that crate.
use oxideav_core::{
    AudioFrame, CodecId, CodecParameters, Decoder, Demuxer, Error, Frame, SampleFormat, StreamInfo,
    TimeBase,
};
use oxideav_mp3::{
    ChannelMode, Mp3Demuxer, Mp3Encoder, QualityPreset, codec_decoder::make_decoder,
};
use std::{
    env, fs,
    io::{Cursor, Write},
};

mod benchmark;

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

fn drain(dec: &mut dyn Decoder, pcm: &mut fs::File, trace: &mut fs::File) -> Result<()> {
    loop {
        match dec.receive_frame() {
            Ok(Frame::Audio(frame)) => {
                let samples = frame.data[0].len() / 2;
                let format = dec.output_params().unwrap();
                writeln!(
                    trace,
                    "audio {} {} {samples} {} {:?} {}",
                    format.sample_rate.unwrap(),
                    frame.data.len(),
                    frame.pts.unwrap_or(-1),
                    format.channel_layout.unwrap(),
                    dec.output_params_generation()
                )?;
                let mut interleaved = Vec::with_capacity(samples * frame.data.len() * 2);
                for i in 0..samples {
                    for channel in &frame.data {
                        interleaved.extend_from_slice(&channel[2 * i..2 * i + 2]);
                    }
                }
                pcm.write_all(&interleaved)?;
            }
            Ok(Frame::StreamParams(params)) => {
                writeln!(
                    trace,
                    "format {} {} {:?} {}",
                    params.sample_rate.unwrap(),
                    params.channels.unwrap(),
                    params.channel_layout.unwrap(),
                    dec.output_params_generation()
                )?;
            }
            Err(Error::NeedMore | Error::Eof) => return Ok(()),
            Ok(_) => return Err("unexpected frame type".into()),
            Err(error) => return Err(error.into()),
        }
    }
}

fn decode(input: &str, output: &str, log: &str) -> Result<()> {
    let mut demux = Mp3Demuxer::open(Box::new(Cursor::new(fs::read(input)?)))?;
    let mut pcm = fs::File::create(output)?;
    let mut trace = fs::File::create(log)?;
    writeln!(
        trace,
        "stream {} {} {} {} {} {} {} {}",
        demux.first_frame_offset(),
        demux.first_audio_frame_offset(),
        demux.audio_end_offset(),
        demux.audio_frame_count(),
        demux.framing_switch_count(),
        demux.trimmed_duration_samples().unwrap_or(-1),
        demux.encoder_delay_samples().map(i64::from).unwrap_or(-1),
        demux.zero_padding_samples().map(i64::from).unwrap_or(-1)
    )?;
    let mut dec = make_decoder(&CodecParameters::audio(CodecId::new("mp3")))?;
    loop {
        match demux.next_packet() {
            Ok(pkt) => {
                writeln!(
                    trace,
                    "packet {} {} {} {}",
                    pkt.data.len(),
                    pkt.pts.unwrap(),
                    pkt.duration.unwrap(),
                    u8::from(pkt.flags.keyframe)
                )?;
                dec.send_packet(&pkt)?;
                drain(dec.as_mut(), &mut pcm, &mut trace)?;
            }
            Err(Error::Eof) => break,
            Err(error) => return Err(error.into()),
        }
    }
    dec.flush()?;
    drain(dec.as_mut(), &mut pcm, &mut trace)
}

fn packet_mux(input: &str, output: &str, rate: u32, channels: u8, kbps: u32) -> Result<()> {
    if !matches!(channels, 1 | 2) {
        return Err("expected mono or stereo PCM".into());
    }
    let bytes = fs::read(input)?;
    let stride = 2 * usize::from(channels);
    if bytes.len() % stride != 0 {
        return Err("incomplete input PCM".into());
    }
    let mut params = CodecParameters::audio(CodecId::new("mp3"));
    params.sample_rate = Some(rate);
    params.channels = Some(u16::from(channels));
    params.bit_rate = Some(u64::from(kbps) * 1000);
    params.sample_format = Some(SampleFormat::S16);
    let mut encoder = oxideav_mp3::make_encoder(&params)?;
    let stream = StreamInfo {
        index: 0,
        time_base: TimeBase::new(1, i64::from(rate)),
        duration: None,
        start_time: Some(0),
        params: encoder.output_params().clone(),
    };
    let mut muxer = oxideav_mp3::muxer::open_muxer(Box::new(fs::File::create(output)?), &[stream])?;
    muxer.write_header()?;
    encoder.send_frame(&Frame::Audio(AudioFrame {
        samples: u32::try_from(bytes.len() / stride)?,
        pts: Some(0),
        data: vec![bytes],
    }))?;
    encoder.flush()?;
    loop {
        match encoder.receive_packet() {
            Ok(packet) => muxer.write_packet(&packet)?,
            Err(Error::Eof) => break,
            Err(error) => return Err(error.into()),
        }
    }
    muxer.write_trailer()?;
    Ok(())
}

fn encode(
    input: &str,
    output: &str,
    rate: u32,
    channels: u8,
    kbps: u32,
    setting: &str,
) -> Result<()> {
    if setting == "packet-mux" {
        return packet_mux(input, output, rate, channels, kbps);
    }
    let mode = if channels == 1 {
        ChannelMode::SingleChannel
    } else {
        ChannelMode::Stereo
    };
    // Documentation-corpus replacements carry the encoder's gapless metadata
    // so external decoders trim them directly from the file.
    let (setting, corpus) = match setting.strip_prefix("corpus-") {
        Some(mode @ ("mixed" | "intensity" | "short")) => (mode, true),
        _ => (setting, false),
    };
    let mut enc = match setting {
        "standard" => {
            Mp3Encoder::new_with_quality_preset(kbps, rate, mode, QualityPreset::Standard)?
        }
        "transparent" => {
            Mp3Encoder::new_with_quality_preset(kbps, rate, mode, QualityPreset::Transparent)?
        }
        "auto-ms" => Mp3Encoder::new_joint_stereo_auto(kbps, rate)?,
        "intensity" | "short-intensity" | "mixed-intensity" => {
            Mp3Encoder::new_joint_stereo_is(kbps, rate, 8)?
        }
        "adaptive-intensity" => Mp3Encoder::new_joint_stereo_auto_is_adaptive(kbps, rate, 8)?,
        "ms" => Mp3Encoder::new_joint_stereo_ms(kbps, rate)?,
        _ => Mp3Encoder::new(kbps, rate, mode)?,
    };
    match setting {
        "info" => enc.enable_info_frame(),
        "vbr" => {
            enc.enable_vbr(32, 128)?;
            enc.enable_info_frame();
        }
        "crc" => enc.with_protection_bit(true),
        "auto" => enc.enable_auto_block_type(4.0)?,
        "short" | "short-intensity" => enc.force_short_blocks_for_testing(true)?,
        "mixed" | "mixed-intensity" => enc.force_mixed_blocks_for_testing(true)?,
        "default" | "ms" | "standard" | "transparent" | "auto-ms" | "intensity"
        | "adaptive-intensity" => (),
        _ => return Err("unknown setting".into()),
    }
    if corpus {
        enc.enable_info_frame();
    }
    let bytes = fs::read(input)?;
    if bytes.len() % (2 * usize::from(channels)) != 0 {
        return Err("incomplete input PCM".into());
    }
    let pcm: Vec<_> = bytes
        .chunks_exact(2)
        .map(|s| i16::from_le_bytes([s[0], s[1]]))
        .collect();
    enc.push_samples(&pcm)?;
    let mut out = fs::File::create(output)?;
    enc.finish(&mut out)?;
    Ok(())
}

fn main() -> Result<()> {
    let args: Vec<_> = env::args().skip(1).collect();
    match args.as_slice() {
        [op, rest @ ..] if op == "benchmark" => benchmark::run(rest),
        [op, input, pcm, trace] if op == "decode" => decode(input, pcm, trace),
        [op, input, mp3, rate, channels, kbps, setting] if op == "encode" => encode(
            input,
            mp3,
            rate.parse()?,
            channels.parse()?,
            kbps.parse()?,
            setting,
        ),
        _ => {
            Err("usage: decode INPUT PCM TRACE | encode PCM MP3 RATE CHANNELS KBPS SETTING".into())
        }
    }
}
