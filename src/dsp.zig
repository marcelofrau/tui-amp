const std = @import("std");
const math = std.math;

pub const SAMPLE_RATE: f32 = 44100.0;
pub const NUM_EQ_BANDS: usize = 10;
pub const FFT_SIZE: usize = 1024;
pub const NUM_SPECTRUM_BARS: usize = 32;
pub const NUM_TRACKER_CH: usize = 8;
pub const RING_SIZE: usize = 4096;
pub const WATERFALL_ROWS: usize = 24;

pub const EQ_FREQS = [NUM_EQ_BANDS]f32{
    60.0, 170.0, 310.0, 600.0, 1000.0, 3000.0, 6000.0, 12000.0, 14000.0, 16000.0,
};

pub const EQ_LABELS = [NUM_EQ_BANDS][]const u8{
    "60", "170", "310", "600", "1K", "3K", "6K", "12K", "14K", "16K",
};

pub const EqPreset = struct {
    name: []const u8,
    preamp: f32,
    gains: [NUM_EQ_BANDS]f32,
};

pub const EQ_PRESETS = [_]EqPreset{
    .{ .name = "Flat", .preamp = 0.0, .gains = .{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 } },
    .{ .name = "Winamp Rock", .preamp = -1.0, .gains = .{ 5, 3, -3, -5, -2, 2, 5, 7, 7, 7 } },
    .{ .name = "Bass Boost", .preamp = -2.0, .gains = .{ 8, 7, 5, 2, 0, 0, 0, 0, 0, 0 } },
    .{ .name = "Techno / FM", .preamp = -1.5, .gains = .{ 6, 4, 1, -3, -2, 1, 5, 6, 6, 5 } },
    .{ .name = "Chiptune", .preamp = -1.0, .gains = .{ 3, 2, 0, -2, 2, 4, 6, 5, 3, 2 } },
    .{ .name = "Club", .preamp = -1.0, .gains = .{ 0, 0, 4, 5, 5, 5, 3, 0, 0, 0 } },
    .{ .name = "Classical", .preamp = 0.0, .gains = .{ 0, 0, 0, 0, 0, 0, -4, -4, -4, -6 } },
    .{ .name = "Jazz", .preamp = 0.0, .gains = .{ 3, 2, 1, 2, -2, -2, 0, 2, 3, 4 } },
    .{ .name = "Vocal", .preamp = 0.0, .gains = .{ -3, -2, -1, 3, 5, 5, 3, 1, 0, -1 } },
    .{ .name = "Full Bass & Treble", .preamp = -2.0, .gains = .{ 6, 5, 1, -4, -3, 1, 5, 7, 8, 8 } },
};

const Biquad = struct {
    b0: f32 = 1.0,
    b1: f32 = 0.0,
    b2: f32 = 0.0,
    a1: f32 = 0.0,
    a2: f32 = 0.0,
    // Stereo delay state
    z1_l: f32 = 0.0,
    z2_l: f32 = 0.0,
    z1_r: f32 = 0.0,
    z2_r: f32 = 0.0,

    pub fn setPeaking(self: *Biquad, freq_hz: f32, q: f32, gain_db: f32) void {
        if (@abs(gain_db) < 0.05) {
            self.b0 = 1.0;
            self.b1 = 0.0;
            self.b2 = 0.0;
            self.a1 = 0.0;
            self.a2 = 0.0;
            return;
        }
        const a = math.pow(f32, 10.0, gain_db / 40.0);
        const w0 = 2.0 * math.pi * (freq_hz / SAMPLE_RATE);
        const cos_w0 = @cos(w0);
        const sin_w0 = @sin(w0);
        const alpha = sin_w0 / (2.0 * q);

        const b0 = 1.0 + alpha * a;
        const b1 = -2.0 * cos_w0;
        const b2 = 1.0 - alpha * a;
        const a0 = 1.0 + alpha / a;
        const a1 = -2.0 * cos_w0;
        const a2 = 1.0 - alpha / a;

        const inv_a0 = 1.0 / a0;
        self.b0 = b0 * inv_a0;
        self.b1 = b1 * inv_a0;
        self.b2 = b2 * inv_a0;
        self.a1 = a1 * inv_a0;
        self.a2 = a2 * inv_a0;
    }

    pub inline fn process(self: *Biquad, l_in: f32, r_in: f32) struct { l: f32, r: f32 } {
        // Transposed Direct Form II
        const out_l = self.b0 * l_in + self.z1_l;
        self.z1_l = self.b1 * l_in - self.a1 * out_l + self.z2_l;
        self.z2_l = self.b2 * l_in - self.a2 * out_l;

        const out_r = self.b0 * r_in + self.z1_r;
        self.z1_r = self.b1 * r_in - self.a1 * out_r + self.z2_r;
        self.z2_r = self.b2 * r_in - self.a2 * out_r;
        return .{ .l = out_l, .r = out_r };
    }

    pub fn resetState(self: *Biquad) void {
        self.z1_l = 0;
        self.z2_l = 0;
        self.z1_r = 0;
        self.z2_r = 0;
    }

    /// Magnitude response in dB at frequency f_hz
    pub fn magDbAt(self: *const Biquad, f_hz: f32) f32 {
        const w = 2.0 * math.pi * (f_hz / SAMPLE_RATE);
        const cw = @cos(w);
        const sw = @sin(w);
        const c2w = @cos(2.0 * w);
        const s2w = @sin(2.0 * w);
        const nr = self.b0 + self.b1 * cw + self.b2 * c2w;
        const ni = -(self.b1 * sw + self.b2 * s2w);
        const dr = 1.0 + self.a1 * cw + self.a2 * c2w;
        const di = -(self.a1 * sw + self.a2 * s2w);
        const mag_sq = (nr * nr + ni * ni) / @max(1e-12, dr * dr + di * di);
        return 10.0 * math.log10(@max(1e-12, mag_sq));
    }
};

pub const GraphicEq = struct {
    enabled: bool = true,
    preamp_db: f32 = 0.0,
    gains_db: [NUM_EQ_BANDS]f32 = @splat(0.0),
    preset_idx: usize = 0,
    filters: [NUM_EQ_BANDS]Biquad = @splat(.{}),
    preamp_lin: f32 = 1.0,
    dirty: std.atomic.Value(bool) = .init(true),

    pub fn init() GraphicEq {
        var eq = GraphicEq{};
        eq.recompute();
        return eq;
    }

    pub fn applyPreset(self: *GraphicEq, idx: usize) void {
        const p = EQ_PRESETS[idx % EQ_PRESETS.len];
        self.preset_idx = idx % EQ_PRESETS.len;
        self.preamp_db = p.preamp;
        self.gains_db = p.gains;
        self.dirty.store(true, .release);
    }

    pub fn setBand(self: *GraphicEq, band: usize, db: f32) void {
        if (band >= NUM_EQ_BANDS) return;
        self.gains_db[band] = std.math.clamp(db, -12.0, 12.0);
        self.dirty.store(true, .release);
    }

    pub fn setPreamp(self: *GraphicEq, db: f32) void {
        self.preamp_db = std.math.clamp(db, -12.0, 12.0);
        self.dirty.store(true, .release);
    }

    pub fn recompute(self: *GraphicEq) void {
        self.preamp_lin = math.pow(f32, 10.0, self.preamp_db / 20.0);
        for (0..NUM_EQ_BANDS) |i| {
            self.filters[i].setPeaking(EQ_FREQS[i], 1.4, self.gains_db[i]);
        }
        self.dirty.store(false, .release);
    }

    pub fn resetFilterStates(self: *GraphicEq) void {
        for (0..NUM_EQ_BANDS) |i| {
            self.filters[i].resetState();
        }
    }

    pub fn processFrame(self: *GraphicEq, l_in: f32, r_in: f32) struct { l: f32, r: f32 } {
        if (self.dirty.load(.acquire)) {
            self.recompute();
        }
        if (!self.enabled) return .{ .l = l_in, .r = r_in };
        var l = l_in * self.preamp_lin;
        var r = r_in * self.preamp_lin;
        for (0..NUM_EQ_BANDS) |i| {
            const out = self.filters[i].process(l, r);
            l = out.l;
            r = out.r;
        }
        return .{ .l = l, .r = r };
    }

    pub fn evaluateCurveDb(self: *const GraphicEq, f_hz: f32) f32 {
        if (!self.enabled) return 0.0;
        var total = self.preamp_db;
        for (0..NUM_EQ_BANDS) |i| {
            total += self.filters[i].magDbAt(f_hz);
        }
        return std.math.clamp(total, -14.0, 14.0);
    }
};

pub const TrackerChannelInfo = struct {
    name: []const u8 = "CH",
    level: f32 = 0.0,
    peak: f32 = 0.0,
    note_str: [3]u8 = .{ '-', '-', '-' },
    inst: u8 = 0,
    vol_hex: u8 = 0,
    active: bool = false,
};

pub const TrackerRow = struct {
    row_num: u8 = 0,
    notes: [NUM_TRACKER_CH][3]u8 = @splat(.{ '-', '-', '-' }),
    vols: [NUM_TRACKER_CH]u8 = @splat(0),
};

pub const TrackerLiveOverride = struct {
    valid: bool = false,
    bpm: u16 = 128,
    pattern: u8 = 0,
    row: u8 = 0,
    ch_names: [NUM_TRACKER_CH][]const u8 = .{ "KCK", "SNR", "HAT", "BAS", "CHD", "LED", "ARP", "FX " },
    ch_notes: [NUM_TRACKER_CH][3]u8 = @splat(.{ '-', '-', '-' }),
    ch_inst: [NUM_TRACKER_CH]u8 = @splat(0),
    ch_level: [NUM_TRACKER_CH]f32 = @splat(0.0),
};

const BAND_NAMES = [NUM_TRACKER_CH][]const u8{
    "SUB", "BAS", "LMD", "MID", "HMD", "PRS", "BRI", "AIR",
};

const NOTE_NAMES = [12][2]u8{
    .{ 'C', '-' }, .{ 'C', '#' }, .{ 'D', '-' }, .{ 'D', '#' },
    .{ 'E', '-' }, .{ 'F', '-' }, .{ 'F', '#' }, .{ 'G', '-' },
    .{ 'G', '#' }, .{ 'A', '-' }, .{ 'A', '#' }, .{ 'B', '-' },
};

pub fn freqToNoteStr(freq_hz: f32) [3]u8 {
    if (freq_hz < 25.0 or freq_hz > 14000.0) return .{ '-', '-', '-' };
    const midi_f = 69.0 + 12.0 * math.log2(freq_hz / 440.0);
    const midi: i32 = @intFromFloat(@round(midi_f));
    if (midi < 12 or midi > 119) return .{ '-', '-', '-' };
    const note_idx: usize = @intCast(@mod(midi, 12));
    const octave: u8 = @intCast(std.math.clamp(@divTrunc(midi, 12) - 1, 0, 9));
    return .{ NOTE_NAMES[note_idx][0], NOTE_NAMES[note_idx][1], '0' + octave };
}

pub const Analyzer = struct {
    // Lock-free single-producer / single-consumer ring buffer
    ring_l: [RING_SIZE]f32 = @splat(0.0),
    ring_r: [RING_SIZE]f32 = @splat(0.0),
    write_pos: std.atomic.Value(usize) = .init(0),

    // Stereo VU meters (0.0 .. 1.0) & dB (-48..0)
    vu_l: f32 = 0.0,
    vu_r: f32 = 0.0,
    db_l: f32 = -48.0,
    db_r: f32 = -48.0,
    peak_l: f32 = 0.0,
    peak_r: f32 = 0.0,
    peak_hold_l: f32 = 0.0,
    peak_hold_r: f32 = 0.0,
    phase_corr: f32 = 0.0,
    agc_env: f32 = 0.65, // Adaptive studio reference level for quiet/loud tracks

    // 32-band Winamp FFT spectrum + falling peak caps
    bars: [NUM_SPECTRUM_BARS]f32 = @splat(0.0),
    bar_peaks: [NUM_SPECTRUM_BARS]f32 = @splat(0.0),
    bar_peak_vel: [NUM_SPECTRUM_BARS]f32 = @splat(0.0),

    // Triggered stereo oscilloscope snapshots (512 samples)
    scope_l: [512]f32 = @splat(0.0),
    scope_r: [512]f32 = @splat(0.0),

    // Spectrogram waterfall ring
    waterfall: [WATERFALL_ROWS][NUM_SPECTRUM_BARS]f32 = @splat(@splat(0.0)),
    waterfall_head: usize = 0,
    waterfall_accum: f32 = 0.0,

    // AdTracker / RAD 8-channel view
    tracker_ch: [NUM_TRACKER_CH]TrackerChannelInfo = @splat(.{}),
    pattern_hist: [16]TrackerRow = @splat(.{}),
    pattern_head: usize = 0,
    pattern_row_counter: u8 = 0,
    pattern_accum: f32 = 0.0,
    last_override_row: u8 = 255,
    detected_bpm: u16 = 128,
    tracker_pattern: u8 = 0,

    // Scratch FFT buffers
    fft_re: [FFT_SIZE]f32 = @splat(0.0),
    fft_im: [FFT_SIZE]f32 = @splat(0.0),
    hann: [FFT_SIZE]f32 = @splat(0.0),
    fft_mag: [FFT_SIZE / 2]f32 = @splat(0.0),

    pub fn init() Analyzer {
        var a = Analyzer{};
        for (0..FFT_SIZE) |i| {
            const x = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(FFT_SIZE - 1));
            a.hann[i] = 0.5 * (1.0 - @cos(2.0 * math.pi * x));
        }
        for (0..NUM_TRACKER_CH) |c| {
            a.tracker_ch[c].name = BAND_NAMES[c];
        }
        return a;
    }

    pub fn pushSamples(self: *Analyzer, left: []const f32, right: []const f32) void {
        var pos = self.write_pos.load(.monotonic);
        const n = @min(left.len, right.len);
        for (0..n) |i| {
            self.ring_l[pos] = left[i];
            self.ring_r[pos] = right[i];
            pos = (pos + 1) & (RING_SIZE - 1);
        }
        self.write_pos.store(pos, .release);
    }

    pub fn clear(self: *Analyzer) void {
        @memset(&self.ring_l, 0.0);
        @memset(&self.ring_r, 0.0);
        self.agc_env = 0.65;
    }

    /// Studio IEC-style non-linear dB-to-bar mapping matching the VU Bridge ruler ticks:
    /// -48->0.00, -36->0.25, -24->0.50, -12->0.68, -6->0.83, -3->0.92, 0->1.00
    fn dbToVuNorm(db_in: f32) f32 {
        const db = std.math.clamp(db_in, -48.0, 0.0);
        if (db <= -24.0) {
            return (db + 48.0) / 48.0; // -48..24 -> 0.00..0.50
        } else if (db <= -12.0) {
            return 0.50 + ((db + 24.0) / 12.0) * 0.18; // -24..-12 -> 0.50..0.68
        } else if (db <= -6.0) {
            return 0.68 + ((db + 12.0) / 6.0) * 0.15; // -12..-6 -> 0.68..0.83
        } else if (db <= -3.0) {
            return 0.83 + ((db + 6.0) / 3.0) * 0.09; // -6..-3 -> 0.83..0.92
        } else {
            return 0.92 + ((db + 3.0) / 3.0) * 0.08; // -3..0 -> 0.92..1.00
        }
    }

    pub fn update(self: *Analyzer, dt_in: f32, is_playing: bool, override: ?TrackerLiveOverride) void {
        const dt = std.math.clamp(dt_in, 0.004, 0.08);
        const wp = self.write_pos.load(.acquire);

        // Extract latest 1024 stereo samples
        var tmp_l: [FFT_SIZE]f32 = undefined;
        var tmp_r: [FFT_SIZE]f32 = undefined;
        var sum_l2: f32 = 0.0;
        var sum_r2: f32 = 0.0;
        var sum_lr: f32 = 0.0;
        var max_l: f32 = 0.0;
        var max_r: f32 = 0.0;

        for (0..FFT_SIZE) |i| {
            const idx = (wp + RING_SIZE - FFT_SIZE + i) & (RING_SIZE - 1);
            const sl = if (is_playing) self.ring_l[idx] else 0.0;
            const sr = if (is_playing) self.ring_r[idx] else 0.0;
            tmp_l[i] = sl;
            tmp_r[i] = sr;
            sum_l2 += sl * sl;
            sum_r2 += sr * sr;
            sum_lr += sl * sr;
            max_l = @max(max_l, @abs(sl));
            max_r = @max(max_r, @abs(sr));
            const mono = 0.5 * (sl + sr);
            self.fft_re[i] = mono * self.hann[i];
            self.fft_im[i] = 0.0;
        }

        // Triggered oscilloscope capture (rising zero-crossing in first 512 samples)
        var trig: usize = 0;
        for (1..512) |i| {
            const m0 = tmp_l[i - 1] + tmp_r[i - 1];
            const m1 = tmp_l[i] + tmp_r[i];
            if (m0 <= 0.0 and m1 > 0.0) {
                trig = i;
                break;
            }
        }
        for (0..512) |i| {
            self.scope_l[i] = tmp_l[trig + i];
            self.scope_r[i] = tmp_r[trig + i];
        }

        // Adaptive reference gain so quiet MIDI/chiptune tracks AND loud mastered tracks
        // use the full VU & FFT headroom naturally without flatlining or pumping silence
        const frame_peak = @max(max_l, max_r);
        if (is_playing and frame_peak > 0.03) {
            const agc_rate = if (frame_peak > self.agc_env) (1.0 - @exp(-dt * 5.0)) else (1.0 - @exp(-dt * 0.28));
            self.agc_env = std.math.clamp(self.agc_env + (frame_peak - self.agc_env) * agc_rate, 0.28, 0.98);
        }
        const meter_gain = std.math.clamp(0.98 / @max(0.30, self.agc_env), 1.0, 2.6);

        // RMS + True-Peak Studio VU meters calibrated so peaks cleanly kiss 0.0 dB!
        const rms_l = @sqrt(sum_l2 / @as(f32, FFT_SIZE));
        const rms_r = @sqrt(sum_r2 / @as(f32, FFT_SIZE));
        const cal_l = @min(1.0, @max(max_l, rms_l * 1.65) * meter_gain);
        const cal_r = @min(1.0, @max(max_r, rms_r * 1.65) * meter_gain);

        const target_db_l = if (cal_l > 1e-5) std.math.clamp(20.0 * math.log10(cal_l), -48.0, 0.0) else -48.0;
        const target_db_r = if (cal_r > 1e-5) std.math.clamp(20.0 * math.log10(cal_r), -48.0, 0.0) else -48.0;
        const norm_l = dbToVuNorm(target_db_l);
        const norm_r = dbToVuNorm(target_db_r);

        const attack = 1.0 - @exp(-dt * 42.0);
        const release = 1.0 - @exp(-dt * 10.0);
        self.vu_l += (norm_l - self.vu_l) * (if (norm_l > self.vu_l) attack else release);
        self.vu_r += (norm_r - self.vu_r) * (if (norm_r > self.vu_r) attack else release);
        self.db_l += (target_db_l - self.db_l) * (if (target_db_l > self.db_l) attack else release);
        self.db_r += (target_db_r - self.db_r) * (if (target_db_r > self.db_r) attack else release);

        // Floating peak hold LEDs
        if (self.vu_l >= self.peak_l) {
            self.peak_l = self.vu_l;
            self.peak_hold_l = 0.55;
        } else if (self.peak_hold_l > 0.0) {
            self.peak_hold_l -= dt;
        } else {
            self.peak_l = @max(0.0, self.peak_l - dt * 0.45);
        }

        if (self.vu_r >= self.peak_r) {
            self.peak_r = self.vu_r;
            self.peak_hold_r = 0.55;
        } else if (self.peak_hold_r > 0.0) {
            self.peak_hold_r -= dt;
        } else {
            self.peak_r = @max(0.0, self.peak_r - dt * 0.45);
        }

        // Stereo phase correlation
        const denom = @sqrt(sum_l2 * sum_r2);
        const target_corr = if (denom > 1e-6) std.math.clamp(sum_lr / denom, -1.0, 1.0) else 0.0;
        self.phase_corr += (target_corr - self.phase_corr) * (1.0 - @exp(-dt * 12.0));

        // Run real Radix-2 Cooley-Tukey FFT (4.0/N compensates for Hann window coherent gain of 0.5)
        fftRadix2(&self.fft_re, &self.fft_im);

        const inv_n = (4.0 / @as(f32, FFT_SIZE)) * meter_gain;
        for (0..FFT_SIZE / 2) |k| {
            const re = self.fft_re[k];
            const im = self.fft_im[k];
            self.fft_mag[k] = @sqrt(re * re + im * im) * inv_n;
        }

        // Map 512 bins to 32 logarithmic bars (35 Hz .. 16500 Hz)
        const min_freq: f32 = 35.0;
        const max_freq: f32 = 16500.0;
        const bin_hz = SAMPLE_RATE / @as(f32, FFT_SIZE);
        const log_ratio = math.log(f32, math.e, max_freq / min_freq);

        for (0..NUM_SPECTRUM_BARS) |b| {
            const t0 = @as(f32, @floatFromInt(b)) / @as(f32, NUM_SPECTRUM_BARS);
            const t1 = @as(f32, @floatFromInt(b + 1)) / @as(f32, NUM_SPECTRUM_BARS);
            const f0 = min_freq * @exp(log_ratio * t0);
            const f1 = min_freq * @exp(log_ratio * t1);

            const k0: usize = std.math.clamp(@as(usize, @intFromFloat(f0 / bin_hz)), 1, FFT_SIZE / 2 - 1);
            const k1: usize = std.math.clamp(@max(k0 + 1, @as(usize, @intFromFloat(f1 / bin_hz)) + 1), k0 + 1, FFT_SIZE / 2);

            var peak_bin_mag: f32 = 0.0;
            var sum_sq: f32 = 0.0;
            for (k0..k1) |k| {
                const m = self.fft_mag[k];
                peak_bin_mag = @max(peak_bin_mag, m);
                sum_sq += m * m;
            }
            const energy_mag = @sqrt(sum_sq);
            const mag = peak_bin_mag * 0.55 + energy_mag * 0.45;

            // Perceptual high-frequency tilt + Winamp punchy 42 dB dynamic window
            const tilt_db = t0 * 10.5;
            const db = if (mag > 1e-6) (20.0 * math.log10(mag) + 46.0 + tilt_db) else 0.0;
            const target = std.math.clamp(db / 40.0, 0.0, 1.0);

            const bar_atk = 1.0 - @exp(-dt * 44.0);
            const bar_rel = 1.0 - @exp(-dt * 12.0);
            self.bars[b] += (target - self.bars[b]) * (if (target > self.bars[b]) bar_atk else bar_rel);

            // Winamp-style floating peak dots with gravity
            if (self.bars[b] >= self.bar_peaks[b]) {
                self.bar_peaks[b] = self.bars[b];
                self.bar_peak_vel[b] = 0.0;
            } else {
                self.bar_peak_vel[b] += dt * 1.45;
                self.bar_peaks[b] = @max(self.bars[b], self.bar_peaks[b] - self.bar_peak_vel[b] * dt);
            }
        }

        // Waterfall spectrogram history (~20 Hz scroll)
        self.waterfall_accum += dt;
        if (self.waterfall_accum >= 0.045) {
            self.waterfall_accum = 0.0;
            self.waterfall_head = (self.waterfall_head + 1) % WATERFALL_ROWS;
            self.waterfall[self.waterfall_head] = self.bars;
        }

        // Update 8-channel AdTracker / RAD matrix
        if (override) |ov| {
            if (ov.valid) {
                self.detected_bpm = ov.bpm;
                self.tracker_pattern = ov.pattern;
                for (0..NUM_TRACKER_CH) |c| {
                    self.tracker_ch[c].name = ov.ch_names[c];
                    const target = std.math.clamp(ov.ch_level[c], 0.0, 1.0);
                    self.tracker_ch[c].level += (target - self.tracker_ch[c].level) * (if (target > self.tracker_ch[c].level) attack else release);
                    if (self.tracker_ch[c].level > self.tracker_ch[c].peak) {
                        self.tracker_ch[c].peak = self.tracker_ch[c].level;
                    } else {
                        self.tracker_ch[c].peak = @max(0.0, self.tracker_ch[c].peak - dt * 0.55);
                    }
                    self.tracker_ch[c].note_str = ov.ch_notes[c];
                    self.tracker_ch[c].inst = ov.ch_inst[c];
                    self.tracker_ch[c].vol_hex = @intFromFloat(std.math.clamp(self.tracker_ch[c].level * 64.0, 0.0, 64.0));
                    self.tracker_ch[c].active = self.tracker_ch[c].level > 0.04;
                }
                if (is_playing and ov.row != self.last_override_row) {
                    self.last_override_row = ov.row;
                    self.pattern_head = (self.pattern_head + 1) % 16;
                    var row_data = TrackerRow{ .row_num = ov.row };
                    for (0..NUM_TRACKER_CH) |c| {
                        row_data.notes[c] = ov.ch_notes[c];
                        row_data.vols[c] = self.tracker_ch[c].vol_hex;
                    }
                    self.pattern_hist[self.pattern_head] = row_data;
                }
                return;
            }
        }

        // FFT-derived AdTracker channel matrix for external audio files (MP3/FLAC/OGG/MOD/XM...)
        const ch_freq_edges = [NUM_TRACKER_CH + 1]f32{ 30, 95, 220, 480, 1100, 2400, 5000, 9500, 17000 };
        for (0..NUM_TRACKER_CH) |c| {
            self.tracker_ch[c].name = BAND_NAMES[c];
            const k0: usize = std.math.clamp(@as(usize, @intFromFloat(ch_freq_edges[c] / bin_hz)), 1, FFT_SIZE / 2 - 1);
            const k1: usize = std.math.clamp(@max(k0 + 1, @as(usize, @intFromFloat(ch_freq_edges[c + 1] / bin_hz))), k0 + 1, FFT_SIZE / 2);

            var best_k: usize = k0;
            var best_m: f32 = 0.0;
            for (k0..k1) |k| {
                if (self.fft_mag[k] > best_m) {
                    best_m = self.fft_mag[k];
                    best_k = k;
                }
            }

            // Use corresponding spectrum bars average for crisp level
            var b_sum: f32 = 0.0;
            for (0..4) |j| b_sum += self.bars[c * 4 + j];
            const lvl = std.math.clamp(b_sum * 0.25 * 1.15, 0.0, 1.0);
            self.tracker_ch[c].level = lvl;
            if (lvl > self.tracker_ch[c].peak) {
                self.tracker_ch[c].peak = lvl;
            } else {
                self.tracker_ch[c].peak = @max(0.0, self.tracker_ch[c].peak - dt * 0.55);
            }
            self.tracker_ch[c].active = lvl > 0.14;
            self.tracker_ch[c].inst = @intCast(c + 1);
            self.tracker_ch[c].vol_hex = @intFromFloat(std.math.clamp(lvl * 64.0, 0.0, 64.0));
            if (lvl > 0.18) {
                const f_peak = @as(f32, @floatFromInt(best_k)) * bin_hz;
                self.tracker_ch[c].note_str = freqToNoteStr(f_peak);
            } else {
                self.tracker_ch[c].note_str = .{ '-', '-', '-' };
            }
        }

        if (is_playing) {
            self.pattern_accum += dt;
            if (self.pattern_accum >= 0.115) {
                self.pattern_accum = 0.0;
                self.pattern_row_counter = (self.pattern_row_counter + 1) & 0x3F;
                if (self.pattern_row_counter == 0) {
                    self.tracker_pattern = (self.tracker_pattern + 1) & 0x1F;
                }
                self.pattern_head = (self.pattern_head + 1) % 16;
                var row_data = TrackerRow{ .row_num = self.pattern_row_counter };
                for (0..NUM_TRACKER_CH) |c| {
                    row_data.notes[c] = self.tracker_ch[c].note_str;
                    row_data.vols[c] = self.tracker_ch[c].vol_hex;
                }
                self.pattern_hist[self.pattern_head] = row_data;
            }
        }
    }
};

/// In-place Radix-2 Cooley-Tukey FFT
pub fn fftRadix2(re: []f32, im: []f32) void {
    const n = re.len;
    if (n <= 1) return;

    // Bit-reversal permutation
    var j: usize = 0;
    for (1..n) |i| {
        var bit = n >> 1;
        while ((j & bit) != 0) {
            j ^= bit;
            bit >>= 1;
        }
        j ^= bit;
        if (i < j) {
            std.mem.swap(f32, &re[i], &re[j]);
            std.mem.swap(f32, &im[i], &im[j]);
        }
    }

    // Butterfly stages
    var len: usize = 2;
    while (len <= n) : (len <<= 1) {
        const ang = -2.0 * math.pi / @as(f32, @floatFromInt(len));
        const wlen_re = @cos(ang);
        const wlen_im = @sin(ang);
        const half = len >> 1;

        var i: usize = 0;
        while (i < n) : (i += len) {
            var w_re: f32 = 1.0;
            var w_im: f32 = 0.0;
            for (0..half) |k| {
                const u_re = re[i + k];
                const u_im = im[i + k];
                const v_re = re[i + k + half] * w_re - im[i + k + half] * w_im;
                const v_im = re[i + k + half] * w_im + im[i + k + half] * w_re;
                re[i + k] = u_re + v_re;
                im[i + k] = u_im + v_im;
                re[i + k + half] = u_re - v_re;
                im[i + k + half] = u_im - v_im;

                const next_w_re = w_re * wlen_re - w_im * wlen_im;
                w_im = w_re * wlen_im + w_im * wlen_re;
                w_re = next_w_re;
            }
        }
    }
}

test "fft detects 1000Hz sine peak" {
    var re: [FFT_SIZE]f32 = undefined;
    var im: [FFT_SIZE]f32 = @splat(0.0);
    for (0..FFT_SIZE) |i| {
        const t = @as(f32, @floatFromInt(i)) / SAMPLE_RATE;
        re[i] = @sin(2.0 * math.pi * 1000.0 * t);
    }
    fftRadix2(&re, &im);
    var best_k: usize = 0;
    var best_m: f32 = 0;
    for (1..FFT_SIZE / 2) |k| {
        const m = @sqrt(re[k] * re[k] + im[k] * im[k]);
        if (m > best_m) {
            best_m = m;
            best_k = k;
        }
    }
    const peak_hz = @as(f32, @floatFromInt(best_k)) * (SAMPLE_RATE / @as(f32, FFT_SIZE));
    try std.testing.expect(@abs(peak_hz - 1000.0) < 50.0);
}

test "graphic eq boosts target band" {
    var eq = GraphicEq.init();
    eq.setBand(4, 9.0); // 1000 Hz +9dB
    eq.recompute();
    const g1k = eq.evaluateCurveDb(1000.0);
    const g60 = eq.evaluateCurveDb(60.0);
    try std.testing.expect(g1k > 7.5);
    try std.testing.expect(@abs(g60) < 1.0);
}

test "VU meters and FFT spectrum reach top headroom on music-level signal" {
    var a = Analyzer.init();
    var buf_l: [1024]f32 = undefined;
    var buf_r: [1024]f32 = undefined;
    // Typical mastered / synth peak amplitude (~0.55 = -5.2 dBFS)
    for (0..1024) |i| {
        const t = @as(f32, @floatFromInt(i)) / SAMPLE_RATE;
        const s = 0.35 * @sin(2.0 * math.pi * 120.0 * t) + 0.25 * @sin(2.0 * math.pi * 1200.0 * t);
        buf_l[i] = s;
        buf_r[i] = s;
    }
    for (0..12) |_| {
        a.pushSamples(&buf_l, &buf_r);
        a.update(0.016, true, null);
    }
    try std.testing.expect(a.vu_l > 0.88);
    try std.testing.expect(a.vu_r > 0.88);
    var max_bar: f32 = 0.0;
    for (a.bars) |b| max_bar = @max(max_bar, b);
    try std.testing.expect(max_bar > 0.90);
}
