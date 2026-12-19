const std = @import("std");
const math = std.math;
const dsp = @import("dsp.zig");

const SAMPLE_RATE: f32 = 44100.0;
const SAMPLE_RATE_F64: f64 = 44100.0;
const TWO_PI: f32 = 2.0 * math.pi;
const MAX_VOICES: usize = 48;
const MAX_FILE_BYTES: usize = 16 * 1024 * 1024; // 16 MiB safety cap

pub const MidiEngine = enum(u8) {
    opl3_sb16 = 0, // Sound Blaster 16 / YMF262 OPL3 (4-Op 8-Waveform Stereo FM)
    opl2_adlib = 1, // AdLib Classic YM3812 (Vintage 2-Op Warm DOS FM)
    genesis_ym2612 = 2, // Sega Mega Drive / Genesis (YM2612 Gritty 4-Op FM + PSG)
    nes_8bit = 3, // NES / Game Boy (8-Bit Chiptune Demake: Pulse + 4-Bit Tri + LFSR)
    roland_mt32 = 4, // Roland MT-32 / D-50 (LA Synth: Attack Transient + Resonant Filter)
    sc55_hifi = 5, // Roland SC-55 Hi-Fi GM (Additive Wavetable + Stereo Reverb)
    external_sf = 6, // External FluidSynth / TiMidity++ (falls back to SC-55 if absent)

    pub const COUNT: usize = 7;

    pub fn fromInt(v: u8) MidiEngine {
        return @enumFromInt(v % COUNT);
    }

    pub fn next(self: MidiEngine) MidiEngine {
        return @enumFromInt((@intFromEnum(self) + 1) % COUNT);
    }

    pub fn prev(self: MidiEngine) MidiEngine {
        return @enumFromInt((@intFromEnum(self) + COUNT - 1) % COUNT);
    }

    pub fn name(self: MidiEngine) []const u8 {
        return switch (self) {
            .opl3_sb16 => "OPL3 (Sound Blaster 16)",
            .opl2_adlib => "OPL2 (AdLib Classic)",
            .genesis_ym2612 => "YM2612 (Sega Genesis)",
            .nes_8bit => "NES / GB (8-Bit Chip)",
            .roland_mt32 => "Roland MT-32 (LA Synth)",
            .sc55_hifi => "SC-55 (Hi-Fi + Reverb)",
            .external_sf => "External (TiMidity/SF2)",
        };
    }

    pub fn badge(self: MidiEngine) []const u8 {
        return switch (self) {
            .opl3_sb16 => "MIDI:OPL3",
            .opl2_adlib => "MIDI:OPL2",
            .genesis_ym2612 => "MIDI:YM2612",
            .nes_8bit => "MIDI:8BIT",
            .roland_mt32 => "MIDI:MT32",
            .sc55_hifi => "MIDI:SC55",
            .external_sf => "MIDI:SF2",
        };
    }
};

pub const MidiMeta = struct {
    duration_sec: f64 = 0.0,
    title: ?[]u8 = null,
    track_count: u16 = 0,
    bpm_initial: u16 = 120,
};

const RawEventKind = enum(u8) {
    tempo = 0,
    channel = 1,
};

const RawEvent = struct {
    tick: u64,
    order: u32,
    kind: RawEventKind,
    status: u8,
    d1: u8,
    d2: u8,
    tempo_us: u32,
};

pub const MidiEvent = struct {
    time_sec: f64,
    status: u8, // 0x80..0xEF for channel msg, 0xFF for tempo BPM update
    d1: u8,
    d2: u8,
    bpm: u16,
};

const ChannelState = struct {
    program: u8 = 0,
    volume: f32 = 100.0 / 127.0,
    expression: f32 = 1.0,
    pan: f32 = 0.0, // -1.0 (L) .. +1.0 (R)
    sustain: bool = false,
    pitch_bend_semi: f32 = 0.0,
    mod_depth: f32 = 0.0,

    // Tracker display telemetry
    last_note: u8 = 0,
    last_level: f32 = 0.0,
    note_age: u32 = 0,
};

const Patch = struct {
    mod_ratio: f32,
    mod_index: f32,
    mod_decay: f32, // how fast FM brightness decays (higher = more percussive/plucked)
    attack_s: f32,
    decay_s: f32,
    sustain: f32,
    release_s: f32,
    detune: f32, // dual-oscillator chorus warmth (0 = off)
    sub_mix: f32, // octave-below harmonic warmth
    drive: f32, // soft overdrive (guitars/rock organ)
    brass_swell: bool = false, // swell FM index during attack
    opl3_car_wf: u3 = 0, // YMF262 carrier waveform (0..7)
    opl3_mod_wf: u3 = 0, // YMF262 modulator waveform (0..7)
    feedback: f32 = 0.0, // FM operator self-feedback
    nes_duty: f32 = 0.25, // NES pulse duty cycle (0.125, 0.25, 0.5)
    mt32_cutoff: f32 = 0.35, // Roland LA low-pass filter brightness
};

const EnvStage = enum(u8) {
    off = 0,
    attack = 1,
    decay = 2,
    sustain = 3,
    release = 4,
};

const Voice = struct {
    active: bool = false,
    is_drum: bool = false,
    channel: u8 = 0,
    note: u8 = 0,
    program: u8 = 0,
    velocity: f32 = 0.0,
    sustain_held: bool = false,
    age: u64 = 0,

    // Oscillator, filter & envelope state
    phase: f32 = 0.0,
    phase2: f32 = 0.0,
    mod_phase: f32 = 0.0,
    mod2_phase: f32 = 0.0,
    sub_phase: f32 = 0.0,
    vibrato_phase: f32 = 0.0,
    note_time: f32 = 0.0,
    env: f32 = 0.0,
    mod_env: f32 = 1.0,
    fb_prev: f32 = 0.0,
    lp_state: f32 = 0.0,
    bp_state: f32 = 0.0,
    dac_hold_cnt: u8 = 0,
    dac_hold_val: f32 = 0.0,
    stage: EnvStage = .off,
    patch: Patch = PATCH_PIANO,

    // Drum-specific state
    drum_time: f32 = 0.0,
    drum_pitch: f32 = 100.0,
    drum_end_pitch: f32 = 45.0,
    drum_decay: f32 = 0.15,
    drum_noise_mix: f32 = 0.0,
    drum_metal_mix: f32 = 0.0,
    drum_hp_prev: f32 = 0.0,
};

// Carefully tuned General MIDI family timbres with OPL3/YM2612/NES/MT-32 parameters
const PATCH_PIANO = Patch{ .mod_ratio = 2.0, .mod_index = 2.1, .mod_decay = 4.5, .attack_s = 0.004, .decay_s = 0.65, .sustain = 0.18, .release_s = 0.28, .detune = 0.0018, .sub_mix = 0.12, .drive = 1.0, .opl3_car_wf = 0, .opl3_mod_wf = 1, .feedback = 0.25, .nes_duty = 0.125, .mt32_cutoff = 0.42 };
const PATCH_EPIANO = Patch{ .mod_ratio = 7.0, .mod_index = 1.4, .mod_decay = 7.5, .attack_s = 0.005, .decay_s = 0.90, .sustain = 0.25, .release_s = 0.35, .detune = 0.0030, .sub_mix = 0.08, .drive = 1.0, .opl3_car_wf = 0, .opl3_mod_wf = 4, .feedback = 0.15, .nes_duty = 0.25, .mt32_cutoff = 0.48 };
const PATCH_BELL = Patch{ .mod_ratio = 3.5, .mod_index = 2.8, .mod_decay = 3.8, .attack_s = 0.002, .decay_s = 0.75, .sustain = 0.05, .release_s = 0.45, .detune = 0.0015, .sub_mix = 0.0, .drive = 1.0, .opl3_car_wf = 0, .opl3_mod_wf = 5, .feedback = 0.20, .nes_duty = 0.125, .mt32_cutoff = 0.65 };
const PATCH_ORGAN = Patch{ .mod_ratio = 2.0, .mod_index = 1.6, .mod_decay = 0.2, .attack_s = 0.010, .decay_s = 0.10, .sustain = 0.88, .release_s = 0.10, .detune = 0.0025, .sub_mix = 0.35, .drive = 1.35, .opl3_car_wf = 4, .opl3_mod_wf = 1, .feedback = 0.35, .nes_duty = 0.50, .mt32_cutoff = 0.52 };
const PATCH_GUITAR_CLEAN = Patch{ .mod_ratio = 2.0, .mod_index = 2.4, .mod_decay = 6.5, .attack_s = 0.003, .decay_s = 0.55, .sustain = 0.15, .release_s = 0.22, .detune = 0.0012, .sub_mix = 0.05, .drive = 1.1, .opl3_car_wf = 1, .opl3_mod_wf = 2, .feedback = 0.30, .nes_duty = 0.125, .mt32_cutoff = 0.44 };
const PATCH_GUITAR_DIST = Patch{ .mod_ratio = 1.0, .mod_index = 3.2, .mod_decay = 1.5, .attack_s = 0.005, .decay_s = 0.35, .sustain = 0.72, .release_s = 0.18, .detune = 0.0040, .sub_mix = 0.20, .drive = 2.8, .opl3_car_wf = 6, .opl3_mod_wf = 2, .feedback = 0.72, .nes_duty = 0.25, .mt32_cutoff = 0.58 };
const PATCH_BASS_ACOUSTIC = Patch{ .mod_ratio = 1.0, .mod_index = 1.5, .mod_decay = 5.0, .attack_s = 0.004, .decay_s = 0.45, .sustain = 0.35, .release_s = 0.14, .detune = 0.0, .sub_mix = 0.28, .drive = 1.1, .opl3_car_wf = 0, .opl3_mod_wf = 1, .feedback = 0.35, .nes_duty = 0.50, .mt32_cutoff = 0.26 };
const PATCH_BASS_SYNTH = Patch{ .mod_ratio = 2.0, .mod_index = 3.0, .mod_decay = 6.0, .attack_s = 0.003, .decay_s = 0.28, .sustain = 0.58, .release_s = 0.12, .detune = 0.0020, .sub_mix = 0.30, .drive = 1.5, .opl3_car_wf = 7, .opl3_mod_wf = 2, .feedback = 0.65, .nes_duty = 0.25, .mt32_cutoff = 0.34 };
const PATCH_STRINGS = Patch{ .mod_ratio = 1.0, .mod_index = 1.4, .mod_decay = 0.3, .attack_s = 0.120, .decay_s = 0.35, .sustain = 0.82, .release_s = 0.45, .detune = 0.0055, .sub_mix = 0.15, .drive = 1.0, .opl3_car_wf = 1, .opl3_mod_wf = 0, .feedback = 0.22, .nes_duty = 0.50, .mt32_cutoff = 0.36 };
const PATCH_CHOIR = Patch{ .mod_ratio = 3.0, .mod_index = 0.9, .mod_decay = 0.4, .attack_s = 0.140, .decay_s = 0.30, .sustain = 0.80, .release_s = 0.48, .detune = 0.0060, .sub_mix = 0.10, .drive = 1.0, .opl3_car_wf = 0, .opl3_mod_wf = 4, .feedback = 0.12, .nes_duty = 0.50, .mt32_cutoff = 0.30 };
const PATCH_BRASS = Patch{ .mod_ratio = 1.0, .mod_index = 2.9, .mod_decay = 0.8, .attack_s = 0.045, .decay_s = 0.25, .sustain = 0.78, .release_s = 0.16, .detune = 0.0035, .sub_mix = 0.10, .drive = 1.3, .brass_swell = true, .opl3_car_wf = 1, .opl3_mod_wf = 2, .feedback = 0.58, .nes_duty = 0.25, .mt32_cutoff = 0.54 };
const PATCH_REED = Patch{ .mod_ratio = 3.0, .mod_index = 1.8, .mod_decay = 1.2, .attack_s = 0.025, .decay_s = 0.22, .sustain = 0.75, .release_s = 0.14, .detune = 0.0015, .sub_mix = 0.05, .drive = 1.15, .opl3_car_wf = 3, .opl3_mod_wf = 0, .feedback = 0.28, .nes_duty = 0.25, .mt32_cutoff = 0.40 };
const PATCH_PIPE = Patch{ .mod_ratio = 2.0, .mod_index = 0.7, .mod_decay = 2.5, .attack_s = 0.035, .decay_s = 0.18, .sustain = 0.78, .release_s = 0.18, .detune = 0.0012, .sub_mix = 0.0, .drive = 1.0, .opl3_car_wf = 0, .opl3_mod_wf = 0, .feedback = 0.08, .nes_duty = 0.50, .mt32_cutoff = 0.32 };
const PATCH_LEAD_SQ = Patch{ .mod_ratio = 2.0, .mod_index = 2.6, .mod_decay = 1.8, .attack_s = 0.006, .decay_s = 0.25, .sustain = 0.78, .release_s = 0.14, .detune = 0.0032, .sub_mix = 0.18, .drive = 1.4, .opl3_car_wf = 6, .opl3_mod_wf = 1, .feedback = 0.40, .nes_duty = 0.25, .mt32_cutoff = 0.56 };
const PATCH_LEAD_SAW = Patch{ .mod_ratio = 1.0, .mod_index = 3.1, .mod_decay = 1.1, .attack_s = 0.008, .decay_s = 0.28, .sustain = 0.80, .release_s = 0.16, .detune = 0.0048, .sub_mix = 0.15, .drive = 1.45, .opl3_car_wf = 7, .opl3_mod_wf = 2, .feedback = 0.52, .nes_duty = 0.125, .mt32_cutoff = 0.60 };
const PATCH_PAD = Patch{ .mod_ratio = 1.5, .mod_index = 1.2, .mod_decay = 0.4, .attack_s = 0.220, .decay_s = 0.50, .sustain = 0.76, .release_s = 0.65, .detune = 0.0068, .sub_mix = 0.22, .drive = 1.0, .opl3_car_wf = 5, .opl3_mod_wf = 0, .feedback = 0.15, .nes_duty = 0.50, .mt32_cutoff = 0.30 };
const PATCH_PLUCK = Patch{ .mod_ratio = 3.0, .mod_index = 2.7, .mod_decay = 8.0, .attack_s = 0.002, .decay_s = 0.38, .sustain = 0.08, .release_s = 0.20, .detune = 0.0010, .sub_mix = 0.05, .drive = 1.1, .opl3_car_wf = 2, .opl3_mod_wf = 3, .feedback = 0.30, .nes_duty = 0.125, .mt32_cutoff = 0.46 };

/// Authentic Yamaha YMF262 (OPL3) 8-waveform generator (0..3 = OPL2, 4..7 = OPL3 extensions)
inline fn oplWave(wf: u3, raw_phase: f32) f32 {
    const p = @mod(raw_phase, TWO_PI);
    const pn = if (p < 0.0) p + TWO_PI else p;
    return switch (wf) {
        0 => @sin(pn), // Sine
        1 => if (pn < math.pi) @sin(pn) else 0.0, // Half-Sine
        2 => @abs(@sin(pn)), // Abs-Sine
        3 => if (pn < math.pi * 0.5 or (pn >= math.pi and pn < math.pi * 1.5)) @abs(@sin(pn)) else 0.0, // Quarter-Sine
        4 => if (pn < math.pi) @sin(pn * 2.0) else 0.0, // Alternating Sine (OPL3)
        5 => if (pn < math.pi) @abs(@sin(pn * 2.0)) else 0.0, // Camel Sine (OPL3)
        6 => if (pn < math.pi) 0.85 else -0.85, // Square (OPL3)
        7 => blk: {
            // Derived logarithmic sawtooth (OPL3)
            const t = pn / TWO_PI;
            break :blk if (t < 0.5) (1.0 - t * 2.0) * 0.9 else -((t - 0.5) * 2.0) * 0.9;
        },
    };
}

/// Lightweight Schroeder Stereo Comb Reverb for SC-55 Hi-Fi & Roland MT-32 engines
const StereoReverb = struct {
    c1: [1117]f32 = @splat(0.0),
    c2: [1361]f32 = @splat(0.0),
    c3: [1559]f32 = @splat(0.0),
    c4: [1747]f32 = @splat(0.0),
    i1: usize = 0,
    i2: usize = 0,
    i3: usize = 0,
    i4: usize = 0,
    lp1: f32 = 0.0,
    lp2: f32 = 0.0,
    lp3: f32 = 0.0,
    lp4: f32 = 0.0,

    pub fn clear(self: *StereoReverb) void {
        @memset(&self.c1, 0.0);
        @memset(&self.c2, 0.0);
        @memset(&self.c3, 0.0);
        @memset(&self.c4, 0.0);
        self.lp1 = 0;
        self.lp2 = 0;
        self.lp3 = 0;
        self.lp4 = 0;
    }

    pub inline fn process(self: *StereoReverb, in_l: f32, in_r: f32, wet: f32) struct { l: f32, r: f32 } {
        const mono = (in_l + in_r) * 0.5;
        const fb: f32 = 0.62;
        const damp: f32 = 0.42;

        const d1 = self.c1[self.i1];
        self.lp1 = d1 * (1.0 - damp) + self.lp1 * damp;
        self.c1[self.i1] = mono + self.lp1 * fb;
        self.i1 = (self.i1 + 1) % self.c1.len;

        const d2 = self.c2[self.i2];
        self.lp2 = d2 * (1.0 - damp) + self.lp2 * damp;
        self.c2[self.i2] = mono + self.lp2 * fb;
        self.i2 = (self.i2 + 1) % self.c2.len;

        const d3 = self.c3[self.i3];
        self.lp3 = d3 * (1.0 - damp) + self.lp3 * damp;
        self.c3[self.i3] = mono + self.lp3 * fb;
        self.i3 = (self.i3 + 1) % self.c3.len;

        const d4 = self.c4[self.i4];
        self.lp4 = d4 * (1.0 - damp) + self.lp4 * damp;
        self.c4[self.i4] = mono + self.lp4 * fb;
        self.i4 = (self.i4 + 1) % self.c4.len;

        const wl = (d1 + d3 - d2 * 0.5) * 0.35 * wet;
        const wr = (d2 + d4 - d1 * 0.5) * 0.35 * wet;
        return .{ .l = in_l + wl, .r = in_r + wr };
    }
};

fn patchForProgram(prog: u8) Patch {
    return switch (prog) {
        0...3 => PATCH_PIANO,
        4...7 => PATCH_EPIANO,
        8...15 => PATCH_BELL,
        16...23 => PATCH_ORGAN,
        24...28 => PATCH_GUITAR_CLEAN,
        29...31 => PATCH_GUITAR_DIST,
        32...35 => PATCH_BASS_ACOUSTIC,
        36...39 => PATCH_BASS_SYNTH,
        40...51 => PATCH_STRINGS,
        52...55 => PATCH_CHOIR,
        56...63 => PATCH_BRASS,
        64...71 => PATCH_REED,
        72...79 => PATCH_PIPE,
        80 => PATCH_LEAD_SQ,
        81...87 => PATCH_LEAD_SAW,
        88...95 => PATCH_PAD,
        96...103 => PATCH_BELL,
        104...111 => PATCH_PLUCK,
        else => PATCH_PLUCK,
    };
}

fn midiNoteToFreq(note_f: f32) f32 {
    return 440.0 * math.pow(f32, 2.0, (note_f - 69.0) / 12.0);
}

fn readBeU16(data: []const u8, pos: usize) ?u16 {
    if (pos + 2 > data.len) return null;
    return std.mem.readInt(u16, data[pos..][0..2], .big);
}

fn readBeU32(data: []const u8, pos: usize) ?u32 {
    if (pos + 4 > data.len) return null;
    return std.mem.readInt(u32, data[pos..][0..4], .big);
}

fn readVlq(data: []const u8, pos: *usize) ?u32 {
    var val: u32 = 0;
    var count: usize = 0;
    while (pos.* < data.len and count < 4) : (count += 1) {
        const b = data[pos.*];
        pos.* += 1;
        val = (val << 7) | @as(u32, b & 0x7F);
        if ((b & 0x80) == 0) return val;
    }
    return if (count > 0) val else null;
}

/// Locates the `MThd` Standard MIDI File header (handles raw `.mid`/`.kar` and RIFF `.rmi` wrappers)
fn locateSmfSlice(raw: []const u8) ?[]const u8 {
    if (raw.len < 14) return null;
    if (std.mem.eql(u8, raw[0..4], "MThd")) return raw;

    // Handle RIFF RMID container (.rmi)
    if (std.mem.eql(u8, raw[0..4], "RIFF") and raw.len >= 20 and std.mem.eql(u8, raw[8..12], "RMID")) {
        var pos: usize = 12;
        while (pos + 8 <= raw.len) {
            const csize = std.mem.readInt(u32, raw[pos + 4 ..][0..4], .little);
            const data_start = pos + 8;
            const data_end = @min(raw.len, data_start + @as(usize, csize));
            if (std.mem.eql(u8, raw[pos .. pos + 4], "data") and data_end > data_start + 14) {
                if (std.mem.eql(u8, raw[data_start .. data_start + 4], "MThd")) {
                    return raw[data_start..data_end];
                }
            }
            const step = 8 + @as(usize, csize) + (@as(usize, csize) & 1);
            if (step == 0 or pos + step > raw.len) break;
            pos += step;
        }
    }

    // Fallback scan within first 512 bytes for embedded MThd
    const limit = @min(raw.len - 4, 512);
    if (std.mem.indexOf(u8, raw[0..limit], "MThd")) |idx| {
        return raw[idx..];
    }
    return null;
}

const ParsedMidi = struct {
    events: []MidiEvent,
    duration_sec: f64,
    title: ?[]u8,
    track_count: u16,
    bpm_initial: u16,
};

fn rawEventLessThan(_: void, a: RawEvent, b: RawEvent) bool {
    if (a.tick != b.tick) return a.tick < b.tick;
    // Always process tempo changes before channel messages at the exact same tick
    const ak = @intFromEnum(a.kind);
    const bk = @intFromEnum(b.kind);
    if (ak != bk) return ak < bk;
    return a.order < b.order;
}

fn parseSmfBytes(gpa: std.mem.Allocator, raw_bytes: []const u8) !ParsedMidi {
    const data = locateSmfSlice(raw_bytes) orelse return error.InvalidMidiHeader;
    if (data.len < 14) return error.InvalidMidiHeader;

    const hdr_len = readBeU32(data, 4) orelse return error.InvalidMidiHeader;
    if (hdr_len < 6 or 8 + hdr_len > data.len) return error.InvalidMidiHeader;

    const format = readBeU16(data, 8) orelse return error.InvalidMidiHeader;
    const num_tracks = readBeU16(data, 10) orelse return error.InvalidMidiHeader;
    const division = readBeU16(data, 12) orelse return error.InvalidMidiHeader;
    _ = format;

    const is_smpte = (division & 0x8000) != 0;
    const ppqn: f64 = if (!is_smpte) @floatFromInt(@max(@as(u16, 1), division)) else 480.0;
    const smpte_tps: f64 = if (is_smpte) blk: {
        const fps_i8: i8 = @bitCast(@as(u8, @truncate(division >> 8)));
        const fps_abs: f64 = @floatFromInt(@abs(fps_i8));
        const fps: f64 = if (fps_abs == 29.0) 29.97 else @max(1.0, fps_abs);
        const sub: f64 = @floatFromInt(@max(@as(u16, 1), division & 0xFF));
        break :blk fps * sub;
    } else 1.0;

    var raw_events: std.ArrayList(RawEvent) = .empty;
    defer raw_events.deinit(gpa);

    var found_title: ?[]u8 = null;
    errdefer if (found_title) |t| gpa.free(t);

    var pos: usize = 8 + @as(usize, hdr_len);
    var parsed_tracks: u16 = 0;
    var order_seq: u32 = 0;

    while (pos + 8 <= data.len and parsed_tracks < @max(@as(u16, 1), num_tracks) + 64) {
        const chunk_id = data[pos .. pos + 4];
        const chunk_len = readBeU32(data, pos + 4) orelse break;
        const chunk_start = pos + 8;
        const chunk_end = @min(data.len, chunk_start + @as(usize, chunk_len));
        pos = chunk_end;

        if (!std.mem.eql(u8, chunk_id, "MTrk")) continue;
        parsed_tracks += 1;

        var tpos: usize = chunk_start;
        var abs_tick: u64 = 0;
        var running_status: u8 = 0;

        while (tpos < chunk_end) {
            const delta = readVlq(data[0..chunk_end], &tpos) orelse break;
            abs_tick += delta;
            if (tpos >= chunk_end) break;

            var status = data[tpos];
            if ((status & 0x80) != 0) {
                tpos += 1;
                if (status < 0xF0) {
                    running_status = status;
                } else if (status == 0xF0 or status == 0xF7) {
                    running_status = 0;
                }
            } else {
                if (running_status < 0x80) break;
                status = running_status;
            }

            if (status == 0xFF) {
                // Meta event
                if (tpos >= chunk_end) break;
                const meta_type = data[tpos];
                tpos += 1;
                const mlen = readVlq(data[0..chunk_end], &tpos) orelse break;
                const mend = @min(chunk_end, tpos + @as(usize, mlen));
                const mdata = data[tpos..mend];
                tpos = mend;

                if (meta_type == 0x2F) {
                    // End of Track
                    break;
                } else if (meta_type == 0x51 and mdata.len >= 3) {
                    const us: u32 = (@as(u32, mdata[0]) << 16) | (@as(u32, mdata[1]) << 8) | @as(u32, mdata[2]);
                    if (us > 0) {
                        order_seq +%= 1;
                        try raw_events.append(gpa, .{
                            .tick = abs_tick,
                            .order = order_seq,
                            .kind = .tempo,
                            .status = 0xFF,
                            .d1 = 0,
                            .d2 = 0,
                            .tempo_us = us,
                        });
                    }
                } else if ((meta_type == 0x03 or meta_type == 0x01) and found_title == null and mdata.len >= 2 and mdata.len <= 96) {
                    // Capture first clean ASCII track title
                    const trimmed = std.mem.trim(u8, mdata, " \t\r\n\x00");
                    if (trimmed.len >= 2) {
                        var printable = true;
                        for (trimmed) |c| {
                            if (c < 0x20 or c > 0x7E) {
                                printable = false;
                                break;
                            }
                        }
                        if (printable) {
                            found_title = gpa.dupe(u8, trimmed) catch null;
                        }
                    }
                }
            } else if (status == 0xF0 or status == 0xF7) {
                // SysEx event
                const slen = readVlq(data[0..chunk_end], &tpos) orelse break;
                tpos = @min(chunk_end, tpos + @as(usize, slen));
            } else if (status >= 0xF1) {
                // System common / realtime bytes
                const skip_n: usize = switch (status) {
                    0xF1, 0xF3 => 1,
                    0xF2 => 2,
                    else => 0,
                };
                tpos = @min(chunk_end, tpos + skip_n);
            } else {
                // Standard MIDI channel message (0x80..0xEF)
                const msg_type = status & 0xF0;
                const d1: u8 = if (tpos < chunk_end) blk: {
                    const v = data[tpos];
                    tpos += 1;
                    break :blk v & 0x7F;
                } else break;

                const d2: u8 = if (msg_type == 0xC0 or msg_type == 0xD0) 0 else if (tpos < chunk_end) blk: {
                    const v = data[tpos];
                    tpos += 1;
                    break :blk v & 0x7F;
                } else break;

                order_seq +%= 1;
                try raw_events.append(gpa, .{
                    .tick = abs_tick,
                    .order = order_seq,
                    .kind = .channel,
                    .status = status,
                    .d1 = d1,
                    .d2 = d2,
                    .tempo_us = 0,
                });
            }
        }
    }

    if (raw_events.items.len == 0) {
        return error.EmptyMidiFile;
    }

    std.mem.sort(RawEvent, raw_events.items, {}, rawEventLessThan);

    var events: std.ArrayList(MidiEvent) = .empty;
    errdefer events.deinit(gpa);
    try events.ensureTotalCapacity(gpa, raw_events.items.len);

    var tempo_us: f64 = 500_000.0; // Default 120 BPM
    var cur_tick: u64 = 0;
    var cur_sec: f64 = 0.0;
    var initial_bpm: u16 = 120;
    var saw_initial_bpm = false;
    var last_note_sec: f64 = 0.0;

    for (raw_events.items) |ev| {
        if (ev.tick > cur_tick) {
            const dticks: f64 = @floatFromInt(ev.tick - cur_tick);
            if (is_smpte) {
                cur_sec += dticks / smpte_tps;
            } else {
                cur_sec += (dticks * (tempo_us / 1_000_000.0)) / ppqn;
            }
            cur_tick = ev.tick;
        }

        if (ev.kind == .tempo) {
            tempo_us = @floatFromInt(std.math.clamp(ev.tempo_us, 100_000, 3_000_000));
            const bpm_f = 60_000_000.0 / tempo_us;
            const bpm_u16: u16 = @intFromFloat(std.math.clamp(@round(bpm_f), 30.0, 300.0));
            if (!saw_initial_bpm and cur_sec < 0.1) {
                initial_bpm = bpm_u16;
                saw_initial_bpm = true;
            }
            try events.append(gpa, .{
                .time_sec = cur_sec,
                .status = 0xFF,
                .d1 = 0,
                .d2 = 0,
                .bpm = bpm_u16,
            });
        } else {
            const mtype = ev.status & 0xF0;
            if (mtype == 0x90 or mtype == 0x80) {
                last_note_sec = cur_sec;
            }
            try events.append(gpa, .{
                .time_sec = cur_sec,
                .status = ev.status,
                .d1 = ev.d1,
                .d2 = ev.d2,
                .bpm = 0,
            });
        }
    }

    const total_dur = @max(cur_sec, last_note_sec) + 1.4;

    return ParsedMidi{
        .events = try events.toOwnedSlice(gpa),
        .duration_sec = total_dur,
        .title = found_title,
        .track_count = parsed_tracks,
        .bpm_initial = initial_bpm,
    };
}

fn readWholeFile(gpa: std.mem.Allocator, io: std.Io, path: []const u8) ![]u8 {
    const file = try std.Io.Dir.cwd().openFile(io, path, .{});
    defer file.close(io);

    var buf: std.ArrayList(u8) = .empty;
    errdefer buf.deinit(gpa);

    var chunk: [8192]u8 = undefined;
    while (buf.items.len < MAX_FILE_BYTES) {
        var slices = [1][]u8{&chunk};
        const n = file.readStreaming(io, &slices) catch |err| switch (err) {
            error.EndOfStream => break,
            else => return err,
        };
        if (n == 0) break;
        try buf.appendSlice(gpa, chunk[0..n]);
    }
    return try buf.toOwnedSlice(gpa);
}

/// Fast native metadata probe for `.mid`/`.midi`/`.rmi`/`.kar` (no external tools needed!)
pub fn probeMidiInfo(gpa: std.mem.Allocator, io: std.Io, path: []const u8) MidiMeta {
    var meta = MidiMeta{};
    const raw = readWholeFile(gpa, io, path) catch return meta;
    defer gpa.free(raw);

    const parsed = parseSmfBytes(gpa, raw) catch return meta;
    gpa.free(parsed.events);

    meta.duration_sec = parsed.duration_sec;
    meta.title = parsed.title;
    meta.track_count = parsed.track_count;
    meta.bpm_initial = parsed.bpm_initial;
    return meta;
}

pub const MidiPlayer = struct {
    gpa: std.mem.Allocator,
    events: []MidiEvent,
    duration_sec: f64,
    event_idx: usize = 0,
    sample_pos: u64 = 0,
    voice_age_counter: u64 = 0,
    rng_state: u32 = 0x1234_5678,

    channels: [16]ChannelState = @splat(.{}),
    voices: [MAX_VOICES]Voice = @splat(.{}),
    engine: MidiEngine = .opl3_sb16,
    reverb: StereoReverb = .{},
    current_bpm: u16 = 120,
    tracker_row_accum: f64 = 0.0,
    tracker_row: u8 = 0,
    tracker_pat: u8 = 0,

    // Live AdTracker II visualization override
    snapshot: dsp.TrackerLiveOverride = .{},

    pub fn setEngine(self: *MidiPlayer, eng: MidiEngine) void {
        if (self.engine != eng) {
            self.engine = eng;
            self.reverb.clear();
        }
    }

    pub fn loadFile(gpa: std.mem.Allocator, io: std.Io, path: []const u8) !MidiPlayer {
        const raw = try readWholeFile(gpa, io, path);
        defer gpa.free(raw);
        return loadFromBytes(gpa, raw);
    }

    pub fn loadFromBytes(gpa: std.mem.Allocator, raw: []const u8) !MidiPlayer {
        const parsed = try parseSmfBytes(gpa, raw);
        if (parsed.title) |t| gpa.free(t);

        var player = MidiPlayer{
            .gpa = gpa,
            .events = parsed.events,
            .duration_sec = parsed.duration_sec,
            .current_bpm = parsed.bpm_initial,
        };
        player.initSnapshotNames();
        return player;
    }

    pub fn deinit(self: *MidiPlayer) void {
        self.gpa.free(self.events);
    }

    fn initSnapshotNames(self: *MidiPlayer) void {
        self.snapshot.valid = true;
        self.snapshot.bpm = self.current_bpm;
        self.snapshot.ch_names = .{ "M01", "M02", "M03", "M04", "M05", "M06", "M07", "DRM" };
    }

    pub fn currentSeconds(self: *const MidiPlayer) f64 {
        return @as(f64, @floatFromInt(self.sample_pos)) / SAMPLE_RATE_F64;
    }

    pub fn seekSeconds(self: *MidiPlayer, target_sec: f64) void {
        const clamped = std.math.clamp(target_sec, 0.0, self.duration_sec);
        self.channels = @splat(.{});
        self.voices = @splat(.{});
        self.reverb.clear();
        self.event_idx = 0;
        self.sample_pos = @intFromFloat(clamped * SAMPLE_RATE_F64);
        self.current_bpm = 120;

        // Fast-forward non-note state (programs, volumes, pans, pitch bends, tempo) strictly before target_sec
        while (self.event_idx < self.events.len and self.events[self.event_idx].time_sec < clamped) {
            const ev = self.events[self.event_idx];
            self.event_idx += 1;
            if (ev.status == 0xFF) {
                self.current_bpm = ev.bpm;
            } else {
                const mtype = ev.status & 0xF0;
                if (mtype != 0x90 and mtype != 0x80) {
                    self.dispatchChannelEvent(ev.status, ev.d1, ev.d2);
                }
            }
        }
        const beats = clamped * (@as(f64, @floatFromInt(self.current_bpm)) / 60.0);
        const rows_total: u64 = @intFromFloat(@max(0.0, beats * 4.0));
        self.tracker_row = @intCast(rows_total % 64);
        self.tracker_pat = @intCast((rows_total / 64) % 99);
        self.updateSnapshot();
    }

    inline fn nextNoise(self: *MidiPlayer) f32 {
        var x = self.rng_state;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        self.rng_state = x;
        return (@as(f32, @floatFromInt(x & 0xFFFF)) / 32768.0) - 1.0;
    }

    fn allocVoice(self: *MidiPlayer, ch: u8, note: u8) *Voice {
        // 1. Retrigger identical note on same channel if already sounding
        for (&self.voices) |*v| {
            if (v.active and v.channel == ch and v.note == note) {
                return v;
            }
        }
        // 2. Any completely inactive slot
        for (&self.voices) |*v| {
            if (!v.active) return v;
        }
        // 3. Steal quietest releasing voice, else oldest voice
        var best_idx: usize = 0;
        var best_score: f32 = 1e9;
        for (self.voices, 0..) |v, i| {
            const stage_bias: f32 = if (v.stage == .release) 0.0 else 10.0;
            const score = stage_bias + v.env * 2.0 + @as(f32, @floatFromInt(v.age & 0xFFFF)) * 0.00001;
            if (score < best_score) {
                best_score = score;
                best_idx = i;
            }
        }
        return &self.voices[best_idx];
    }

    fn triggerDrum(self: *MidiPlayer, v: *Voice, note: u8, vel: f32) void {
        v.* = Voice{
            .active = true,
            .is_drum = true,
            .channel = 9,
            .note = note,
            .velocity = vel,
            .age = self.voice_age_counter,
            .env = 1.0,
            .stage = .decay,
        };
        switch (note) {
            35, 36 => {
                // Bass Drum / Kick
                v.drum_pitch = if (note == 35) 130.0 else 155.0;
                v.drum_end_pitch = 42.0;
                v.drum_decay = 0.20;
                v.drum_noise_mix = 0.08;
            },
            37 => {
                // Side Stick / Rimshot
                v.drum_pitch = 420.0;
                v.drum_end_pitch = 260.0;
                v.drum_decay = 0.055;
                v.drum_noise_mix = 0.35;
            },
            38, 40 => {
                // Acoustic / Electric Snare
                v.drum_pitch = if (note == 38) 210.0 else 245.0;
                v.drum_end_pitch = 115.0;
                v.drum_decay = 0.16;
                v.drum_noise_mix = 0.68;
            },
            39 => {
                // Hand Clap
                v.drum_pitch = 850.0;
                v.drum_end_pitch = 700.0;
                v.drum_decay = 0.14;
                v.drum_noise_mix = 0.90;
                v.drum_metal_mix = 0.15;
            },
            42, 44 => {
                // Closed / Pedal Hi-Hat
                v.drum_pitch = 3400.0;
                v.drum_end_pitch = 3400.0;
                v.drum_decay = 0.055;
                v.drum_noise_mix = 0.72;
                v.drum_metal_mix = 0.55;
            },
            46 => {
                // Open Hi-Hat
                v.drum_pitch = 3400.0;
                v.drum_end_pitch = 3400.0;
                v.drum_decay = 0.30;
                v.drum_noise_mix = 0.75;
                v.drum_metal_mix = 0.55;
            },
            41, 43, 45, 47, 48, 50 => {
                // Low -> High Toms
                const base_f: f32 = switch (note) {
                    41 => 95.0,
                    43 => 115.0,
                    45 => 140.0,
                    47 => 165.0,
                    48 => 195.0,
                    else => 230.0,
                };
                v.drum_pitch = base_f * 1.45;
                v.drum_end_pitch = base_f * 0.75;
                v.drum_decay = 0.24;
                v.drum_noise_mix = 0.12;
            },
            49, 52, 55, 57 => {
                // Crash / Splash / China Cymbal
                v.drum_pitch = 2850.0;
                v.drum_end_pitch = 2600.0;
                v.drum_decay = if (note == 55) 0.35 else 0.72;
                v.drum_noise_mix = 0.75;
                v.drum_metal_mix = 0.70;
            },
            51, 53, 59 => {
                // Ride Cymbal / Ride Bell
                v.drum_pitch = if (note == 53) 1480.0 else 3200.0;
                v.drum_end_pitch = v.drum_pitch;
                v.drum_decay = 0.45;
                v.drum_noise_mix = if (note == 53) 0.25 else 0.55;
                v.drum_metal_mix = 0.80;
            },
            56 => {
                // Cowbell
                v.drum_pitch = 560.0;
                v.drum_end_pitch = 560.0;
                v.drum_decay = 0.16;
                v.drum_metal_mix = 0.90;
            },
            54, 69, 70 => {
                // Tambourine / Cabasa / Maracas
                v.drum_pitch = 4200.0;
                v.drum_end_pitch = 4200.0;
                v.drum_decay = 0.09;
                v.drum_noise_mix = 0.85;
                v.drum_metal_mix = 0.35;
            },
            60...68 => {
                // Bongos / Congas / Timbales / Agogo
                const f = 180.0 + @as(f32, @floatFromInt(note - 60)) * 38.0;
                v.drum_pitch = f * 1.3;
                v.drum_end_pitch = f * 0.85;
                v.drum_decay = 0.17;
                v.drum_noise_mix = 0.12;
            },
            75, 76, 77 => {
                // Claves / Woodblocks
                v.drum_pitch = if (note == 75) 1800.0 else if (note == 76) 980.0 else 720.0;
                v.drum_end_pitch = v.drum_pitch;
                v.drum_decay = 0.06;
                v.drum_metal_mix = 0.20;
            },
            80, 81 => {
                // Triangle
                v.drum_pitch = 2200.0;
                v.drum_end_pitch = 2200.0;
                v.drum_decay = if (note == 80) 0.10 else 0.50;
                v.drum_metal_mix = 0.85;
            },
            else => {
                // Generic percussion fallback
                v.drum_pitch = 260.0;
                v.drum_end_pitch = 140.0;
                v.drum_decay = 0.12;
                v.drum_noise_mix = 0.45;
            },
        }
    }

    fn noteOn(self: *MidiPlayer, ch: u8, note: u8, vel_u7: u8) void {
        if (vel_u7 == 0) {
            self.noteOff(ch, note);
            return;
        }
        self.voice_age_counter += 1;
        const vel = @as(f32, @floatFromInt(vel_u7)) / 127.0;
        const cs = &self.channels[ch];
        cs.last_note = note;
        cs.last_level = @max(cs.last_level, vel);
        cs.note_age = 0;

        const v = self.allocVoice(ch, note);
        if (ch == 9) {
            self.triggerDrum(v, note, vel);
            return;
        }

        v.* = Voice{
            .active = true,
            .is_drum = false,
            .channel = ch,
            .note = note,
            .program = cs.program,
            .velocity = vel,
            .sustain_held = false,
            .age = self.voice_age_counter,
            .env = 0.001,
            .mod_env = 1.0,
            .stage = .attack,
            .patch = patchForProgram(cs.program),
        };
    }

    fn noteOff(self: *MidiPlayer, ch: u8, note: u8) void {
        if (ch == 9) return; // Percussion naturally decays
        const sustain_on = self.channels[ch].sustain;
        for (&self.voices) |*v| {
            if (v.active and !v.is_drum and v.channel == ch and v.note == note and v.stage != .release) {
                if (sustain_on) {
                    v.sustain_held = true;
                } else {
                    v.stage = .release;
                }
            }
        }
    }

    fn releaseChannelNotes(self: *MidiPlayer, ch: u8, only_sustained: bool) void {
        for (&self.voices) |*v| {
            if (v.active and !v.is_drum and v.channel == ch) {
                if (!only_sustained or v.sustain_held) {
                    v.sustain_held = false;
                    v.stage = .release;
                }
            }
        }
    }

    fn dispatchChannelEvent(self: *MidiPlayer, status: u8, d1: u8, d2: u8) void {
        const mtype = status & 0xF0;
        const ch: u8 = status & 0x0F;
        switch (mtype) {
            0x80 => self.noteOff(ch, d1),
            0x90 => self.noteOn(ch, d1, d2),
            0xB0 => {
                // Control Change
                switch (d1) {
                    1 => self.channels[ch].mod_depth = @as(f32, @floatFromInt(d2)) / 127.0,
                    7 => self.channels[ch].volume = @as(f32, @floatFromInt(d2)) / 127.0,
                    10 => self.channels[ch].pan = (@as(f32, @floatFromInt(d2)) - 64.0) / 63.0,
                    11 => self.channels[ch].expression = @as(f32, @floatFromInt(d2)) / 127.0,
                    64 => {
                        const on = (d2 >= 64);
                        const was = self.channels[ch].sustain;
                        self.channels[ch].sustain = on;
                        if (was and !on) self.releaseChannelNotes(ch, true);
                    },
                    120, 123 => self.releaseChannelNotes(ch, false),
                    121 => {
                        // Reset All Controllers
                        self.channels[ch].volume = 100.0 / 127.0;
                        self.channels[ch].expression = 1.0;
                        self.channels[ch].pan = 0.0;
                        self.channels[ch].sustain = false;
                        self.channels[ch].pitch_bend_semi = 0.0;
                        self.channels[ch].mod_depth = 0.0;
                    },
                    else => {},
                }
            },
            0xC0 => self.channels[ch].program = d1,
            0xE0 => {
                // 14-bit Pitch Bend (-2 .. +2 semitones)
                const raw14: i32 = @as(i32, d1) | (@as(i32, d2) << 7);
                self.channels[ch].pitch_bend_semi = (@as(f32, @floatFromInt(raw14 - 8192)) / 8192.0) * 2.0;
            },
            else => {},
        }
    }

    fn renderDrumSample(self: *MidiPlayer, v: *Voice, eng: MidiEngine) f32 {
        const dt: f32 = 1.0 / SAMPLE_RATE;
        v.drum_time += dt;
        const env = @exp(-v.drum_time / @max(0.012, v.drum_decay * 0.45));
        v.env = env;
        if (env < 0.002) {
            v.active = false;
            return 0.0;
        }
        const sweep_t = @exp(-v.drum_time * 38.0);
        const freq = v.drum_end_pitch + (v.drum_pitch - v.drum_end_pitch) * sweep_t;
        v.phase += (TWO_PI * freq) * dt;
        if (v.phase > TWO_PI) v.phase -= TWO_PI;

        switch (eng) {
            .nes_8bit => {
                // Authentic 2A03 NES Triangle kick/tom + stepped 15-bit LFSR noise snare/hat
                var sig: f32 = 0.0;
                if (v.drum_noise_mix < 0.5) {
                    const t = v.phase / TWO_PI;
                    const tri = 1.0 - 4.0 * @abs(t - 0.5);
                    sig += (@floor(tri * 8.0) / 8.0) * (1.0 - v.drum_noise_mix * 0.6);
                }
                if (v.drum_noise_mix > 0.05 or v.drum_metal_mix > 0.1) {
                    const hold_div: u8 = if (v.drum_pitch > 2000.0) 3 else 7;
                    if (v.dac_hold_cnt == 0) {
                        v.dac_hold_val = if (self.nextNoise() >= 0.0) 0.75 else -0.75;
                        v.dac_hold_cnt = hold_div;
                    } else {
                        v.dac_hold_cnt -= 1;
                    }
                    sig += v.dac_hold_val * @max(v.drum_noise_mix, v.drum_metal_mix * 0.7);
                }
                return sig * env * v.velocity * 0.85;
            },
            .genesis_ym2612 => {
                // Punchy 8-bit 11kHz DAC sample-and-hold Mega Drive drums!
                if (v.dac_hold_cnt == 0) {
                    var s = @sin(v.phase) * (1.0 - v.drum_noise_mix * 0.65);
                    if (v.drum_noise_mix > 0.01) {
                        const n = self.nextNoise();
                        const hp = n - v.drum_hp_prev * 0.55;
                        v.drum_hp_prev = n;
                        s += hp * v.drum_noise_mix * 0.9;
                    }
                    // 7-bit Sega DAC crunch
                    v.dac_hold_val = @round(std.math.clamp(s * env, -1.0, 1.0) * 32.0) / 32.0;
                    v.dac_hold_cnt = 3; // ~11 kHz DAC rate
                } else {
                    v.dac_hold_cnt -= 1;
                }
                return v.dac_hold_val * v.velocity * 0.95;
            },
            else => {
                // OPL3 / OPL2 / MT-32 / SC-55 crisp stereo percussion
                var sig: f32 = @sin(v.phase) * (1.0 - v.drum_noise_mix * 0.7);
                if (v.drum_metal_mix > 0.01) {
                    v.mod_phase += (TWO_PI * freq * 1.471) * dt;
                    if (v.mod_phase > TWO_PI) v.mod_phase -= TWO_PI;
                    const metal = if (eng == .opl3_sb16)
                        oplWave(5, v.phase + 2.6 * oplWave(2, v.mod_phase))
                    else
                        @sin(v.phase + 2.4 * @sin(v.mod_phase));
                    sig += metal * v.drum_metal_mix * 0.68;
                }
                if (v.drum_noise_mix > 0.01) {
                    const n = self.nextNoise();
                    const hp = n - v.drum_hp_prev * 0.68;
                    v.drum_hp_prev = n;
                    sig += hp * v.drum_noise_mix * 0.85;
                }
                return sig * env * v.velocity * 0.85;
            },
        }
    }

    fn renderVoiceSample(self: *MidiPlayer, v: *Voice) f32 {
        const dt: f32 = 1.0 / SAMPLE_RATE;
        const eng = if (self.engine == .external_sf) MidiEngine.sc55_hifi else self.engine;

        if (v.is_drum) {
            return self.renderDrumSample(v, eng);
        }

        // Melodic voice ADSR envelope
        const p = v.patch;
        v.note_time += dt;
        switch (v.stage) {
            .off => {
                v.active = false;
                return 0.0;
            },
            .attack => {
                v.env += dt / @max(0.002, p.attack_s);
                if (v.env >= 1.0) {
                    v.env = 1.0;
                    v.stage = .decay;
                }
            },
            .decay => {
                const rate = (1.0 - p.sustain) / @max(0.02, p.decay_s);
                v.env -= rate * dt;
                if (v.env <= p.sustain) {
                    v.env = p.sustain;
                    v.stage = if (p.sustain <= 0.01) .release else .sustain;
                }
            },
            .sustain => {
                if (p.sustain < 0.6) {
                    v.env *= (1.0 - 0.15 * dt);
                    if (v.env < 0.003) {
                        v.active = false;
                        return 0.0;
                    }
                }
            },
            .release => {
                v.env -= dt / @max(0.02, p.release_s);
                if (v.env <= 0.002) {
                    v.env = 0.0;
                    v.active = false;
                    return 0.0;
                }
            },
        }

        v.mod_env *= (1.0 - @min(0.99, p.mod_decay * dt));
        const eff_mod_idx = if (p.brass_swell)
            p.mod_index * (0.25 + 0.75 * v.env)
        else
            p.mod_index * (0.18 + 0.82 * v.mod_env) * (0.45 + 0.55 * v.velocity);

        const cs = &self.channels[v.channel];
        var note_f = @as(f32, @floatFromInt(v.note)) + cs.pitch_bend_semi;
        if (cs.mod_depth > 0.02) {
            v.vibrato_phase += (TWO_PI * 5.6) * dt;
            if (v.vibrato_phase > TWO_PI) v.vibrato_phase -= TWO_PI;
            note_f += @sin(v.vibrato_phase) * cs.mod_depth * 0.35;
        }

        const freq = midiNoteToFreq(note_f);
        const dp = (TWO_PI * freq) * dt;
        v.phase += dp;
        if (v.phase > TWO_PI) v.phase -= TWO_PI;

        v.mod_phase += dp * p.mod_ratio;
        if (v.mod_phase > TWO_PI) v.mod_phase -= TWO_PI;

        var sig: f32 = 0.0;

        switch (eng) {
            .opl3_sb16 => {
                // Sound Blaster 16 / Yamaha YMF262 OPL3: 8-waveform 4-Op paired FM + feedback
                const fb = v.fb_prev * p.feedback * 1.15;
                const mod1 = oplWave(p.opl3_mod_wf, v.mod_phase + fb) * eff_mod_idx;
                const car1 = oplWave(p.opl3_car_wf, v.phase + mod1);
                v.fb_prev = car1;

                // 2nd OPL3 operator pair (4-op stereo richness / warmth)
                v.phase2 += dp * (1.0 + @max(0.0022, p.detune));
                if (v.phase2 > TWO_PI) v.phase2 -= TWO_PI;
                v.mod2_phase += dp * (p.mod_ratio * 2.0);
                if (v.mod2_phase > TWO_PI) v.mod2_phase -= TWO_PI;
                const mod2 = oplWave(p.opl3_mod_wf & 3, v.mod2_phase) * (eff_mod_idx * 0.45);
                const car2 = oplWave(0, v.phase2 + mod2);

                sig = car1 * 0.64 + car2 * 0.42;
                if (p.sub_mix > 0.0) {
                    v.sub_phase += dp * 0.5;
                    if (v.sub_phase > TWO_PI) v.sub_phase -= TWO_PI;
                    sig += oplWave(0, v.sub_phase) * p.sub_mix;
                }
            },
            .opl2_adlib => {
                // Classic AdLib YM3812: strictly 2-op + 4 classic OPL2 waveforms + operator feedback
                const fb = v.fb_prev * p.feedback * 1.4;
                const mod = oplWave(p.opl3_mod_wf & 3, v.mod_phase + fb) * (eff_mod_idx * 1.1);
                const car = oplWave(p.opl3_car_wf & 3, v.phase + mod);
                v.fb_prev = car;
                // Gentle 10-bit AdLib DAC warmth
                sig = @round(car * 256.0) / 256.0;
            },
            .genesis_ym2612 => {
                // Sega Mega Drive / Genesis YM2612 4-Op Cascade FM + 9-bit DAC ladder crunch + PSG
                v.mod2_phase += dp * (p.mod_ratio * 3.0);
                if (v.mod2_phase > TWO_PI) v.mod2_phase -= TWO_PI;
                const op1 = @sin(v.mod2_phase + v.fb_prev * (0.4 + p.feedback * 1.6)) * (eff_mod_idx * 0.85);
                const op2 = @sin(v.mod_phase + op1) * (eff_mod_idx * 1.25);
                const car = @sin(v.phase + op2);
                v.fb_prev = car;

                // Blend punchy SN76489 PSG square on lead/pipe/chiptune programs
                var raw_s = car;
                if (v.program >= 72 and v.program <= 87) {
                    const psg_sq: f32 = if (v.phase < math.pi) 0.45 else -0.45;
                    raw_s = car * 0.65 + psg_sq * 0.35;
                }
                if (p.sub_mix > 0.0) {
                    v.sub_phase += dp * 0.5;
                    if (v.sub_phase > TWO_PI) v.sub_phase -= TWO_PI;
                    raw_s += @sin(v.sub_phase) * p.sub_mix * 0.85;
                }
                // Authentic YM2612 9-bit DAC crossover quantization
                sig = @round(raw_s * 96.0) / 96.0;
            },
            .nes_8bit => {
                // NES 2A03 / Game Boy DMG-01 8-bit Chiptune Demake!
                const t = v.phase / TWO_PI;
                const is_bass = (v.program >= 32 and v.program <= 39) or v.note < 48;
                if (is_bass) {
                    // Genuine 4-bit 16-step NES Triangle Wave
                    const tri = 1.0 - 4.0 * @abs(t - 0.5);
                    sig = (@floor(tri * 8.0) / 8.0) * 1.15;
                } else {
                    // Authentic NES Pulse Wave (12.5%, 25%, or 50% duty cycle)
                    var duty = p.nes_duty;
                    // Subtle Game Boy duty shimmer on strings/pads
                    if (p.detune > 0.004 and v.mod_env < 0.7) duty = 0.25;
                    sig = if (t < duty) 0.78 else -0.78;
                }
            },
            .roland_mt32 => {
                // Roland MT-32 / D-50 Linear Arithmetic: PCM-like Attack Transient + Resonant Analog Filter
                const t = v.phase / TWO_PI;
                v.phase2 += dp * (1.0 + @max(0.0038, p.detune * 1.3));
                if (v.phase2 > TWO_PI) v.phase2 -= TWO_PI;
                const t2 = v.phase2 / TWO_PI;

                // Dual detuned analog sawtooth / pulse core
                const saw1 = 2.0 * t - 1.0;
                const saw2 = 2.0 * t2 - 1.0;
                const core = (saw1 + saw2) * 0.42;

                // Resonant 2-pole State-Variable Low-Pass Filter with envelope sweep
                const cutoff_norm = std.math.clamp(p.mt32_cutoff * (0.35 + 1.15 * v.mod_env) * (0.6 + 0.4 * v.velocity), 0.04, 0.85);
                const f_coeff = @min(0.85, 2.0 * @sin(math.pi * cutoff_norm * 0.35));
                const q_damp: f32 = 0.55;
                const hp = core - v.lp_state - q_damp * v.bp_state;
                v.bp_state = std.math.clamp(v.bp_state + f_coeff * hp, -2.5, 2.5);
                v.lp_state = std.math.clamp(v.lp_state + f_coeff * v.bp_state, -2.5, 2.5);

                // LA "PCM Attack Transient" burst during first ~35ms (hammer / pick / chiff / bell)
                const atk_env = @exp(-v.note_time * 42.0);
                const transient = if (atk_env > 0.02)
                    (@sin(v.phase * p.mod_ratio + 2.2 * @sin(v.mod_phase)) * 0.55 + self.nextNoise() * 0.14) * atk_env * v.velocity
                else
                    0.0;

                sig = v.lp_state * 0.85 + transient * 0.55;
            },
            .sc55_hifi, .external_sf => {
                // Roland SC-55 Hi-Fi GM: Band-limited Additive Wavetable + Warm Filter + Attack Articulation
                const h1 = @sin(v.phase);
                const h2 = @sin(v.phase * 2.0);
                const h3 = @sin(v.phase * 3.0);
                const h4 = @sin(v.phase * 4.0);
                const bright = 0.25 + 0.75 * v.mod_env;

                const wave: f32 = switch (v.program) {
                    0...7 => h1 * 0.62 + h2 * 0.32 * bright + h3 * 0.18 * bright + h4 * 0.09 * bright, // Piano / Rhodes
                    16...23 => h1 * 0.50 + h2 * 0.38 + h3 * 0.26 + h4 * 0.18, // Organ drawbars
                    32...39 => h1 * 0.78 + h2 * 0.32 * bright + h3 * 0.12 * bright, // Warm Acoustic/Finger Bass
                    40...55 => blk: {
                        // Lush chorus strings/choir
                        v.phase2 += dp * 1.0052;
                        if (v.phase2 > TWO_PI) v.phase2 -= TWO_PI;
                        const s1 = h1 * 0.55 + h2 * 0.28 + h3 * 0.16;
                        const s2 = @sin(v.phase2) * 0.55 + @sin(v.phase2 * 2.0) * 0.25;
                        break :blk (s1 + s2) * 0.65;
                    },
                    56...71 => h1 * 0.52 + h2 * 0.38 * v.env + h3 * 0.28 * v.env + h4 * 0.16 * v.env, // Brass / Sax
                    72...79 => h1 * 0.82 + h2 * 0.15 + h3 * 0.06, // Smooth Flute / Pipe
                    else => blk: {
                        const fm = @sin(v.mod_phase) * (eff_mod_idx * 0.65);
                        break :blk @sin(v.phase + fm) * 0.75 + h2 * 0.22 * bright;
                    },
                };

                // Gentle warm 1-pole lowpass smoothing so highs stay silky
                const lp_a = std.math.clamp(0.18 + p.mt32_cutoff * 0.75 * bright, 0.12, 0.92);
                v.lp_state += (wave - v.lp_state) * lp_a;

                // Subtle acoustic hammer/pluck articulation
                const atk = @exp(-v.note_time * 55.0);
                const click = if (atk > 0.02 and p.attack_s < 0.02) @sin(v.phase * 3.0) * atk * 0.22 else 0.0;
                sig = v.lp_state + click;
            },
        }

        if (p.drive > 1.05 and eng != .nes_8bit) {
            const driven = sig * p.drive;
            sig = driven / (1.0 + @abs(driven) * 0.65);
        }

        return sig * v.env * v.velocity * 0.58;
    }

    fn updateSnapshot(self: *MidiPlayer) void {
        self.snapshot.valid = true;
        self.snapshot.bpm = self.current_bpm;
        self.snapshot.pattern = self.tracker_pat;
        self.snapshot.row = self.tracker_row;

        // Pick top 7 active melodic channels + channel 10 (index 9) in slot 7
        var ch_amp: [16]f32 = @splat(0.0);
        for (self.voices) |v| {
            if (!v.active) continue;
            const c = v.channel;
            const a = v.env * v.velocity;
            if (a > ch_amp[c]) ch_amp[c] = a;
        }

        // Decay channel telemetry smoothly
        for (0..16) |c| {
            const cur = ch_amp[c];
            if (cur > self.channels[c].last_level) {
                self.channels[c].last_level = cur;
            } else {
                self.channels[c].last_level *= 0.86;
            }
        }

        const melodic_slots = [7]u8{ 0, 1, 2, 3, 4, 5, 6 };
        // Prefer channels 0..6, or substitute active higher channels 7..15 (excluding 9) into quiet slots
        var chosen: [7]u8 = melodic_slots;
        for (7..16) |hi| {
            if (hi == 9) continue;
            if (self.channels[hi].last_level > 0.08) {
                var min_slot: usize = 0;
                var min_lvl: f32 = 999.0;
                for (0..7) |s| {
                    const l = self.channels[chosen[s]].last_level;
                    if (l < min_lvl) {
                        min_lvl = l;
                        min_slot = s;
                    }
                }
                if (self.channels[hi].last_level > min_lvl + 0.05) {
                    chosen[min_slot] = @intCast(hi);
                }
            }
        }

        const ch_labels = [16][]const u8{
            "M01", "M02", "M03", "M04", "M05", "M06", "M07", "M08",
            "M09", "DRM", "M11", "M12", "M13", "M14", "M15", "M16",
        };

        for (0..7) |s| {
            const c = chosen[s];
            const cs = &self.channels[c];
            self.snapshot.ch_names[s] = ch_labels[c];
            self.snapshot.ch_inst[s] = cs.program + 1;
            self.snapshot.ch_level[s] = std.math.clamp(cs.last_level * 1.15, 0.0, 1.0);
            self.snapshot.ch_notes[s] = if (cs.last_level > 0.05 and cs.last_note > 0)
                midiNoteToStr(cs.last_note)
            else
                .{ '-', '-', '-' };
        }

        // Slot 7: Dedicated GM Percussion (Channel 10)
        const drm = &self.channels[9];
        self.snapshot.ch_names[7] = "DRM";
        self.snapshot.ch_inst[7] = 10;
        self.snapshot.ch_level[7] = std.math.clamp(drm.last_level * 1.25, 0.0, 1.0);
        self.snapshot.ch_notes[7] = if (drm.last_level > 0.06)
            drumNoteTag(drm.last_note)
        else
            .{ '-', '-', '-' };
    }

    /// Renders stereo f32 frames. Returns `false` once the MIDI song + release tail finishes.
    pub fn renderStereo(self: *MidiPlayer, out_l: []f32, out_r: []f32) bool {
        const n = @min(out_l.len, out_r.len);
        const dt_sec: f64 = 1.0 / SAMPLE_RATE_F64;

        for (0..n) |i| {
            const now_sec = @as(f64, @floatFromInt(self.sample_pos)) * dt_sec;

            // Fire all due MIDI events at this sample timestamp
            while (self.event_idx < self.events.len and self.events[self.event_idx].time_sec <= now_sec) {
                const ev = self.events[self.event_idx];
                self.event_idx += 1;
                if (ev.status == 0xFF) {
                    self.current_bpm = ev.bpm;
                } else {
                    self.dispatchChannelEvent(ev.status, ev.d1, ev.d2);
                }
            }

            var mix_l: f32 = 0.0;
            var mix_r: f32 = 0.0;

            const pan_width: f32 = switch (self.engine) {
                .opl2_adlib => 0.14, // Vintage AdLib near-mono center
                .nes_8bit => 0.18, // Retro Game Boy / Famicom tight stereo
                .opl3_sb16 => 0.36, // Classic Sound Blaster 16 wide stereo
                .genesis_ym2612 => 0.34,
                .roland_mt32, .sc55_hifi, .external_sf => 0.38,
            };

            for (&self.voices) |*v| {
                if (!v.active) continue;
                const s = self.renderVoiceSample(v);
                if (s == 0.0) continue;
                const cs = &self.channels[v.channel];
                const ch_gain = cs.volume * cs.expression;
                const pan = std.math.clamp(cs.pan, -1.0, 1.0);
                const gain_l = ch_gain * (0.72 - pan_width * pan);
                const gain_r = ch_gain * (0.72 + pan_width * pan);
                mix_l += s * gain_l;
                mix_r += s * gain_r;
            }

            // Gentle master gain + optional concert-hall Stereo Reverb for SC-55 / MT-32
            var ml = mix_l * 0.42;
            var mr = mix_r * 0.42;
            const reverb_wet: f32 = switch (self.engine) {
                .sc55_hifi, .external_sf => 0.32,
                .roland_mt32 => 0.22,
                .opl3_sb16 => 0.08,
                else => 0.0,
            };
            if (reverb_wet > 0.0) {
                const rv = self.reverb.process(ml, mr, reverb_wet);
                ml = rv.l;
                mr = rv.r;
            }
            out_l[i] = ml / (1.0 + @abs(ml) * 0.35);
            out_r[i] = mr / (1.0 + @abs(mr) * 0.35);

            self.sample_pos += 1;
        }

        // Advance tracker row counter at 16th-note grid
        const rows_per_sec = (@as(f64, @floatFromInt(self.current_bpm)) / 60.0) * 4.0;
        self.tracker_row_accum += (@as(f64, @floatFromInt(n)) * dt_sec) * rows_per_sec;
        while (self.tracker_row_accum >= 1.0) {
            self.tracker_row_accum -= 1.0;
            self.tracker_row = (self.tracker_row + 1) % 64;
            if (self.tracker_row == 0) {
                self.tracker_pat = (self.tracker_pat + 1) % 99;
            }
        }
        self.updateSnapshot();

        return self.currentSeconds() < self.duration_sec;
    }
};

const NOTE_NAMES = [12][2]u8{
    .{ 'C', '-' }, .{ 'C', '#' }, .{ 'D', '-' }, .{ 'D', '#' },
    .{ 'E', '-' }, .{ 'F', '-' }, .{ 'F', '#' }, .{ 'G', '-' },
    .{ 'G', '#' }, .{ 'A', '-' }, .{ 'A', '#' }, .{ 'B', '-' },
};

fn midiNoteToStr(note: u8) [3]u8 {
    if (note < 12 or note > 119) return .{ '-', '-', '-' };
    const ni: usize = note % 12;
    const oct: u8 = @intCast(std.math.clamp(@as(i32, note / 12) - 1, 0, 9));
    return .{ NOTE_NAMES[ni][0], NOTE_NAMES[ni][1], '0' + oct };
}

fn drumNoteTag(note: u8) [3]u8 {
    return switch (note) {
        35, 36 => .{ 'K', 'C', 'K' },
        38, 40 => .{ 'S', 'N', 'R' },
        39 => .{ 'C', 'L', 'P' },
        42, 44 => .{ 'H', 'H', 'C' },
        46 => .{ 'H', 'H', 'O' },
        49, 52, 55, 57 => .{ 'C', 'R', 'S' },
        51, 53, 59 => .{ 'R', 'I', 'D' },
        41, 43, 45, 47, 48, 50 => .{ 'T', 'O', 'M' },
        56 => .{ 'C', 'O', 'W' },
        else => .{ 'P', 'R', 'C' },
    };
}

// ============================================================================
// Unit Tests: Standard MIDI File Parser & FM Synthesizer
// ============================================================================
test "MIDI SMF parser + FM synth renders stereo audio and supports seek" {
    const gpa = std.testing.allocator;

    // Minimal valid Type 0 SMF: 480 PPQN, 120 BPM (500000 us), Track Name "Test MIDI",
    // Piano C4+E4+G4 chord + Kick drum on Ch10 + Note Off at 960 ticks (1.0s)
    const smf = [_]u8{
        // MThd header (length 6, format 0, 1 track, 480 ppqn = 0x01E0)
        'M', 'T', 'h', 'd', 0x00, 0x00, 0x00, 0x06, 0x00, 0x00, 0x00, 0x01, 0x01, 0xE0,
        // MTrk header (length 46 bytes = 0x2E)
        'M', 'T', 'r', 'k', 0x00, 0x00, 0x00, 0x2E,
        // Delta 0: Meta Track Name "Test MIDI" (9 bytes)
        0x00, 0xFF, 0x03, 0x09, 'T', 'e', 's', 't', ' ', 'M', 'I', 'D', 'I',
        // Delta 0: Meta Set Tempo 500000 us (0x07A120 = 120 BPM)
        0x00, 0xFF, 0x51, 0x03, 0x07, 0xA1, 0x20,
        // Delta 0: Program Change Ch0 -> Grand Piano (0)
        0x00, 0xC0, 0x00,
        // Delta 0: Note On Ch0 C4 (60) vel 110
        0x00, 0x90, 60, 110,
        // Delta 0: Running status Note On Ch0 E4 (64) vel 100
        0x00, 64, 100,
        // Delta 0: Note On Ch10 (9) Kick (36) vel 120
        0x00, 0x99, 36, 120,
        // Delta 960 (VLQ: 0x87 0x40 = 1.0s at 120 BPM): Note Off C4 & E4
        0x87, 0x40, 0x80, 60, 0,
        0x00, 64, 0,
        // Delta 0: End of Track
        0x00, 0xFF, 0x2F, 0x00,
    };

    const parsed = try parseSmfBytes(gpa, &smf);
    defer {
        gpa.free(parsed.events);
        if (parsed.title) |t| gpa.free(t);
    }

    try std.testing.expectEqual(@as(u16, 120), parsed.bpm_initial);
    try std.testing.expect(parsed.title != null);
    try std.testing.expectEqualStrings("Test MIDI", parsed.title.?);
    try std.testing.expect(parsed.duration_sec >= 2.0 and parsed.duration_sec <= 3.0);

    var player = try MidiPlayer.loadFromBytes(gpa, &smf);
    defer player.deinit();

    var l: [1024]f32 = undefined;
    var r: [1024]f32 = undefined;
    const still_playing = player.renderStereo(&l, &r);
    try std.testing.expect(still_playing);

    var peak: f32 = 0.0;
    for (0..1024) |i| {
        peak = @max(peak, @max(@abs(l[i]), @abs(r[i])));
    }
    try std.testing.expect(peak > 0.05);
    try std.testing.expect(player.snapshot.valid);

    player.seekSeconds(0.5);
    try std.testing.expect(player.currentSeconds() >= 0.49);

    // Verify all 6 built-in MIDI synth engines produce valid, distinct stereo output
    const engines = [_]MidiEngine{ .opl3_sb16, .opl2_adlib, .genesis_ym2612, .nes_8bit, .roland_mt32, .sc55_hifi };
    var prev_sum: f32 = -1.0;
    for (engines) |eng| {
        player.setEngine(eng);
        player.seekSeconds(0.0);
        _ = player.renderStereo(&l, &r);
        var sum_abs: f32 = 0.0;
        for (0..1024) |i| {
            try std.testing.expect(!math.isNan(l[i]) and !math.isNan(r[i]));
            sum_abs += @abs(l[i]) + @abs(r[i]);
        }
        try std.testing.expect(sum_abs > 5.0);
        try std.testing.expect(@abs(sum_abs - prev_sum) > 0.001);
        prev_sum = sum_abs;
    }
}

test "MIDI RIFF .rmi wrapper parsing and multi-track tempo change" {
    const gpa = std.testing.allocator;

    // Build exact RIFF RMID buffer dynamically wrapping a 2-track Type 1 SMF (150 BPM)
    const smf_body = [_]u8{
        'M', 'T', 'h', 'd', 0x00, 0x00, 0x00, 0x06, 0x00, 0x01, 0x00, 0x02, 0x01, 0xE0,
        // Track 1: 11 bytes
        'M', 'T', 'r', 'k', 0x00, 0x00, 0x00, 0x0B,
        0x00, 0xFF, 0x51, 0x03, 0x06, 0x1A, 0x80, // 400000 us = 150 BPM
        0x00, 0xFF, 0x2F, 0x00,
        // Track 2: 16 bytes (Program 80 Lead, Note On A4, Note Off at 480 ticks = 0.4s)
        'M', 'T', 'r', 'k', 0x00, 0x00, 0x00, 0x10,
        0x00, 0xC1, 80,
        0x00, 0x91, 69, 100,
        0x83, 0x60, 0x81, 69, 0, // delta 480 = (3<<7)|0x60 = 384+96
        0x00, 0xFF, 0x2F, 0x00,
    };

    var buf: [20 + smf_body.len]u8 = undefined;
    @memcpy(buf[0..4], "RIFF");
    std.mem.writeInt(u32, buf[4..8], @intCast(12 + smf_body.len), .little);
    @memcpy(buf[8..12], "RMID");
    @memcpy(buf[12..16], "data");
    std.mem.writeInt(u32, buf[16..20], @intCast(smf_body.len), .little);
    @memcpy(buf[20..], &smf_body);

    const parsed = try parseSmfBytes(gpa, &buf);
    defer {
        gpa.free(parsed.events);
        if (parsed.title) |t| gpa.free(t);
    }
    try std.testing.expectEqual(@as(u16, 150), parsed.bpm_initial);
    try std.testing.expectEqual(@as(u16, 2), parsed.track_count);
    try std.testing.expect(parsed.duration_sec >= 1.7 and parsed.duration_sec <= 2.0);
}
