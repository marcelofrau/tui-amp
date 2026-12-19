const std = @import("std");
const math = std.math;
const dsp = @import("dsp.zig");

pub const SynthStyle = enum(u8) {
    rad_fm,
    adlib_opl2,
    ft2_chip,
};

pub const DemoSong = struct {
    title: []const u8,
    artist: []const u8,
    format_tag: []const u8,
    style: SynthStyle,
    bpm: u16,
    duration_sec: f64,
    // 4-bar chord progression (roots + 3-note triads in MIDI)
    roots: [4]i16,
    chords: [4][3]i16,
    // Two 16-step lead motifs (A & B) + Bridge motif (C)
    lead_a: [16]i16,
    lead_b: [16]i16,
    lead_c: [16]i16,
    // Voice / groove character parameters
    bass_mode: u8, // 0=octave 16th, 1=funky syncopated, 2=gallop, 3=sustained sub
    drum_mode: u8, // 0=4-on-floor, 1=breakbeat/lounge, 2=double-kick rush, 3=half-time dreamy
    lead_fm_idx: f32, // FM modulation brightness
    lead_pulse_mix: f32, // 0.0 = pure OPL2 FM, 1.0 = pure chiptune pulse
    arp_speed: u8, // 0=16th, 1=8th, 2=hyper-fast
    chord_fm_ratio: f32, // harmonic ratio for chords (2.0 warm, 3.0 brass/bells, 4.0 harpsichord)
    channel_names: [dsp.NUM_TRACKER_CH][]const u8,
};

pub const DEMO_SONGS = [_]DemoSong{
    // ===================== RAD / SYNTHWAVE FM (4 TRACKS) =====================
    .{
        .title = "Neon Highway (RAD FM)",
        .artist = "TUI-AMP RAD Synth",
        .format_tag = "RAD",
        .style = .rad_fm,
        .bpm = 128,
        .duration_sec = 105.0,
        .roots = .{ 45, 41, 48, 43 }, // Am - F - C - G
        .chords = .{ .{ 57, 60, 64 }, .{ 53, 57, 60 }, .{ 60, 64, 67 }, .{ 55, 59, 62 } },
        .lead_a = .{ 69, 0, 72, 0, 76, 0, 72, 74, 76, 0, 79, 0, 76, 74, 72, 0 },
        .lead_b = .{ 72, 0, 76, 79, 81, 0, 79, 76, 74, 0, 72, 0, 71, 0, 67, 0 },
        .lead_c = .{ 81, 0, 79, 76, 72, 0, 74, 76, 79, 0, 76, 74, 72, 71, 69, 0 },
        .bass_mode = 0,
        .drum_mode = 0,
        .lead_fm_idx = 1.45,
        .lead_pulse_mix = 0.30,
        .arp_speed = 0,
        .chord_fm_ratio = 3.0,
        .channel_names = .{ "KCK", "SNR", "HAT", "BAS", "BRS", "LED", "ARP", "PAD" },
    },
    .{
        .title = "Outrun Sunset (RAD FM)",
        .artist = "TUI-AMP RAD Synth",
        .format_tag = "RAD",
        .style = .rad_fm,
        .bpm = 118,
        .duration_sec = 112.0,
        .roots = .{ 41, 43, 45, 48 }, // Fmaj7 - G - Am - C
        .chords = .{ .{ 53, 57, 64 }, .{ 55, 59, 62 }, .{ 57, 60, 64 }, .{ 60, 64, 67 } },
        .lead_a = .{ 72, 0, 0, 76, 0, 79, 0, 76, 74, 0, 72, 0, 69, 0, 72, 0 },
        .lead_b = .{ 76, 0, 79, 0, 81, 0, 79, 76, 74, 0, 76, 72, 71, 0, 67, 0 },
        .lead_c = .{ 84, 0, 81, 0, 79, 0, 76, 74, 72, 0, 74, 0, 76, 0, 0, 0 },
        .bass_mode = 2,
        .drum_mode = 0,
        .lead_fm_idx = 1.10,
        .lead_pulse_mix = 0.15,
        .arp_speed = 1,
        .chord_fm_ratio = 2.0,
        .channel_names = .{ "KCK", "SNR", "HAT", "SUB", "SYN", "SOL", "SHM", "PAD" },
    },
    .{
        .title = "Laser Grid 1989 (RAD FM)",
        .artist = "TUI-AMP RAD Synth",
        .format_tag = "RAD",
        .style = .rad_fm,
        .bpm = 132,
        .duration_sec = 102.0,
        .roots = .{ 38, 38, 46, 45 }, // Dm - Dm - Bb - A
        .chords = .{ .{ 50, 53, 57 }, .{ 50, 57, 62 }, .{ 58, 62, 65 }, .{ 57, 61, 64 } },
        .lead_a = .{ 62, 0, 65, 69, 74, 0, 73, 0, 74, 0, 77, 76, 74, 0, 69, 0 },
        .lead_b = .{ 77, 0, 76, 74, 70, 0, 69, 65, 67, 0, 69, 70, 73, 0, 69, 0 },
        .lead_c = .{ 74, 77, 81, 0, 79, 77, 76, 0, 74, 70, 69, 0, 73, 0, 74, 0 },
        .bass_mode = 0,
        .drum_mode = 2,
        .lead_fm_idx = 2.15,
        .lead_pulse_mix = 0.40,
        .arp_speed = 0,
        .chord_fm_ratio = 3.0,
        .channel_names = .{ "KCK", "SNR", "HAT", "GRT", "STB", "LSR", "SEQ", "DRN" },
    },
    .{
        .title = "Turbo Drift (RAD FM)",
        .artist = "TUI-AMP RAD Synth",
        .format_tag = "RAD",
        .style = .rad_fm,
        .bpm = 136,
        .duration_sec = 98.0,
        .roots = .{ 40, 48, 43, 45 }, // Em - C - G - Am
        .chords = .{ .{ 52, 55, 59 }, .{ 60, 64, 67 }, .{ 55, 59, 62 }, .{ 57, 60, 64 } },
        .lead_a = .{ 71, 0, 76, 0, 79, 76, 74, 71, 72, 0, 76, 0, 79, 0, 81, 0 },
        .lead_b = .{ 83, 0, 79, 76, 74, 0, 71, 0, 72, 74, 76, 79, 78, 0, 76, 0 },
        .lead_c = .{ 76, 79, 83, 86, 83, 0, 79, 76, 79, 81, 83, 0, 76, 0, 0, 0 },
        .bass_mode = 0,
        .drum_mode = 0,
        .lead_fm_idx = 1.85,
        .lead_pulse_mix = 0.35,
        .arp_speed = 2,
        .chord_fm_ratio = 2.0,
        .channel_names = .{ "KCK", "SNR", "HAT", "TRB", "BRS", "GTL", "ARP", "STR" },
    },

    // ===================== ADLIB / OPL2 DOS TRACKER (4 TRACKS) =====================
    .{
        .title = "AdLib Midnight (OPL2)",
        .artist = "TUI-AMP AdTracker",
        .format_tag = "A2M",
        .style = .adlib_opl2,
        .bpm = 114,
        .duration_sec = 115.0,
        .roots = .{ 38, 46, 43, 45 }, // Dm - Bb - Gm - A7
        .chords = .{ .{ 62, 65, 69 }, .{ 58, 62, 65 }, .{ 55, 58, 62 }, .{ 57, 61, 64 } },
        .lead_a = .{ 74, 0, 0, 77, 0, 76, 74, 0, 72, 0, 69, 0, 70, 0, 69, 0 },
        .lead_b = .{ 77, 0, 76, 74, 72, 0, 70, 0, 69, 0, 72, 74, 73, 0, 69, 0 },
        .lead_c = .{ 81, 0, 77, 0, 76, 74, 72, 0, 70, 0, 69, 67, 69, 0, 74, 0 },
        .bass_mode = 1,
        .drum_mode = 1,
        .lead_fm_idx = 1.25,
        .lead_pulse_mix = 0.08,
        .arp_speed = 1,
        .chord_fm_ratio = 2.0,
        .channel_names = .{ "BD ", "SD ", "HH ", "FMb", "EP1", "OPL", "BEL", "PAD" },
    },
    .{
        .title = "SoundBlaster Lounge (A2M)",
        .artist = "TUI-AMP AdTracker",
        .format_tag = "A2M",
        .style = .adlib_opl2,
        .bpm = 104,
        .duration_sec = 118.0,
        .roots = .{ 48, 45, 38, 43 }, // Cmaj7 - Am7 - Dm7 - G7
        .chords = .{ .{ 60, 64, 71 }, .{ 57, 60, 67 }, .{ 62, 65, 72 }, .{ 55, 59, 65 } },
        .lead_a = .{ 76, 0, 74, 72, 0, 71, 67, 0, 69, 0, 72, 0, 74, 0, 72, 0 },
        .lead_b = .{ 79, 0, 76, 0, 74, 72, 71, 0, 72, 0, 74, 76, 79, 0, 74, 0 },
        .lead_c = .{ 83, 0, 79, 76, 74, 0, 72, 71, 69, 0, 71, 72, 74, 0, 76, 0 },
        .bass_mode = 1,
        .drum_mode = 1,
        .lead_fm_idx = 0.90,
        .lead_pulse_mix = 0.05,
        .arp_speed = 1,
        .chord_fm_ratio = 2.0,
        .channel_names = .{ "BD ", "RIM", "SWG", "SLP", "RHD", "SAX", "VIB", "WMP" },
    },
    .{
        .title = "Dungeon of OPL2 (A2M)",
        .artist = "TUI-AMP AdTracker",
        .format_tag = "A2M",
        .style = .adlib_opl2,
        .bpm = 122,
        .duration_sec = 110.0,
        .roots = .{ 45, 44, 48, 40 }, // Am - E/G# - C - E
        .chords = .{ .{ 57, 60, 64 }, .{ 56, 59, 64 }, .{ 60, 64, 67 }, .{ 52, 56, 59 } },
        .lead_a = .{ 69, 72, 76, 72, 71, 68, 71, 76, 72, 76, 79, 76, 74, 71, 68, 0 },
        .lead_b = .{ 81, 0, 79, 76, 74, 0, 72, 71, 69, 71, 72, 74, 76, 0, 71, 0 },
        .lead_c = .{ 76, 72, 69, 72, 76, 79, 81, 79, 76, 74, 72, 71, 68, 71, 76, 0 },
        .bass_mode = 2,
        .drum_mode = 1,
        .lead_fm_idx = 1.95,
        .lead_pulse_mix = 0.12,
        .arp_speed = 0,
        .chord_fm_ratio = 4.0,
        .channel_names = .{ "TMP", "SNR", "SHK", "ORG", "HRP", "FLT", "CHM", "CHR" },
    },
    .{
        .title = "CyberDOS 6.22 (A2M)",
        .artist = "TUI-AMP AdTracker",
        .format_tag = "A2M",
        .style = .adlib_opl2,
        .bpm = 126,
        .duration_sec = 106.0,
        .roots = .{ 43, 46, 48, 41 }, // Gm - Bb - Cm - F
        .chords = .{ .{ 55, 58, 62 }, .{ 58, 62, 65 }, .{ 60, 63, 67 }, .{ 53, 57, 60 } },
        .lead_a = .{ 67, 0, 70, 0, 74, 0, 72, 70, 72, 0, 75, 0, 74, 72, 70, 0 },
        .lead_b = .{ 79, 0, 77, 74, 72, 0, 70, 67, 69, 0, 72, 74, 77, 0, 74, 0 },
        .lead_c = .{ 74, 77, 79, 0, 82, 0, 79, 77, 75, 0, 72, 70, 74, 0, 67, 0 },
        .bass_mode = 1,
        .drum_mode = 0,
        .lead_fm_idx = 1.65,
        .lead_pulse_mix = 0.20,
        .arp_speed = 0,
        .chord_fm_ratio = 3.0,
        .channel_names = .{ "BD ", "CLP", "HAT", "FNK", "CLV", "FM2", "ARP", "SYS" },
    },

    // ===================== FASTTRACKER II / MOD CHIPTUNE (4 TRACKS) =====================
    .{
        .title = "Keygen Cascade (FT2)",
        .artist = "TUI-AMP Chiptune",
        .format_tag = "XM ",
        .style = .ft2_chip,
        .bpm = 142,
        .duration_sec = 94.0,
        .roots = .{ 40, 48, 50, 47 }, // Em - C - D - B
        .chords = .{ .{ 64, 67, 71 }, .{ 60, 64, 67 }, .{ 62, 66, 69 }, .{ 59, 63, 66 } },
        .lead_a = .{ 76, 79, 83, 79, 76, 74, 71, 74, 76, 79, 83, 86, 83, 79, 76, 0 },
        .lead_b = .{ 83, 0, 81, 79, 78, 0, 76, 74, 76, 79, 81, 83, 88, 0, 83, 0 },
        .lead_c = .{ 88, 86, 83, 79, 81, 79, 76, 74, 76, 78, 79, 83, 86, 83, 79, 0 },
        .bass_mode = 0,
        .drum_mode = 0,
        .lead_fm_idx = 1.35,
        .lead_pulse_mix = 0.72,
        .arp_speed = 2,
        .chord_fm_ratio = 2.0,
        .channel_names = .{ "KCK", "SNR", "NOI", "TRI", "SQ1", "PUL", "ARP", "SUB" },
    },
    .{
        .title = "Cracktro Starlight (XM)",
        .artist = "TUI-AMP Chiptune",
        .format_tag = "XM ",
        .style = .ft2_chip,
        .bpm = 148,
        .duration_sec = 92.0,
        .roots = .{ 48, 43, 45, 41 }, // C - G - Am - F (classic euphoric demoscene!)
        .chords = .{ .{ 60, 64, 67 }, .{ 55, 59, 62 }, .{ 57, 60, 64 }, .{ 53, 57, 60 } },
        .lead_a = .{ 72, 76, 79, 84, 79, 76, 74, 79, 76, 72, 69, 72, 76, 74, 72, 0 },
        .lead_b = .{ 84, 0, 83, 79, 81, 0, 79, 76, 77, 76, 74, 72, 74, 76, 79, 0 },
        .lead_c = .{ 88, 84, 79, 84, 86, 83, 79, 83, 84, 81, 76, 81, 77, 79, 84, 0 },
        .bass_mode = 0,
        .drum_mode = 0,
        .lead_fm_idx = 1.10,
        .lead_pulse_mix = 0.85,
        .arp_speed = 2,
        .chord_fm_ratio = 2.0,
        .channel_names = .{ "KCK", "SNR", "HAT", "BAS", "CHD", "LD1", "ARP", "SHN" },
    },
    .{
        .title = "8-Bit Boss Rush (MOD)",
        .artist = "TUI-AMP Chiptune",
        .format_tag = "MOD",
        .style = .ft2_chip,
        .bpm = 154,
        .duration_sec = 90.0,
        .roots = .{ 40, 41, 43, 47 }, // Em - F - G - B (Phrygian metal chiptune!)
        .chords = .{ .{ 52, 55, 59 }, .{ 53, 57, 60 }, .{ 55, 59, 62 }, .{ 59, 63, 66 } },
        .lead_a = .{ 76, 77, 76, 71, 76, 79, 77, 76, 74, 76, 74, 71, 75, 76, 79, 83 },
        .lead_b = .{ 88, 83, 79, 83, 86, 81, 77, 81, 83, 79, 76, 79, 87, 83, 78, 83 },
        .lead_c = .{ 76, 0, 77, 0, 79, 83, 81, 79, 77, 76, 74, 72, 71, 75, 78, 83 },
        .bass_mode = 2,
        .drum_mode = 2,
        .lead_fm_idx = 2.30,
        .lead_pulse_mix = 0.80,
        .arp_speed = 2,
        .chord_fm_ratio = 3.0,
        .channel_names = .{ "DBL", "SNR", "CYM", "SHD", "PWR", "BOS", "ARP", "SUB" },
    },
    .{
        .title = "Amiga Raindrops (MOD)",
        .artist = "TUI-AMP Chiptune",
        .format_tag = "MOD",
        .style = .ft2_chip,
        .bpm = 112,
        .duration_sec = 116.0,
        .roots = .{ 45, 41, 48, 43 }, // Am9 - Fmaj7 - C - G
        .chords = .{ .{ 57, 60, 67 }, .{ 53, 57, 64 }, .{ 60, 64, 67 }, .{ 55, 59, 62 } },
        .lead_a = .{ 76, 0, 0, 72, 0, 74, 0, 71, 72, 0, 0, 69, 0, 71, 0, 0 },
        .lead_b = .{ 81, 0, 79, 0, 76, 0, 72, 0, 74, 0, 76, 74, 72, 0, 71, 0 },
        .lead_c = .{ 79, 0, 76, 72, 74, 0, 71, 67, 69, 0, 72, 76, 74, 0, 72, 0 },
        .bass_mode = 3,
        .drum_mode = 3,
        .lead_fm_idx = 0.85,
        .lead_pulse_mix = 0.50,
        .arp_speed = 1,
        .chord_fm_ratio = 2.0,
        .channel_names = .{ "KCK", "SNR", "SHK", "SUB", "PAD", "MLD", "DRP", "AIR" },
    },
};

fn midiToHz(midi: i16) f32 {
    if (midi <= 0) return 0.0;
    return 440.0 * math.pow(f32, 2.0, (@as(f32, @floatFromInt(midi)) - 69.0) / 12.0);
}

fn midiToNote(midi: i16) [3]u8 {
    if (midi <= 0) return .{ '-', '-', '-' };
    const names = [12][2]u8{
        .{ 'C', '-' }, .{ 'C', '#' }, .{ 'D', '-' }, .{ 'D', '#' },
        .{ 'E', '-' }, .{ 'F', '-' }, .{ 'F', '#' }, .{ 'G', '-' },
        .{ 'G', '#' }, .{ 'A', '-' }, .{ 'A', '#' }, .{ 'B', '-' },
    };
    const n: usize = @intCast(@mod(midi, 12));
    const oct: u8 = @intCast(std.math.clamp(@divTrunc(midi, 12) - 1, 0, 9));
    return .{ names[n][0], names[n][1], '0' + oct };
}

/// 8-Channel Pure-Zig OPL2 / RAD / FT2 Chiptune FM Tracker Synthesizer
pub const FmSynth = struct {
    song_idx: usize = 0,
    sample_cursor: u64 = 0,
    step_index: u64 = 0,
    step_phase: f64 = 0.0,
    rng_state: u32 = 0x1337BEEF,

    // Oscillator phases & envelopes
    kick_phase: f32 = 0.0,
    kick_env: f32 = 0.0,
    snare_env: f32 = 0.0,
    hat_env: f32 = 0.0,

    bass_c_ph: f32 = 0.0,
    bass_m_ph: f32 = 0.0,
    bass_freq: f32 = 55.0,
    bass_env: f32 = 0.0,

    chord_ph: [3]f32 = .{ 0, 0, 0 },
    chord_m_ph: [3]f32 = .{ 0, 0, 0 },
    chord_freq: [3]f32 = .{ 220, 261.63, 329.63 },
    chord_env: f32 = 0.0,

    lead_c_ph: f32 = 0.0,
    lead_m_ph: f32 = 0.0,
    lead_freq: f32 = 440.0,
    lead_env: f32 = 0.0,

    arp_ph: f32 = 0.0,
    arp_freq: f32 = 523.25,
    arp_env: f32 = 0.0,

    pad_ph: [2]f32 = .{ 0, 0 },
    pad_freq: [2]f32 = .{ 220, 330 },
    pad_env: f32 = 0.0,

    // Live tracker snapshot for AdTracker II visualizer
    snapshot: dsp.TrackerLiveOverride = .{ .valid = true },

    pub fn init(song_idx: usize) FmSynth {
        var s = FmSynth{ .song_idx = song_idx % DEMO_SONGS.len };
        s.reset(s.song_idx);
        return s;
    }

    pub fn reset(self: *FmSynth, song_idx: usize) void {
        const idx = song_idx % DEMO_SONGS.len;
        self.* = FmSynth{ .song_idx = idx };
        self.snapshot.valid = true;
        self.snapshot.bpm = DEMO_SONGS[idx].bpm;
        self.snapshot.ch_names = DEMO_SONGS[idx].channel_names;
        self.triggerStep(0);
    }

    pub fn seekSeconds(self: *FmSynth, sec: f64) void {
        const song = &DEMO_SONGS[self.song_idx];
        const clamped = std.math.clamp(sec, 0.0, song.duration_sec);
        const bpm: f64 = @floatFromInt(song.bpm);
        const samples_per_step = (44100.0 * 60.0) / (bpm * 4.0);
        self.sample_cursor = @intFromFloat(clamped * 44100.0);
        const total_steps = clamped * 44100.0 / samples_per_step;
        self.step_index = @intFromFloat(total_steps);
        self.step_phase = (total_steps - @floor(total_steps)) * samples_per_step;
        self.triggerStep(self.step_index);
    }

    inline fn nextNoise(self: *FmSynth) f32 {
        self.rng_state ^= self.rng_state << 13;
        self.rng_state ^= self.rng_state >> 17;
        self.rng_state ^= self.rng_state << 5;
        return (@as(f32, @floatFromInt(self.rng_state & 0xFFFF)) / 32768.0) - 1.0;
    }

    fn triggerStep(self: *FmSynth, step_u64: u64) void {
        const song = &DEMO_SONGS[self.song_idx];
        const step: usize = @intCast(step_u64 & 63);
        const pat: usize = @intCast((step_u64 >> 6) & 7); // 8-pattern evolving song structure!
        const bar: usize = (step >> 4) & 3;
        const sub: usize = step & 15;

        // Song arrangement sections across patterns 0..7:
        // pat 0: Intro (drums light, arp + bass + chords)
        // pat 1: Main A (full groove + lead A)
        // pat 2: Main B (full groove + lead B)
        // pat 3: Chorus / Peak (lead C + octave sparkle)
        // pat 4: Breakdown (no kick for first 2 bars, shimmering chords & arp)
        // pat 5: Drop / Main A+
        // pat 6: Climax / Main B+
        // pat 7: Finale / Lead C + fill
        const is_intro = (pat == 0);
        const is_breakdown = (pat == 4 and bar < 2);
        const root = song.roots[bar];
        const chord = song.chords[bar];

        self.snapshot.valid = true;
        self.snapshot.bpm = song.bpm;
        self.snapshot.row = @intCast(step);
        self.snapshot.pattern = @intCast(pat);
        self.snapshot.ch_names = song.channel_names;
        for (0..dsp.NUM_TRACKER_CH) |c| {
            self.snapshot.ch_notes[c] = .{ '-', '-', '-' };
            self.snapshot.ch_inst[c] = @intCast(c + 1);
        }

        // CH0: Kick
        if (!is_breakdown) {
            const hit_kick = switch (song.drum_mode) {
                0 => (sub == 0 or sub == 4 or sub == 8 or sub == 12 or (bar == 3 and sub == 14)),
                1 => (sub == 0 or sub == 6 or sub == 10 or (bar == 3 and sub == 14)),
                2 => (sub == 0 or sub == 2 or sub == 4 or sub == 8 or sub == 10 or sub == 12 or sub == 14),
                else => (sub == 0 or sub == 10),
            };
            if (hit_kick and (!is_intro or (sub == 0 or sub == 8))) {
                self.kick_env = 1.0;
                self.kick_phase = 0.0;
                self.snapshot.ch_notes[0] = .{ 'C', '-', '1' };
            }
        }

        // CH1: Snare / Clap
        if (!is_intro and !is_breakdown) {
            const hit_snare = switch (song.drum_mode) {
                3 => (sub == 8),
                else => (sub == 4 or sub == 12 or (bar == 3 and sub == 15)),
            };
            if (hit_snare) {
                self.snare_env = if (sub == 15) 0.65 else 0.95;
                self.snapshot.ch_notes[1] = .{ 'D', '#', '3' };
            }
        } else if (bar == 3 and (sub == 12 or sub == 14 or sub == 15)) {
            // Snare roll buildup at end of intro/breakdown!
            self.snare_env = 0.72;
            self.snapshot.ch_notes[1] = .{ 'E', '-', '3' };
        }

        // CH2: Hi-hat / Shaker
        const hit_hat = switch (song.drum_mode) {
            1 => (sub == 2 or sub == 6 or sub == 8 or sub == 10 or sub == 14),
            2 => true,
            3 => ((sub & 3) == 2),
            else => ((sub & 1) == 0 or sub == 15),
        };
        if (hit_hat) {
            self.hat_env = if ((sub & 3) == 2) 0.68 else 0.34;
            self.snapshot.ch_notes[2] = .{ 'F', '#', '6' };
        }

        // CH3: Bass
        const hit_bass = switch (song.bass_mode) {
            0 => true,
            1 => (sub == 0 or sub == 3 or sub == 6 or sub == 10 or sub == 12 or sub == 14),
            2 => (sub == 0 or sub == 2 or sub == 3 or sub == 6 or sub == 8 or sub == 10 or sub == 11 or sub == 14),
            else => (sub == 0 or sub == 8),
        };
        if (hit_bass and !is_breakdown) {
            const oct_jump: i16 = if (song.bass_mode == 0 and (sub & 1) == 1) 12 else if (song.bass_mode == 1 and sub == 12) 7 else 0;
            const bm = root + oct_jump;
            self.bass_freq = midiToHz(bm);
            self.bass_env = if ((sub & 3) == 0) 0.95 else 0.70;
            self.snapshot.ch_notes[3] = midiToNote(bm);
        }

        // CH4: Chords / FM Brass / Rhodes / Harpsichord
        const hit_chord = switch (song.style) {
            .adlib_opl2 => (sub == 0 or sub == 6 or sub == 10),
            .ft2_chip => (sub == 0 or sub == 4 or sub == 8 or sub == 12),
            .rad_fm => (sub == 0 or sub == 6 or sub == 10 or (bar == 3 and sub == 14)),
        };
        if (hit_chord) {
            for (0..3) |k| self.chord_freq[k] = midiToHz(chord[k]);
            self.chord_env = 0.82;
            self.snapshot.ch_notes[4] = midiToNote(chord[0]);
        }

        // CH5: Melody Lead (evolves across patterns!)
        if (!is_intro) {
            const lead_note: i16 = switch (pat) {
                1, 5 => song.lead_a[sub],
                2, 6 => song.lead_b[sub],
                3, 7 => song.lead_c[sub],
                4 => if (bar >= 2) song.lead_a[sub] else 0,
                else => 0,
            };
            if (lead_note > 0) {
                const shift_oct: i16 = if (pat == 7 and bar >= 2) 12 else 0;
                const final_m = lead_note + shift_oct;
                self.lead_freq = midiToHz(final_m);
                self.lead_env = 0.94;
                self.snapshot.ch_notes[5] = midiToNote(final_m);
            }
        }

        // CH6: Arpeggio
        const hit_arp = switch (song.arp_speed) {
            1 => ((sub & 1) == 0),
            else => true,
        };
        if (hit_arp) {
            const arp_idx = (step + pat) % 3;
            const arp_oct: i16 = if (song.arp_speed == 2 and ((step / 3) & 1) == 1) 24 else 12;
            const am = chord[arp_idx] + arp_oct;
            self.arp_freq = midiToHz(am);
            self.arp_env = if (is_breakdown) 0.72 else 0.56;
            self.snapshot.ch_notes[6] = midiToNote(am);
        }

        // CH7: Stereo Pad / Atmosphere
        if (sub == 0) {
            self.pad_freq[0] = midiToHz(chord[0] - 12);
            self.pad_freq[1] = midiToHz(chord[2]);
            self.pad_env = if (is_breakdown or is_intro) 0.80 else 0.62;
            self.snapshot.ch_notes[7] = midiToNote(chord[2]);
        }
    }

    pub fn renderStereo(self: *FmSynth, out_l: []f32, out_r: []f32) bool {
        const song = &DEMO_SONGS[self.song_idx];
        const bpm: f64 = @floatFromInt(song.bpm);
        const samples_per_step = (44100.0 * 60.0) / (bpm * 4.0);
        const max_samples: u64 = @intFromFloat(song.duration_sec * 44100.0);
        const inv_sr: f32 = 1.0 / 44100.0;
        const two_pi: f32 = 2.0 * math.pi;

        for (0..out_l.len) |i| {
            if (self.sample_cursor >= max_samples) {
                @memset(out_l[i..], 0.0);
                @memset(out_r[i..], 0.0);
                return false;
            }

            self.step_phase += 1.0;
            if (self.step_phase >= samples_per_step) {
                self.step_phase -= samples_per_step;
                self.step_index += 1;
                self.triggerStep(self.step_index);
            }

            const t_sec = @as(f32, @floatFromInt(self.sample_cursor)) * inv_sr;

            // 0: Punchy FM Kick
            const kick_f = 40.0 + 140.0 * self.kick_env * self.kick_env;
            self.kick_phase += two_pi * kick_f * inv_sr;
            if (self.kick_phase > two_pi) self.kick_phase -= two_pi;
            const kick_s = @sin(self.kick_phase) * self.kick_env * 0.40;
            self.kick_env *= 0.99932;

            // 1: Snare / Clap
            const noise = self.nextNoise();
            const snare_s = (noise * 0.65 + @sin(self.kick_phase * 2.2) * 0.35) * self.snare_env * 0.27;
            self.snare_env *= 0.99912;

            // 2: Hi-hat
            const hat_s = noise * self.hat_env * 0.13;
            self.hat_env *= 0.9975;

            // 3: 2-Op OPL2 / Triangle Bass
            self.bass_m_ph += two_pi * (self.bass_freq * 2.0) * inv_sr;
            self.bass_c_ph += two_pi * self.bass_freq * inv_sr;
            if (self.bass_m_ph > two_pi) self.bass_m_ph -= two_pi;
            if (self.bass_c_ph > two_pi) self.bass_c_ph -= two_pi;
            const bass_mod = @sin(self.bass_m_ph) * (1.7 * self.bass_env + 0.45);
            const bass_s = @sin(self.bass_c_ph + bass_mod) * self.bass_env * 0.30;
            self.bass_env *= if (song.bass_mode == 3) @as(f32, 0.99990) else @as(f32, 0.99966);

            // 4: Stereo FM Chords
            var ch_l: f32 = 0.0;
            var ch_r: f32 = 0.0;
            for (0..3) |k| {
                self.chord_m_ph[k] += two_pi * (self.chord_freq[k] * song.chord_fm_ratio) * inv_sr;
                self.chord_ph[k] += two_pi * self.chord_freq[k] * inv_sr;
                if (self.chord_m_ph[k] > two_pi) self.chord_m_ph[k] -= two_pi;
                if (self.chord_ph[k] > two_pi) self.chord_ph[k] -= two_pi;
                const s = @sin(self.chord_ph[k] + @sin(self.chord_m_ph[k]) * 1.15 * self.chord_env) * self.chord_env * 0.085;
                ch_l += s * (if (k == 0) @as(f32, 1.2) else if (k == 1) @as(f32, 0.9) else @as(f32, 0.6));
                ch_r += s * (if (k == 0) @as(f32, 0.6) else if (k == 1) @as(f32, 0.9) else @as(f32, 1.2));
            }
            self.chord_env *= 0.99978;

            // 5: Style-tuned Lead (blends OPL2 FM & PWM Pulse)
            const vib = @sin(t_sec * 34.0) * 0.0055;
            const lf = self.lead_freq * (1.0 + vib);
            self.lead_m_ph += two_pi * (lf * 2.0) * inv_sr;
            self.lead_c_ph += two_pi * lf * inv_sr;
            if (self.lead_m_ph > two_pi) self.lead_m_ph -= two_pi;
            if (self.lead_c_ph > two_pi) self.lead_c_ph -= two_pi;
            const fm_lead = @sin(self.lead_c_ph + @sin(self.lead_m_ph) * song.lead_fm_idx);
            const pwm_thresh = math.pi * (0.45 + 0.25 * @sin(t_sec * 2.4));
            const pulse_lead: f32 = if (self.lead_c_ph < pwm_thresh) 0.55 else -0.55;
            const pm = song.lead_pulse_mix;
            const lead_s = (fm_lead * (1.0 - pm) + pulse_lead * pm) * self.lead_env * 0.23;
            self.lead_env *= 0.99982;

            // 6: Chiptune / Bell Stereo Arpeggio
            self.arp_ph += two_pi * self.arp_freq * inv_sr;
            if (self.arp_ph > two_pi) self.arp_ph -= two_pi;
            const arp_raw: f32 = if (song.style == .adlib_opl2)
                @sin(self.arp_ph + @sin(self.arp_ph * 3.0) * 0.9) * 0.6
            else if (self.arp_ph < math.pi * 0.5)
                0.62
            else
                -0.62;
            const arp_s = arp_raw * self.arp_env * 0.12;
            self.arp_env *= 0.9995;

            // 7: Warm Stereo Pad
            self.pad_ph[0] += two_pi * self.pad_freq[0] * inv_sr;
            self.pad_ph[1] += two_pi * (self.pad_freq[1] * 1.0035) * inv_sr;
            if (self.pad_ph[0] > two_pi) self.pad_ph[0] -= two_pi;
            if (self.pad_ph[1] > two_pi) self.pad_ph[1] -= two_pi;
            const pad_l = @sin(self.pad_ph[0]) * self.pad_env * 0.095;
            const pad_r = @sin(self.pad_ph[1]) * self.pad_env * 0.095;
            self.pad_env *= 0.99993;

            const pan_arp = 0.5 + 0.45 * @sin(t_sec * 1.85);
            const mix_l = kick_s + snare_s * 0.95 + hat_s * 0.78 + bass_s + ch_l + lead_s * 0.92 + arp_s * (1.0 - pan_arp) + pad_l;
            const mix_r = kick_s + snare_s * 1.05 + hat_s * 1.22 + bass_s + ch_r + lead_s * 1.08 + arp_s * pan_arp + pad_r;

            out_l[i] = math.tanh(mix_l * 1.15);
            out_r[i] = math.tanh(mix_r * 1.15);
            self.sample_cursor += 1;
        }

        self.snapshot.ch_level = .{
            self.kick_env,
            self.snare_env,
            self.hat_env,
            self.bass_env,
            self.chord_env,
            self.lead_env,
            self.arp_env,
            self.pad_env,
        };
        return true;
    }

    pub fn currentSeconds(self: *const FmSynth) f64 {
        return @as(f64, @floatFromInt(self.sample_cursor)) / 44100.0;
    }
};
