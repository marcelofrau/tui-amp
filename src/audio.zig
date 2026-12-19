const std = @import("std");
const builtin = @import("builtin");
const dsp = @import("dsp.zig");
const synth = @import("synth.zig");
const midi = @import("midi.zig");
const formats = @import("formats.zig");
const term_mod = @import("term.zig");

const is_windows = (builtin.os.tag == .windows);

const win_audio = if (is_windows) struct {
    pub const HANDLE = ?*anyopaque;
    pub const HWAVEOUT = ?*anyopaque;
    pub const MMRESULT = u32;
    pub const DWORD = u32;
    pub const WORD = u16;
    pub const UINT = u32;
    pub const BOOL = i32;

    pub const WAVE_MAPPER: UINT = 0xFFFFFFFF;
    pub const WAVE_FORMAT_PCM: WORD = 1;
    pub const CALLBACK_EVENT: DWORD = 0x00050000;
    pub const WHDR_DONE: DWORD = 0x00000001;
    pub const WHDR_PREPARED: DWORD = 0x00000002;

    pub const WAVEFORMATEX = extern struct {
        wFormatTag: WORD,
        nChannels: WORD,
        nSamplesPerSec: DWORD,
        nAvgBytesPerSec: DWORD,
        nBlockAlign: WORD,
        wBitsPerSample: WORD,
        cbSize: WORD,
    };

    pub const WAVEHDR = extern struct {
        lpData: [*]u8,
        dwBufferLength: DWORD,
        dwBytesRecorded: DWORD,
        dwUser: usize,
        dwFlags: DWORD,
        dwLoops: DWORD,
        lpNext: ?*WAVEHDR,
        reserved: usize,
    };

    pub extern "winmm" fn waveOutOpen(
        phwo: *HWAVEOUT,
        uDeviceID: UINT,
        pwfx: *const WAVEFORMATEX,
        dwCallback: usize,
        dwInstance: usize,
        fdwOpen: DWORD,
    ) callconv(.winapi) MMRESULT;

    pub extern "winmm" fn waveOutPrepareHeader(hwo: HWAVEOUT, pwh: *WAVEHDR, cbwh: UINT) callconv(.winapi) MMRESULT;
    pub extern "winmm" fn waveOutUnprepareHeader(hwo: HWAVEOUT, pwh: *WAVEHDR, cbwh: UINT) callconv(.winapi) MMRESULT;
    pub extern "winmm" fn waveOutWrite(hwo: HWAVEOUT, pwh: *WAVEHDR, cbwh: UINT) callconv(.winapi) MMRESULT;
    pub extern "winmm" fn waveOutReset(hwo: HWAVEOUT) callconv(.winapi) MMRESULT;
    pub extern "winmm" fn waveOutClose(hwo: HWAVEOUT) callconv(.winapi) MMRESULT;

    pub extern "kernel32" fn CreateEventW(lpEventAttributes: ?*anyopaque, bManualReset: BOOL, bInitialState: BOOL, lpName: ?[*:0]const u16) callconv(.winapi) HANDLE;
    pub extern "kernel32" fn CloseHandle(hObject: HANDLE) callconv(.winapi) BOOL;
    pub extern "kernel32" fn WaitForSingleObject(hHandle: HANDLE, dwMilliseconds: DWORD) callconv(.winapi) DWORD;
    pub extern "kernel32" fn SetEvent(hEvent: HANDLE) callconv(.winapi) BOOL;
} else struct {
    pub const HANDLE = void;
    pub const HWAVEOUT = void;
    pub const WAVEHDR = struct { dwFlags: u32 = 0 };
};

pub const PlayState = enum(u8) {
    stopped = 0,
    playing = 1,
    paused = 2,
};

pub const DecoderBackend = enum(u8) {
    ffmpeg_raw, // raw s16le 44100 Hz stereo
    wav_stream, // WAV-headered PCM (vgmstream-cli / zxtune123 / timidity / sidplayfp) with on-the-fly resampler
};

pub const TrackMeta = struct {
    title: ?[]u8 = null,
    artist: ?[]u8 = null,
    album: ?[]u8 = null,
    codec: [8]u8 = .{ 'A', 'U', 'D', 0, 0, 0, 0, 0 },
    codec_len: usize = 3,
    duration_sec: f64 = 0.0,
    bitrate_kbps: u32 = 0,
    sample_rate: u32 = 44100,

    pub fn deinit(self: *TrackMeta, gpa: std.mem.Allocator) void {
        if (self.title) |s| gpa.free(s);
        if (self.artist) |s| gpa.free(s);
        if (self.album) |s| gpa.free(s);
    }

    pub fn codecSlice(self: *const TrackMeta) []const u8 {
        return self.codec[0..self.codec_len];
    }
};

const NUM_BUFFERS: usize = 4;
const FRAMES_PER_BUF: usize = 1024;
const BYTES_PER_BUF: usize = FRAMES_PER_BUF * 4;

const CommandTag = enum {
    none,
    play_file,
    play_demo,
    seek,
    change_subsong,
    stop,
    quit,
};

pub const AudioEngine = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    eq: *dsp.GraphicEq,
    analyzer: *dsp.Analyzer,

    thread: ?std.Thread = null,
    running: std.atomic.Value(bool) = .init(false),

    // Shared atomic playback controls & telemetry
    play_state: std.atomic.Value(u8) = .init(@intFromEnum(PlayState.stopped)),
    position_ms: std.atomic.Value(u64) = .init(0),
    track_ended: std.atomic.Value(bool) = .init(false),
    volume_pct: std.atomic.Value(u32) = .init(82),
    balance_i: std.atomic.Value(i32) = .init(0),
    muted: std.atomic.Value(bool) = .init(false),
    is_demo_active: std.atomic.Value(bool) = .init(false),
    is_midi_active: std.atomic.Value(bool) = .init(false),
    midi_engine: std.atomic.Value(u8) = .init(@intFromEnum(midi.MidiEngine.opl3_sb16)),
    subsong_idx: std.atomic.Value(u32) = .init(0),

    // Command & snapshot mutex
    mutex: std.Io.Mutex = .init,
    cmd_tag: CommandTag = .none,
    cmd_path_buf: [std.fs.max_path_bytes]u8 = undefined,
    cmd_path_len: usize = 0,
    cmd_demo_idx: usize = 0,
    cmd_seek_sec: f64 = 0.0,
    cmd_subsong: u32 = 0,
    last_error_buf: [144]u8 = @splat(0),
    last_error_len: usize = 0,
    active_backend_buf: [24]u8 = @splat(0),
    active_backend_len: usize = 0,

    // Shared tracker snapshot from built-in synth
    synth_snapshot: dsp.TrackerLiveOverride = .{},

    // Active audio source state (owned by audio thread)
    current_path_buf: [std.fs.max_path_bytes]u8 = undefined,
    current_path_len: usize = 0,
    current_demo_idx: usize = 0,
    current_is_demo: bool = false,
    current_is_midi: bool = false,
    current_subsong: u32 = 0,
    samples_played_from_start: u64 = 0,
    seek_base_samples: u64 = 0,
    fm: synth.FmSynth = synth.FmSynth.init(0),
    midi_player: ?midi.MidiPlayer = null,
    decoder_child: ?std.process.Child = null,
    decoder_backend: DecoderBackend = .ffmpeg_raw,

    // WAV stream resampler state (used for vgmstream-cli / zxtune123 / timidity / sidplayfp)
    wav_channels: u16 = 2,
    wav_sample_rate: u32 = 44100,
    wav_bits: u16 = 16,
    wav_src_l: [2048]f32 = @splat(0.0),
    wav_src_r: [2048]f32 = @splat(0.0),
    wav_src_count: usize = 0,
    wav_src_pos: f64 = 0.0,

    // Audio output buffers & OS handles
    pcm_bufs: [NUM_BUFFERS][BYTES_PER_BUF]u8 = undefined,
    headers: if (is_windows) [NUM_BUFFERS]win_audio.WAVEHDR else void = if (is_windows) undefined else {},
    hwo: if (is_windows) win_audio.HWAVEOUT else void = if (is_windows) null else {},
    event_handle: if (is_windows) win_audio.HANDLE else void = if (is_windows) null else {},
    posix_sink: ?std.process.Child = null,
    posix_sink_idx: usize = 0,
    posix_sink_good_writes: u32 = 0,
    posix_sink_exhausted: bool = false,
    posix_last_write_ok: bool = false,

    pub fn init(gpa: std.mem.Allocator, io: std.Io, eq: *dsp.GraphicEq, analyzer: *dsp.Analyzer) !*AudioEngine {
        const self = try gpa.create(AudioEngine);
        self.* = AudioEngine{
            .gpa = gpa,
            .io = io,
            .eq = eq,
            .analyzer = analyzer,
        };
        return self;
    }

    pub fn start(self: *AudioEngine) !void {
        self.running.store(true, .release);
        self.thread = try std.Thread.spawn(.{}, audioThreadMain, .{self});
    }

    fn wakeAudioThread(self: *AudioEngine) void {
        if (comptime is_windows) {
            if (self.event_handle) |ev| _ = win_audio.SetEvent(ev);
        }
    }

    pub fn deinit(self: *AudioEngine) void {
        self.sendSimpleCmd(.quit);
        self.running.store(false, .release);
        self.wakeAudioThread();
        if (self.thread) |th| th.join();
        self.gpa.destroy(self);
    }

    fn sendSimpleCmd(self: *AudioEngine, tag: CommandTag) void {
        self.mutex.lockUncancelable(self.io);
        self.cmd_tag = tag;
        self.mutex.unlock(self.io);
        self.wakeAudioThread();
    }

    pub fn playFile(self: *AudioEngine, path: []const u8, start_sec: f64) void {
        self.mutex.lockUncancelable(self.io);
        const n = @min(path.len, self.cmd_path_buf.len);
        @memcpy(self.cmd_path_buf[0..n], path[0..n]);
        self.cmd_path_len = n;
        self.cmd_seek_sec = @max(0.0, start_sec);
        self.cmd_subsong = 0;
        self.cmd_tag = .play_file;
        self.last_error_len = 0;
        self.mutex.unlock(self.io);
        self.subsong_idx.store(0, .release);
        self.track_ended.store(false, .release);
        self.play_state.store(@intFromEnum(PlayState.playing), .release);
        self.wakeAudioThread();
    }

    pub fn playDemo(self: *AudioEngine, demo_idx: usize, start_sec: f64) void {
        self.mutex.lockUncancelable(self.io);
        self.cmd_demo_idx = demo_idx % synth.DEMO_SONGS.len;
        self.cmd_seek_sec = @max(0.0, start_sec);
        self.cmd_tag = .play_demo;
        self.last_error_len = 0;
        self.mutex.unlock(self.io);
        self.subsong_idx.store(0, .release);
        self.track_ended.store(false, .release);
        self.play_state.store(@intFromEnum(PlayState.playing), .release);
        self.wakeAudioThread();
    }

    pub fn seekTo(self: *AudioEngine, sec: f64) void {
        self.mutex.lockUncancelable(self.io);
        self.cmd_seek_sec = @max(0.0, sec);
        self.cmd_tag = .seek;
        self.mutex.unlock(self.io);
        self.track_ended.store(false, .release);
        self.wakeAudioThread();
    }

    pub fn setSubsong(self: *AudioEngine, sub: u32) void {
        self.mutex.lockUncancelable(self.io);
        self.cmd_subsong = sub;
        self.cmd_tag = .change_subsong;
        self.last_error_len = 0;
        self.mutex.unlock(self.io);
        self.subsong_idx.store(sub, .release);
        self.track_ended.store(false, .release);
        self.play_state.store(@intFromEnum(PlayState.playing), .release);
        self.wakeAudioThread();
    }

    pub fn getSubsong(self: *AudioEngine) u32 {
        return self.subsong_idx.load(.acquire);
    }

    pub fn getMidiEngine(self: *AudioEngine) midi.MidiEngine {
        return midi.MidiEngine.fromInt(self.midi_engine.load(.acquire));
    }

    pub fn setMidiEngine(self: *AudioEngine, eng: midi.MidiEngine) void {
        const prev = self.getMidiEngine();
        self.midi_engine.store(@intFromEnum(eng), .release);
        if (self.is_midi_active.load(.acquire)) {
            self.setBackendLabel(eng.badge());
            // Switching to/from External TiMidity requires reloading the MIDI stream at current position
            if ((prev == .external_sf) != (eng == .external_sf)) {
                self.seekTo(self.getPositionSec());
            }
        }
    }

    pub fn isMidiPlaying(self: *AudioEngine) bool {
        return self.is_midi_active.load(.acquire);
    }

    pub fn togglePause(self: *AudioEngine) void {
        const cur: PlayState = @enumFromInt(self.play_state.load(.acquire));
        switch (cur) {
            .playing => self.play_state.store(@intFromEnum(PlayState.paused), .release),
            .paused => self.play_state.store(@intFromEnum(PlayState.playing), .release),
            .stopped => {},
        }
        self.wakeAudioThread();
    }

    pub fn pause(self: *AudioEngine) void {
        const cur: PlayState = @enumFromInt(self.play_state.load(.acquire));
        if (cur == .playing) {
            self.play_state.store(@intFromEnum(PlayState.paused), .release);
        }
    }

    pub fn resumePlayback(self: *AudioEngine) void {
        const cur: PlayState = @enumFromInt(self.play_state.load(.acquire));
        if (cur == .paused) {
            self.play_state.store(@intFromEnum(PlayState.playing), .release);
            self.wakeAudioThread();
        }
    }

    pub fn stop(self: *AudioEngine) void {
        self.play_state.store(@intFromEnum(PlayState.stopped), .release);
        self.position_ms.store(0, .release);
        self.sendSimpleCmd(.stop);
    }

    pub fn getState(self: *AudioEngine) PlayState {
        return @enumFromInt(self.play_state.load(.acquire));
    }

    pub fn getPositionSec(self: *AudioEngine) f64 {
        return @as(f64, @floatFromInt(self.position_ms.load(.acquire))) / 1000.0;
    }

    pub fn takeTrackEnded(self: *AudioEngine) bool {
        return self.track_ended.swap(false, .acq_rel);
    }

    pub fn getVolume(self: *AudioEngine) u32 {
        return self.volume_pct.load(.acquire);
    }

    pub fn setVolume(self: *AudioEngine, pct: i32) void {
        self.volume_pct.store(@intCast(std.math.clamp(pct, 0, 100)), .release);
    }

    pub fn getBalance(self: *AudioEngine) i32 {
        return self.balance_i.load(.acquire);
    }

    pub fn setBalance(self: *AudioEngine, bal: i32) void {
        self.balance_i.store(std.math.clamp(bal, -100, 100), .release);
    }

    pub fn toggleMute(self: *AudioEngine) void {
        const m = self.muted.load(.acquire);
        self.muted.store(!m, .release);
    }

    pub fn isMuted(self: *AudioEngine) bool {
        return self.muted.load(.acquire);
    }

    pub fn getTrackerSnapshot(self: *AudioEngine) ?dsp.TrackerLiveOverride {
        if (!self.is_demo_active.load(.acquire)) return null;
        self.mutex.lockUncancelable(self.io);
        const snap = self.synth_snapshot;
        self.mutex.unlock(self.io);
        return snap;
    }

    pub fn getLastError(self: *AudioEngine, out: []u8) []const u8 {
        self.mutex.lockUncancelable(self.io);
        const n = @min(self.last_error_len, out.len);
        @memcpy(out[0..n], self.last_error_buf[0..n]);
        self.mutex.unlock(self.io);
        return out[0..n];
    }

    pub fn getActiveBackend(self: *AudioEngine, out: []u8) []const u8 {
        self.mutex.lockUncancelable(self.io);
        const n = @min(self.active_backend_len, out.len);
        @memcpy(out[0..n], self.active_backend_buf[0..n]);
        self.mutex.unlock(self.io);
        return out[0..n];
    }

    fn setErrorMsg(self: *AudioEngine, msg: []const u8) void {
        self.mutex.lockUncancelable(self.io);
        const n = @min(msg.len, self.last_error_buf.len);
        @memcpy(self.last_error_buf[0..n], msg[0..n]);
        self.last_error_len = n;
        self.mutex.unlock(self.io);
    }

    fn setBackendLabel(self: *AudioEngine, label: []const u8) void {
        self.mutex.lockUncancelable(self.io);
        const n = @min(label.len, self.active_backend_buf.len);
        @memcpy(self.active_backend_buf[0..n], label[0..n]);
        self.active_backend_len = n;
        self.mutex.unlock(self.io);
    }

    fn killDecoder(self: *AudioEngine) void {
        if (self.decoder_child) |*child| {
            child.kill(self.io);
            self.decoder_child = null;
        }
        if (self.midi_player) |*mp| {
            mp.deinit();
            self.midi_player = null;
        }
        self.current_is_midi = false;
    }

    fn readPipeExact(self: *AudioEngine, dst: []u8) usize {
        if (self.decoder_child == null) return 0;
        const stdout_file = self.decoder_child.?.stdout orelse return 0;
        var total: usize = 0;
        while (total < dst.len) {
            var slices = [1][]u8{dst[total..]};
            const n = stdout_file.readStreaming(self.io, &slices) catch |err| switch (err) {
                error.EndOfStream => break,
                else => break,
            };
            if (n == 0) break;
            total += n;
        }
        return total;
    }

    /// Parses standard RIFF/WAVE header from stdout pipe of WAV-producing decoders
    fn parseWavHeader(self: *AudioEngine) bool {
        var riff: [12]u8 = undefined;
        if (self.readPipeExact(&riff) < 12) return false;
        if (!std.mem.eql(u8, riff[0..4], "RIFF") or !std.mem.eql(u8, riff[8..12], "WAVE")) return false;

        self.wav_channels = 2;
        self.wav_sample_rate = 44100;
        self.wav_bits = 16;

        var guard: usize = 0;
        while (guard < 32) : (guard += 1) {
            var chdr: [8]u8 = undefined;
            if (self.readPipeExact(&chdr) < 8) return false;
            const csize: u32 = std.mem.readInt(u32, chdr[4..8], .little);
            if (std.mem.eql(u8, chdr[0..4], "fmt ")) {
                if (csize < 16 or csize > 4096) return false;
                var fbuf: [64]u8 = undefined;
                const to_read = @min(csize, fbuf.len);
                if (self.readPipeExact(fbuf[0..to_read]) < to_read) return false;
                self.wav_channels = std.mem.readInt(u16, fbuf[2..4], .little);
                self.wav_sample_rate = std.mem.readInt(u32, fbuf[4..8], .little);
                self.wav_bits = std.mem.readInt(u16, fbuf[14..16], .little);
                if (self.wav_channels == 0) self.wav_channels = 2;
                if (self.wav_sample_rate < 4000 or self.wav_sample_rate > 384000) self.wav_sample_rate = 44100;
                if (csize > to_read) {
                    var rem = csize - to_read;
                    var skip: [256]u8 = undefined;
                    while (rem > 0) {
                        const chunk = @min(rem, skip.len);
                        if (self.readPipeExact(skip[0..chunk]) < chunk) return false;
                        rem -= @intCast(chunk);
                    }
                }
            } else if (std.mem.eql(u8, chdr[0..4], "data")) {
                return true;
            } else {
                var rem = csize + (csize & 1);
                var skip: [256]u8 = undefined;
                while (rem > 0) {
                    const chunk = @min(rem, skip.len);
                    if (self.readPipeExact(skip[0..chunk]) < chunk) return false;
                    rem -= @intCast(chunk);
                }
            }
        }
        return false;
    }

    fn trySpawnWavBackend(self: *AudioEngine, argv: []const []const u8, label: []const u8, start_sec: f64) bool {
        self.killDecoder();
        const child = std.process.spawn(self.io, .{
            .argv = argv,
            .stdin = .ignore,
            .stdout = .pipe,
            .stderr = .ignore,
            .create_no_window = true,
        }) catch return false;

        self.decoder_child = child;
        if (!self.parseWavHeader()) {
            self.killDecoder();
            return false;
        }
        self.decoder_backend = .wav_stream;
        self.wav_src_count = 0;
        self.wav_src_pos = 0.0;
        self.seek_base_samples = 0;
        self.samples_played_from_start = 0;
        self.setBackendLabel(label);

        // Fast-forward PCM if seeking into a WAV stream
        if (start_sec > 0.2) {
            const bpf: usize = @as(usize, self.wav_channels) * @as(usize, @max(1, self.wav_bits / 8));
            const skip_frames: u64 = @intFromFloat(start_sec * @as(f64, @floatFromInt(self.wav_sample_rate)));
            var rem_bytes: u64 = skip_frames * bpf;
            var discard: [4096]u8 = undefined;
            while (rem_bytes > 0) {
                const chunk: usize = @intCast(@min(rem_bytes, discard.len));
                const n = self.readPipeExact(discard[0..chunk]);
                if (n == 0) break;
                rem_bytes -= n;
            }
            self.seek_base_samples = @intFromFloat(start_sec * 44100.0);
        }
        return true;
    }

    fn trySpawnVgmstream(self: *AudioEngine, path: []const u8, start_sec: f64, subsong: u32) bool {
        var sub_buf: [16]u8 = undefined;
        const sub_s = std.fmt.bufPrint(&sub_buf, "{d}", .{subsong + 1}) catch "1";
        const argv = [_][]const u8{
            "vgmstream-cli",
            "-p",
            "-s",
            sub_s,
            "-l",
            "2.0",
            "-f",
            "5.0",
            path,
        };
        return self.trySpawnWavBackend(&argv, "VGMSTREAM", start_sec);
    }

    fn trySpawnZxtune(self: *AudioEngine, path: []const u8, start_sec: f64) bool {
        const argv = [_][]const u8{
            "zxtune123",
            "--silent",
            "--wav=filename=-",
            path,
        };
        return self.trySpawnWavBackend(&argv, "ZXTUNE", start_sec);
    }

    fn trySpawnSidplay(self: *AudioEngine, path: []const u8, start_sec: f64, subsong: u32) bool {
        var sub_buf: [24]u8 = undefined;
        const sub_arg = std.fmt.bufPrint(&sub_buf, "-o{d}", .{subsong + 1}) catch "-o1";
        const argv = [_][]const u8{
            "sidplayfp",
            "-q",
            "-w-",
            "-t180",
            sub_arg,
            path,
        };
        return self.trySpawnWavBackend(&argv, "SIDPLAY", start_sec);
    }

    fn trySpawnTimidity(self: *AudioEngine, path: []const u8, start_sec: f64) bool {
        const argv = [_][]const u8{
            "timidity",
            "-Ow",
            "-o",
            "-",
            path,
        };
        return self.trySpawnWavBackend(&argv, "TIMIDITY", start_sec);
    }

    fn spawnFfmpeg(self: *AudioEngine, path: []const u8, start_sec: f64, subsong: u32, cat: formats.FormatCategory) bool {
        self.killDecoder();
        var ss_buf: [32]u8 = undefined;
        var sub_buf: [16]u8 = undefined;
        const ss_str = std.fmt.bufPrint(&ss_buf, "{d:.3}", .{@max(0.0, start_sec)}) catch "0.000";
        const sub_str = std.fmt.bufPrint(&sub_buf, "{d}", .{subsong}) catch "0";

        var argv_buf: [20][]const u8 = undefined;
        var argc: usize = 0;

        argv_buf[argc] = "ffmpeg";
        argc += 1;
        argv_buf[argc] = "-hide_banner";
        argc += 1;
        argv_buf[argc] = "-loglevel";
        argc += 1;
        argv_buf[argc] = "quiet";
        argc += 1;

        if (start_sec > 0.01) {
            argv_buf[argc] = "-ss";
            argc += 1;
            argv_buf[argc] = ss_str;
            argc += 1;
        }

        // Subsong selection for libgme (NES/GB/PCE/MSX/ZX/Atari) and libopenmpt trackers
        if (cat == .console_gme) {
            argv_buf[argc] = "-track_index";
            argc += 1;
            argv_buf[argc] = sub_str;
            argc += 1;
        } else if (cat == .tracker and subsong > 0) {
            argv_buf[argc] = "-subsong";
            argc += 1;
            argv_buf[argc] = sub_str;
            argc += 1;
        }

        argv_buf[argc] = "-i";
        argc += 1;
        argv_buf[argc] = path;
        argc += 1;
        argv_buf[argc] = "-vn";
        argc += 1;
        argv_buf[argc] = "-f";
        argc += 1;
        argv_buf[argc] = "s16le";
        argc += 1;
        argv_buf[argc] = "-ac";
        argc += 1;
        argv_buf[argc] = "2";
        argc += 1;
        argv_buf[argc] = "-ar";
        argc += 1;
        argv_buf[argc] = "44100";
        argc += 1;
        argv_buf[argc] = "pipe:1";
        argc += 1;

        const child = std.process.spawn(self.io, .{
            .argv = argv_buf[0..argc],
            .stdin = .ignore,
            .stdout = .pipe,
            .stderr = .ignore,
            .create_no_window = true,
        }) catch {
            self.setErrorMsg("Failed to start ffmpeg decoder (check PATH)");
            return false;
        };

        self.decoder_child = child;
        self.decoder_backend = .ffmpeg_raw;
        self.seek_base_samples = @intFromFloat(@max(0.0, start_sec) * 44100.0);
        self.samples_played_from_start = 0;
        const lbl: []const u8 = switch (cat) {
            .console_gme => "FFMPEG/GME",
            .tracker => "OPENMPT",
            else => "FFMPEG",
        };
        self.setBackendLabel(lbl);
        return true;
    }

    /// Smart multi-backend launcher: picks the best available decoder for each platform/format
    fn spawnBestDecoder(self: *AudioEngine, path: []const u8, start_sec: f64, subsong: u32) bool {
        const info = formats.lookup(path);
        const cat: formats.FormatCategory = if (info) |fi| fi.category else .modern_lossy;

        switch (cat) {
            .console_stream => {
                // vgmstream-cli handles 500+ console formats (PS1/PS2/PS3/PSP/N64/GC/Wii/3DS/Switch/DC/Xbox/Wwise/FMOD)
                if (self.trySpawnVgmstream(path, start_sec, subsong)) return true;
                return self.spawnFfmpeg(path, start_sec, subsong, cat);
            },
            .console_emu => {
                // CPU-emulated console rips (PS1 PSF, PS2 PSF2, N64 USF, GBA GSF, NDS 2SF, Saturn SSF)
                if (self.trySpawnZxtune(path, start_sec)) return true;
                if (self.trySpawnVgmstream(path, start_sec, subsong)) return true;
                if (self.spawnFfmpeg(path, start_sec, subsong, cat)) return true;
                self.setErrorMsg("Install zxtune123 in PATH for PS1(.psf)/N64(.usf)/GBA(.gsf)/NDS(.2sf)");
                return false;
            },
            .retro_c64 => {
                if (self.trySpawnSidplay(path, start_sec, subsong)) return true;
                if (self.trySpawnZxtune(path, start_sec)) return true;
                if (self.spawnFfmpeg(path, start_sec, subsong, cat)) return true;
                self.setErrorMsg("Install sidplayfp or zxtune123 in PATH for Commodore 64 .sid");
                return false;
            },
            .retro_adlib => {
                if (self.trySpawnZxtune(path, start_sec)) return true;
                if (self.spawnFfmpeg(path, start_sec, subsong, cat)) return true;
                self.setErrorMsg("Install zxtune123 in PATH for AdLib OPL2 (.rad/.a2m/.dro/.hsc)");
                return false;
            },
            .midi => {
                // Multi-flavor MIDI synth engine (OPL3 SB16 / OPL2 AdLib / Genesis YM2612 / NES 8-Bit / MT-32 / SC-55 / External)
                self.killDecoder();
                const eng = self.getMidiEngine();
                if (eng == .external_sf) {
                    if (self.trySpawnTimidity(path, start_sec)) {
                        self.is_midi_active.store(true, .release);
                        self.setBackendLabel("MIDI:SF2");
                        return true;
                    }
                    self.setErrorMsg("timidity not in PATH — using built-in SC-55 Hi-Fi MIDI engine");
                }
                if (midi.MidiPlayer.loadFile(self.gpa, self.io, path)) |mp_init| {
                    var mp = mp_init;
                    mp.setEngine(eng);
                    if (start_sec > 0.0) mp.seekSeconds(start_sec);
                    self.midi_player = mp;
                    self.current_is_midi = true;
                    self.is_demo_active.store(true, .release);
                    self.is_midi_active.store(true, .release);
                    self.setBackendLabel(if (eng == .external_sf) "MIDI:SC55" else eng.badge());
                    return true;
                } else |_| {}
                // Fallback to external decoders if file is a non-standard MIDI variant
                if (self.trySpawnTimidity(path, start_sec)) return true;
                if (self.spawnFfmpeg(path, start_sec, subsong, cat)) return true;
                self.setErrorMsg("Failed to parse MIDI file (unsupported or corrupted SMF)");
                return false;
            },
            else => {
                return self.spawnFfmpeg(path, start_sec, subsong, cat);
            },
        }
    }

    fn refillWavSource(self: *AudioEngine) bool {
        const ch = @max(@as(u16, 1), self.wav_channels);
        const bytes_per_sample: usize = if (self.wav_bits == 8) 1 else if (self.wav_bits == 24) 3 else 2;
        const bpf: usize = @as(usize, ch) * bytes_per_sample;
        const max_frames: usize = @min(1024, 4096 / @max(1, bpf));
        var raw: [4096]u8 = undefined;
        const n = self.readPipeExact(raw[0 .. max_frames * bpf]);
        const frames = n / @max(1, bpf);
        if (frames == 0) return false;

        for (0..frames) |f| {
            const off = f * bpf;
            const l = decodeSample(raw[off..], bytes_per_sample);
            const r = if (ch >= 2) decodeSample(raw[off + bytes_per_sample ..], bytes_per_sample) else l;
            self.wav_src_l[f] = l;
            self.wav_src_r[f] = r;
        }
        self.wav_src_count = frames;
        self.wav_src_pos = 0.0;
        return true;
    }

    fn decodeSample(bytes: []const u8, bps: usize) f32 {
        return switch (bps) {
            1 => (@as(f32, @floatFromInt(bytes[0])) - 128.0) / 128.0,
            3 => blk: {
                const v_i32: i32 = (@as(i32, bytes[0]) | (@as(i32, bytes[1]) << 8) | (@as(i32, @as(i8, @bitCast(bytes[2]))) << 16));
                break :blk @as(f32, @floatFromInt(v_i32)) / 8388608.0;
            },
            else => blk: {
                const v: i16 = @bitCast([2]u8{ bytes[0], bytes[1] });
                break :blk @as(f32, @floatFromInt(v)) / 32768.0;
            },
        };
    }

    fn readWavResampled(self: *AudioEngine, out_l: []f32, out_r: []f32) usize {
        const step: f64 = @as(f64, @floatFromInt(self.wav_sample_rate)) / 44100.0;
        var produced: usize = 0;
        while (produced < out_l.len) {
            if (self.wav_src_count == 0 or self.wav_src_pos >= @as(f64, @floatFromInt(self.wav_src_count))) {
                if (!self.refillWavSource()) break;
            }
            const idx: usize = @intFromFloat(self.wav_src_pos);
            if (idx >= self.wav_src_count) continue;
            const next_idx = @min(idx + 1, self.wav_src_count - 1);
            const frac: f32 = @floatCast(self.wav_src_pos - @floor(self.wav_src_pos));
            out_l[produced] = self.wav_src_l[idx] + (self.wav_src_l[next_idx] - self.wav_src_l[idx]) * frac;
            out_r[produced] = self.wav_src_r[idx] + (self.wav_src_r[next_idx] - self.wav_src_r[idx]) * frac;
            self.wav_src_pos += step;
            produced += 1;
        }
        return produced;
    }

    fn openAudioOutput(self: *AudioEngine) bool {
        if (comptime is_windows) {
            self.event_handle = win_audio.CreateEventW(null, 0, 0, null);
            var wfx = win_audio.WAVEFORMATEX{
                .wFormatTag = win_audio.WAVE_FORMAT_PCM,
                .nChannels = 2,
                .nSamplesPerSec = 44100,
                .nAvgBytesPerSec = 44100 * 4,
                .nBlockAlign = 4,
                .wBitsPerSample = 16,
                .cbSize = 0,
            };
            const res = win_audio.waveOutOpen(
                &self.hwo,
                win_audio.WAVE_MAPPER,
                &wfx,
                @intFromPtr(self.event_handle),
                0,
                win_audio.CALLBACK_EVENT,
            );
            if (res != 0 or self.hwo == null) {
                self.setErrorMsg("Could not open Windows audio device (waveOutOpen)");
                return false;
            }
            for (0..NUM_BUFFERS) |i| {
                @memset(&self.pcm_bufs[i], 0);
                self.headers[i] = win_audio.WAVEHDR{
                    .lpData = &self.pcm_bufs[i],
                    .dwBufferLength = BYTES_PER_BUF,
                    .dwBytesRecorded = 0,
                    .dwUser = i,
                    .dwFlags = win_audio.WHDR_DONE,
                    .dwLoops = 0,
                    .lpNext = null,
                    .reserved = 0,
                };
                _ = win_audio.waveOutPrepareHeader(self.hwo, &self.headers[i], @sizeOf(win_audio.WAVEHDR));
                self.headers[i].dwFlags |= win_audio.WHDR_DONE;
            }
            return true;
        } else {
            return self.openPosixSink();
        }
    }

    fn posixSinkCandidates() []const []const []const u8 {
        // Order matters: on Linux/WSL, `paplay` works on PulseAudio, WSLg PulseAudio, AND PipeWire (via pipewire-pulse)!
        const linux_sinks = [_][]const []const u8{
            &.{ "paplay", "--raw", "--format=s16le", "--rate=44100", "--channels=2", "--latency-msec=40", "--client-name=tui-amp" },
            &.{ "pw-cat", "--playback", "--raw", "--format", "s16", "--rate", "44100", "--channels", "2", "-" },
            &.{ "aplay", "-q", "-f", "S16_LE", "-r", "44100", "-c", "2", "-" },
            &.{ "ffplay", "-nodisp", "-autoexit", "-loglevel", "quiet", "-f", "s16le", "-ar", "44100", "-ac", "2", "-i", "pipe:0" },
        };
        const macos_sinks = [_][]const []const u8{
            &.{ "ffplay", "-nodisp", "-autoexit", "-loglevel", "quiet", "-f", "s16le", "-ar", "44100", "-ac", "2", "-i", "pipe:0" },
            &.{ "play", "-q", "-t", "raw", "-r", "44100", "-e", "signed-integer", "-b", "16", "-c", "2", "-" },
        };
        return if (builtin.os.tag == .macos) macos_sinks[0..] else linux_sinks[0..];
    }

    fn openPosixSink(self: *AudioEngine) bool {
        if (comptime is_windows) return false;
        self.closePosixSink();

        const candidates = posixSinkCandidates();
        if (self.posix_sink_idx >= candidates.len) {
            self.posix_sink_exhausted = true;
            return false;
        }

        var i = self.posix_sink_idx;
        while (i < candidates.len) : (i += 1) {
            if (std.process.spawn(self.io, .{
                .argv = candidates[i],
                .stdin = .pipe,
                .stdout = .ignore,
                .stderr = .ignore,
            })) |child| {
                self.posix_sink = child;
                self.posix_sink_idx = i;
                self.posix_sink_good_writes = 0;
                self.posix_sink_exhausted = false;
                return true;
            } else |_| {}
        }
        self.posix_sink_idx = candidates.len;
        self.posix_sink_exhausted = true;
        return false;
    }

    fn writePosixBuffer(self: *AudioEngine, dst: []const u8) bool {
        if (comptime is_windows) return false;
        const candidates = posixSinkCandidates();

        var attempts: usize = 0;
        while (attempts <= candidates.len) : (attempts += 1) {
            if (self.posix_sink == null) {
                if (self.posix_sink_exhausted) return false;
                if (!self.openPosixSink()) {
                    self.setErrorMsg("No audio output sink found (install pulseaudio-utils/paplay, pipewire, or alsa-utils)");
                    return false;
                }
            }

            if (self.posix_sink) |*sink| {
                if (sink.stdin) |stdin_f| {
                    if (stdin_f.writeStreamingAll(self.io, dst)) |_| {
                        self.posix_sink_good_writes +|= 1;
                        return true;
                    } else |_| {
                        // Pipe broke: if this sink died on startup (<8 writes), advance permanently to next candidate!
                        self.closePosixSink();
                        if (self.posix_sink_good_writes < 8) {
                            self.posix_sink_idx += 1;
                            if (self.posix_sink_idx >= candidates.len) {
                                self.posix_sink_exhausted = true;
                                self.setErrorMsg("Audio output daemon unavailable (check PulseAudio/WSLg/PipeWire/ALSA)");
                                return false;
                            }
                        }
                        continue;
                    }
                }
            }
            self.closePosixSink();
            self.posix_sink_idx += 1;
        }
        return false;
    }

    fn closePosixSink(self: *AudioEngine) void {
        if (self.posix_sink) |*sink| {
            sink.kill(self.io);
            self.posix_sink = null;
        }
    }

    fn resetAudioOutput(self: *AudioEngine) void {
        if (comptime is_windows) {
            if (self.hwo != null) {
                _ = win_audio.waveOutReset(self.hwo);
                for (0..NUM_BUFFERS) |i| self.headers[i].dwFlags |= win_audio.WHDR_DONE;
            }
        } else {
            self.closePosixSink();
        }
    }

    fn closeAudioOutput(self: *AudioEngine) void {
        if (comptime is_windows) {
            if (self.hwo != null) {
                _ = win_audio.waveOutReset(self.hwo);
                for (0..NUM_BUFFERS) |i| {
                    _ = win_audio.waveOutUnprepareHeader(self.hwo, &self.headers[i], @sizeOf(win_audio.WAVEHDR));
                }
                _ = win_audio.waveOutClose(self.hwo);
                self.hwo = null;
            }
            if (self.event_handle != null) {
                _ = win_audio.CloseHandle(self.event_handle);
                self.event_handle = null;
            }
        } else {
            self.closePosixSink();
        }
    }

    fn processCommand(self: *AudioEngine) bool {
        self.mutex.lockUncancelable(self.io);
        const tag = self.cmd_tag;
        var path_copy: [std.fs.max_path_bytes]u8 = undefined;
        const path_len = self.cmd_path_len;
        if (tag == .play_file) {
            @memcpy(path_copy[0..path_len], self.cmd_path_buf[0..path_len]);
        }
        const demo_idx = self.cmd_demo_idx;
        const seek_sec = self.cmd_seek_sec;
        const subsong = self.cmd_subsong;
        self.cmd_tag = .none;
        self.mutex.unlock(self.io);

        switch (tag) {
            .none => return true,
            .quit => return false,
            .stop => {
                self.killDecoder();
                self.resetAudioOutput();
                self.eq.resetFilterStates();
                self.analyzer.clear();
                self.is_demo_active.store(false, .release);
                self.is_midi_active.store(false, .release);
                self.position_ms.store(0, .release);
            },
            .play_demo => {
                self.killDecoder();
                self.resetAudioOutput();
                if (self.posix_sink_exhausted) {
                    self.posix_sink_idx = 0;
                    self.posix_sink_exhausted = false;
                }
                self.current_is_demo = true;
                self.current_demo_idx = demo_idx;
                self.current_subsong = 0;
                self.is_demo_active.store(true, .release);
                self.is_midi_active.store(false, .release);
                self.fm.reset(demo_idx);
                if (seek_sec > 0.0) self.fm.seekSeconds(seek_sec);
                self.eq.resetFilterStates();
                self.setBackendLabel("OPL2-SYNTH");
                self.position_ms.store(@intFromFloat(self.fm.currentSeconds() * 1000.0), .release);
            },
            .play_file => {
                self.resetAudioOutput();
                if (self.posix_sink_exhausted) {
                    self.posix_sink_idx = 0;
                    self.posix_sink_exhausted = false;
                }
                self.current_is_demo = false;
                self.current_subsong = subsong;
                self.is_demo_active.store(false, .release);
                self.is_midi_active.store(false, .release);
                @memcpy(self.current_path_buf[0..path_len], path_copy[0..path_len]);
                self.current_path_len = path_len;
                self.eq.resetFilterStates();
                if (!self.spawnBestDecoder(self.current_path_buf[0..path_len], seek_sec, subsong)) {
                    self.play_state.store(@intFromEnum(PlayState.stopped), .release);
                } else {
                    self.position_ms.store(@intFromFloat(seek_sec * 1000.0), .release);
                }
            },
            .seek => {
                self.resetAudioOutput();
                self.eq.resetFilterStates();
                if (self.current_is_demo) {
                    self.fm.seekSeconds(seek_sec);
                    self.position_ms.store(@intFromFloat(self.fm.currentSeconds() * 1000.0), .release);
                } else if (self.current_is_midi and self.midi_player != null) {
                    const eng = self.getMidiEngine();
                    if (eng == .external_sf and self.current_path_len > 0) {
                        _ = self.spawnBestDecoder(self.current_path_buf[0..self.current_path_len], seek_sec, self.current_subsong);
                        self.position_ms.store(@intFromFloat(seek_sec * 1000.0), .release);
                    } else {
                        self.midi_player.?.setEngine(eng);
                        self.midi_player.?.seekSeconds(seek_sec);
                        self.position_ms.store(@intFromFloat(self.midi_player.?.currentSeconds() * 1000.0), .release);
                    }
                } else if (self.current_path_len > 0) {
                    _ = self.spawnBestDecoder(self.current_path_buf[0..self.current_path_len], seek_sec, self.current_subsong);
                    self.position_ms.store(@intFromFloat(seek_sec * 1000.0), .release);
                }
            },
            .change_subsong => {
                if (!self.current_is_demo and self.current_path_len > 0) {
                    self.resetAudioOutput();
                    self.current_subsong = subsong;
                    self.eq.resetFilterStates();
                    if (!self.spawnBestDecoder(self.current_path_buf[0..self.current_path_len], 0.0, subsong)) {
                        self.play_state.store(@intFromEnum(PlayState.stopped), .release);
                    } else {
                        self.position_ms.store(0, .release);
                    }
                }
            },
        }
        return true;
    }

    fn fillAndSubmitBuffer(self: *AudioEngine, buf_idx: usize) bool {
        var left_f: [FRAMES_PER_BUF]f32 = undefined;
        var right_f: [FRAMES_PER_BUF]f32 = undefined;
        var eof = false;

        if (self.current_is_demo) {
            const ok = self.fm.renderStereo(&left_f, &right_f);
            if (!ok) eof = true;
            self.mutex.lockUncancelable(self.io);
            self.synth_snapshot = self.fm.snapshot;
            self.mutex.unlock(self.io);
            self.position_ms.store(@intFromFloat(self.fm.currentSeconds() * 1000.0), .release);
        } else if (self.current_is_midi and self.midi_player != null) {
            const mp = &self.midi_player.?;
            // Hot-swap MIDI synth engine live with zero audio interruption!
            mp.setEngine(self.getMidiEngine());
            const ok = mp.renderStereo(&left_f, &right_f);
            if (!ok) eof = true;
            self.mutex.lockUncancelable(self.io);
            self.synth_snapshot = mp.snapshot;
            self.mutex.unlock(self.io);
            self.position_ms.store(@intFromFloat(mp.currentSeconds() * 1000.0), .release);
        } else if (self.decoder_backend == .wav_stream) {
            const frames_read = self.readWavResampled(&left_f, &right_f);
            if (frames_read == 0) {
                self.killDecoder();
                return false;
            }
            if (frames_read < FRAMES_PER_BUF) {
                @memset(left_f[frames_read..], 0.0);
                @memset(right_f[frames_read..], 0.0);
                eof = true;
            }
            self.samples_played_from_start += frames_read;
            const total_samples = self.seek_base_samples + self.samples_played_from_start;
            self.position_ms.store((total_samples * 1000) / 44100, .release);
        } else {
            var raw_tmp: [BYTES_PER_BUF]u8 = undefined;
            const n = self.readPipeExact(&raw_tmp);
            const frames_read = n / 4;
            if (frames_read == 0) {
                // If ffmpeg produced 0 frames immediately on an emulated format, give a helpful hint
                if (self.samples_played_from_start == 0 and self.current_path_len > 0) {
                    const p = self.current_path_buf[0..self.current_path_len];
                    if (formats.lookup(p)) |fi| {
                        if (fi.category == .console_emu or fi.category == .retro_adlib or fi.category == .retro_c64) {
                            self.setErrorMsg("Format needs optional decoder: install zxtune123 / sidplayfp in PATH");
                        }
                    }
                }
                self.killDecoder();
                return false;
            }
            for (0..frames_read) |f| {
                const off = f * 4;
                const sl_i: i16 = @bitCast([2]u8{ raw_tmp[off], raw_tmp[off + 1] });
                const sr_i: i16 = @bitCast([2]u8{ raw_tmp[off + 2], raw_tmp[off + 3] });
                left_f[f] = @as(f32, @floatFromInt(sl_i)) / 32768.0;
                right_f[f] = @as(f32, @floatFromInt(sr_i)) / 32768.0;
            }
            if (frames_read < FRAMES_PER_BUF) {
                @memset(left_f[frames_read..], 0.0);
                @memset(right_f[frames_read..], 0.0);
                eof = true;
            }
            self.samples_played_from_start += frames_read;
            const total_samples = self.seek_base_samples + self.samples_played_from_start;
            self.position_ms.store((total_samples * 1000) / 44100, .release);
        }

        // Apply real-time 10-band EQ + Preamp + Volume + Stereo Balance
        const muted = self.muted.load(.acquire);
        const vol_norm = @as(f32, @floatFromInt(self.volume_pct.load(.acquire))) / 100.0;
        const vol_gain: f32 = if (muted) 0.0 else vol_norm * vol_norm * 1.15;
        const bal_f = @as(f32, @floatFromInt(self.balance_i.load(.acquire))) / 100.0;
        const pan_l: f32 = if (bal_f > 0.0) 1.0 - bal_f else 1.0;
        const pan_r: f32 = if (bal_f < 0.0) 1.0 + bal_f else 1.0;

        var dst = &self.pcm_bufs[buf_idx];
        var vis_l: [FRAMES_PER_BUF]f32 = undefined;
        var vis_r: [FRAMES_PER_BUF]f32 = undefined;
        for (0..FRAMES_PER_BUF) |f| {
            const eq_out = self.eq.processFrame(left_f[f], right_f[f]);
            // Feed post-EQ, pre-volume signal to VU meters & FFT (like real Winamp / studio mixers)
            vis_l[f] = if (muted) 0.0 else std.math.clamp(eq_out.l * pan_l, -1.0, 1.0);
            vis_r[f] = if (muted) 0.0 else std.math.clamp(eq_out.r * pan_r, -1.0, 1.0);

            const ol = std.math.clamp(eq_out.l * vol_gain * pan_l, -1.0, 1.0);
            const or_ = std.math.clamp(eq_out.r * vol_gain * pan_r, -1.0, 1.0);

            const il: i16 = @intFromFloat(ol * 32767.0);
            const ir: i16 = @intFromFloat(or_ * 32767.0);
            const bl: [2]u8 = @bitCast(il);
            const br: [2]u8 = @bitCast(ir);
            const off = f * 4;
            dst[off] = bl[0];
            dst[off + 1] = bl[1];
            dst[off + 2] = br[0];
            dst[off + 3] = br[1];
        }

        self.analyzer.pushSamples(&vis_l, &vis_r);

        if (comptime is_windows) {
            if (self.hwo != null) {
                self.headers[buf_idx].dwFlags &= ~win_audio.WHDR_DONE;
                _ = win_audio.waveOutWrite(self.hwo, &self.headers[buf_idx], @sizeOf(win_audio.WAVEHDR));
            }
        } else {
            self.posix_last_write_ok = self.writePosixBuffer(dst);
        }

        return !eof;
    }

    fn audioThreadMain(self: *AudioEngine) void {
        const has_device = if (comptime is_windows) self.openAudioOutput() else true;
        defer self.closeAudioOutput();
        defer self.killDecoder();

        var posix_pace_active = false;
        var posix_pace_origin = std.Io.Timestamp.now(self.io, .awake);
        var posix_pace_frames: u64 = 0;

        while (self.running.load(.acquire)) {
            const had_cmd = blk: {
                self.mutex.lockUncancelable(self.io);
                const c = self.cmd_tag != .none;
                self.mutex.unlock(self.io);
                break :blk c;
            };
            if (!self.processCommand()) break;
            if (had_cmd) {
                posix_pace_active = false;
                posix_pace_frames = 0;
            }

            const st: PlayState = @enumFromInt(self.play_state.load(.acquire));
            if (st != .playing) {
                posix_pace_active = false;
                posix_pace_frames = 0;
                if (comptime is_windows) {
                    if (self.event_handle) |ev| {
                        _ = win_audio.WaitForSingleObject(ev, 20);
                    } else {
                        term_mod.sleepMs(20);
                    }
                } else {
                    term_mod.sleepMs(20);
                }
                continue;
            }

            if (comptime is_windows) {
                if (!has_device) {
                    if (!self.fillAndSubmitBuffer(0)) {
                        self.play_state.store(@intFromEnum(PlayState.stopped), .release);
                        self.track_ended.store(true, .release);
                    }
                    term_mod.sleepMs(23);
                    continue;
                }

                var submitted_any = false;
                for (0..NUM_BUFFERS) |i| {
                    if ((self.headers[i].dwFlags & win_audio.WHDR_DONE) != 0) {
                        if (!self.fillAndSubmitBuffer(i)) {
                            self.play_state.store(@intFromEnum(PlayState.stopped), .release);
                            self.track_ended.store(true, .release);
                            break;
                        }
                        submitted_any = true;
                    }
                }

                if (!submitted_any) {
                    if (self.event_handle) |ev| {
                        _ = win_audio.WaitForSingleObject(ev, 15);
                    } else {
                        term_mod.sleepMs(10);
                    }
                }
            } else {
                // POSIX (Linux PulseAudio/WSLg/PipeWire/ALSA & macOS CoreAudio via ffplay/SoX)
                if (!posix_pace_active) {
                    posix_pace_active = true;
                    posix_pace_origin = std.Io.Timestamp.now(self.io, .awake);
                    posix_pace_frames = 0;
                }

                if (!self.fillAndSubmitBuffer(0)) {
                    self.play_state.store(@intFromEnum(PlayState.stopped), .release);
                    self.track_ended.store(true, .release);
                    posix_pace_active = false;
                    continue;
                }

                posix_pace_frames += FRAMES_PER_BUF;

                // Enforce real-time wall-clock pacing so the playback timer can NEVER race faster than 1.0x
                // Allow ~110ms pre-buffer lead when an audio sink is active (prevents underruns), 0ms when headless.
                const audio_ns: i96 = @intCast((posix_pace_frames * 1_000_000_000) / 44100);
                const lead_ns: i96 = if (self.posix_last_write_ok) 110_000_000 else 0;
                const now_ts = std.Io.Timestamp.now(self.io, .awake);
                const elapsed_ns = posix_pace_origin.durationTo(now_ts).nanoseconds;
                if (audio_ns > elapsed_ns + lead_ns) {
                    const sleep_ns = audio_ns - elapsed_ns - lead_ns;
                    const sleep_ms: u32 = @intCast(@min(@divTrunc(sleep_ns, 1_000_000), 50));
                    if (sleep_ms > 0) term_mod.sleepMs(sleep_ms);
                } else if (elapsed_ns > audio_ns + 500_000_000) {
                    // Re-anchor clock if system slept / stalled
                    posix_pace_origin = now_ts;
                    posix_pace_frames = 0;
                }
            }
        }
    }
};

/// Fast metadata extraction via ffprobe + vgmstream-cli fallback for console streams
pub fn probeMetadata(gpa: std.mem.Allocator, io: std.Io, path: []const u8) TrackMeta {
    var meta = TrackMeta{};
    const fmt_info = formats.lookup(path);
    const badge = formats.badgeFor(path);
    const blen = @min(badge.len, meta.codec.len);
    @memcpy(meta.codec[0..blen], badge[0..blen]);
    meta.codec_len = blen;

    const keep_platform_badge = if (fmt_info) |fi| switch (fi.category) {
        .console_gme, .console_stream, .console_emu, .tracker, .retro_adlib, .retro_c64, .midi => true,
        else => false,
    } else false;

    // Native pure-Zig MIDI metadata probe (instant, no external tools needed!)
    if (fmt_info != null and fmt_info.?.category == .midi) {
        const m = midi.probeMidiInfo(gpa, io, path);
        if (m.duration_sec > 0.0) {
            meta.duration_sec = m.duration_sec;
            meta.title = m.title;
            meta.sample_rate = 44100;
            meta.bitrate_kbps = 1411;
            return meta;
        }
    }

    const argv = [_][]const u8{
        "ffprobe",
        "-v",
        "error",
        "-select_streams",
        "a:0",
        "-show_entries",
        "format=duration,bit_rate:stream=sample_rate,codec_name:format_tags=title,artist,album,game,system",
        "-of",
        "default=noprint_wrappers=1",
        path,
    };

    if (std.process.run(gpa, io, .{ .argv = &argv, .create_no_window = true })) |res| {
        defer gpa.free(res.stdout);
        defer gpa.free(res.stderr);

        var lines = std.mem.splitScalar(u8, res.stdout, '\n');
        while (lines.next()) |raw_line| {
            const line = std.mem.trim(u8, raw_line, " \t\r\n");
            if (line.len == 0) continue;
            const eq_idx = std.mem.indexOfScalar(u8, line, '=') orelse continue;
            const key = line[0..eq_idx];
            const val = std.mem.trim(u8, line[eq_idx + 1 ..], " \t\r\n");
            if (val.len == 0 or std.mem.eql(u8, val, "N/A")) continue;

            if (std.mem.eql(u8, key, "duration")) {
                meta.duration_sec = std.fmt.parseFloat(f64, val) catch meta.duration_sec;
            } else if (std.mem.eql(u8, key, "bit_rate")) {
                const bps = std.fmt.parseInt(u64, val, 10) catch 0;
                if (bps > 0) meta.bitrate_kbps = @intCast(@min(9999, bps / 1000));
            } else if (std.mem.eql(u8, key, "sample_rate")) {
                const sr = std.fmt.parseInt(u32, val, 10) catch 44100;
                if (sr > 0) meta.sample_rate = sr;
            } else if (std.mem.eql(u8, key, "codec_name") and !keep_platform_badge) {
                const n = @min(val.len, meta.codec.len);
                for (0..n) |i| meta.codec[i] = std.ascii.toUpper(val[i]);
                meta.codec_len = n;
            } else if (std.ascii.eqlIgnoreCase(key, "TAG:title") or std.ascii.eqlIgnoreCase(key, "TAG:game")) {
                if (meta.title == null or std.ascii.eqlIgnoreCase(key, "TAG:title")) {
                    if (meta.title) |old| gpa.free(old);
                    meta.title = gpa.dupe(u8, val) catch null;
                }
            } else if (std.ascii.eqlIgnoreCase(key, "TAG:artist") or std.ascii.eqlIgnoreCase(key, "TAG:system")) {
                if (meta.artist == null or std.ascii.eqlIgnoreCase(key, "TAG:artist")) {
                    if (meta.artist) |old| gpa.free(old);
                    meta.artist = gpa.dupe(u8, val) catch null;
                }
            } else if (std.ascii.eqlIgnoreCase(key, "TAG:album")) {
                if (meta.album) |old| gpa.free(old);
                meta.album = gpa.dupe(u8, val) catch null;
            }
        }
    } else |_| {}

    // Fallback metadata probe via vgmstream-cli for console streams (PS1/PS2/Wii/GCN/Switch/Wwise/FMOD)
    if (meta.duration_sec <= 0.0 and fmt_info != null and (fmt_info.?.category == .console_stream or fmt_info.?.category == .console_emu)) {
        const vargv = [_][]const u8{ "vgmstream-cli", "-m", path };
        if (std.process.run(gpa, io, .{ .argv = &vargv, .create_no_window = true })) |vres| {
            defer gpa.free(vres.stdout);
            defer gpa.free(vres.stderr);
            var sr: u32 = 44100;
            var total_samples: u64 = 0;
            var lines = std.mem.splitScalar(u8, vres.stdout, '\n');
            while (lines.next()) |raw_line| {
                const line = std.mem.trim(u8, raw_line, " \t\r\n");
                if (std.mem.startsWith(u8, line, "sample rate:")) {
                    const rest = std.mem.trim(u8, line["sample rate:".len..], " \t");
                    var tok = std.mem.splitScalar(u8, rest, ' ');
                    if (tok.next()) |num_s| sr = std.fmt.parseInt(u32, num_s, 10) catch sr;
                } else if (std.mem.startsWith(u8, line, "stream total samples:")) {
                    const rest = std.mem.trim(u8, line["stream total samples:".len..], " \t");
                    var tok = std.mem.splitScalar(u8, rest, ' ');
                    if (tok.next()) |num_s| total_samples = std.fmt.parseInt(u64, num_s, 10) catch total_samples;
                } else if (std.mem.startsWith(u8, line, "play duration:")) {
                    const rest = std.mem.trim(u8, line["play duration:".len..], " \t");
                    var tok = std.mem.splitScalar(u8, rest, ' ');
                    if (tok.next()) |num_s| {
                        const dur_samples = std.fmt.parseInt(u64, num_s, 10) catch 0;
                        if (dur_samples > 0) total_samples = dur_samples;
                    }
                }
            }
            if (sr > 0) meta.sample_rate = sr;
            if (total_samples > 0 and sr > 0) {
                meta.duration_sec = @as(f64, @floatFromInt(total_samples)) / @as(f64, @floatFromInt(sr));
            }
        } else |_| {}
    }

    return meta;
}
