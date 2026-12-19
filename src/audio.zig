const std = @import("std");
const dsp = @import("dsp.zig");
const synth = @import("synth.zig");

const HANDLE = ?*anyopaque;
const HWAVEOUT = ?*anyopaque;
const MMRESULT = u32;
const DWORD = u32;
const WORD = u16;
const UINT = u32;
const BOOL = i32;

const WAVE_MAPPER: UINT = 0xFFFFFFFF;
const WAVE_FORMAT_PCM: WORD = 1;
const CALLBACK_EVENT: DWORD = 0x00050000;
const WHDR_DONE: DWORD = 0x00000001;
const WHDR_PREPARED: DWORD = 0x00000002;
const INFINITE: DWORD = 0xFFFFFFFF;

const WAVEFORMATEX = extern struct {
    wFormatTag: WORD,
    nChannels: WORD,
    nSamplesPerSec: DWORD,
    nAvgBytesPerSec: DWORD,
    nBlockAlign: WORD,
    wBitsPerSample: WORD,
    cbSize: WORD,
};

const WAVEHDR = extern struct {
    lpData: [*]u8,
    dwBufferLength: DWORD,
    dwBytesRecorded: DWORD,
    dwUser: usize,
    dwFlags: DWORD,
    dwLoops: DWORD,
    lpNext: ?*WAVEHDR,
    reserved: usize,
};

extern "winmm" fn waveOutOpen(
    phwo: *HWAVEOUT,
    uDeviceID: UINT,
    pwfx: *const WAVEFORMATEX,
    dwCallback: usize,
    dwInstance: usize,
    fdwOpen: DWORD,
) callconv(.winapi) MMRESULT;

extern "winmm" fn waveOutPrepareHeader(hwo: HWAVEOUT, pwh: *WAVEHDR, cbwh: UINT) callconv(.winapi) MMRESULT;
extern "winmm" fn waveOutUnprepareHeader(hwo: HWAVEOUT, pwh: *WAVEHDR, cbwh: UINT) callconv(.winapi) MMRESULT;
extern "winmm" fn waveOutWrite(hwo: HWAVEOUT, pwh: *WAVEHDR, cbwh: UINT) callconv(.winapi) MMRESULT;
extern "winmm" fn waveOutReset(hwo: HWAVEOUT) callconv(.winapi) MMRESULT;
extern "winmm" fn waveOutClose(hwo: HWAVEOUT) callconv(.winapi) MMRESULT;

extern "kernel32" fn CreateEventW(lpEventAttributes: ?*anyopaque, bManualReset: BOOL, bInitialState: BOOL, lpName: ?[*:0]const u16) callconv(.winapi) HANDLE;
extern "kernel32" fn CloseHandle(hObject: HANDLE) callconv(.winapi) BOOL;
extern "kernel32" fn WaitForSingleObject(hHandle: HANDLE, dwMilliseconds: DWORD) callconv(.winapi) DWORD;
extern "kernel32" fn SetEvent(hEvent: HANDLE) callconv(.winapi) BOOL;
extern "kernel32" fn Sleep(dwMilliseconds: DWORD) callconv(.winapi) void;

pub const PlayState = enum(u8) {
    stopped = 0,
    playing = 1,
    paused = 2,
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
const BYTES_PER_BUF: usize = FRAMES_PER_BUF * 4; // 16-bit stereo = 4 bytes/frame

const CommandTag = enum {
    none,
    play_file,
    play_demo,
    seek,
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
    volume_pct: std.atomic.Value(u32) = .init(82), // 0..100
    balance_i: std.atomic.Value(i32) = .init(0), // -100..100
    muted: std.atomic.Value(bool) = .init(false),
    is_demo_active: std.atomic.Value(bool) = .init(false),

    // Command & snapshot mutex
    mutex: std.Io.Mutex = .init,
    cmd_tag: CommandTag = .none,
    cmd_path_buf: [std.fs.max_path_bytes]u8 = undefined,
    cmd_path_len: usize = 0,
    cmd_demo_idx: usize = 0,
    cmd_seek_sec: f64 = 0.0,
    last_error_buf: [128]u8 = @splat(0),
    last_error_len: usize = 0,

    // Shared tracker snapshot from built-in synth
    synth_snapshot: dsp.TrackerLiveOverride = .{},

    // Active audio source state (owned by audio thread)
    current_path_buf: [std.fs.max_path_bytes]u8 = undefined,
    current_path_len: usize = 0,
    current_demo_idx: usize = 0,
    current_is_demo: bool = false,
    samples_played_from_start: u64 = 0,
    seek_base_samples: u64 = 0,
    fm: synth.FmSynth = synth.FmSynth.init(0),
    ffmpeg_child: ?std.process.Child = null,

    // WinMM buffers
    pcm_bufs: [NUM_BUFFERS][BYTES_PER_BUF]u8 = undefined,
    headers: [NUM_BUFFERS]WAVEHDR = undefined,
    hwo: HWAVEOUT = null,
    event_handle: HANDLE = null,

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

    pub fn deinit(self: *AudioEngine) void {
        self.sendSimpleCmd(.quit);
        self.running.store(false, .release);
        if (self.event_handle) |ev| _ = SetEvent(ev);
        if (self.thread) |th| th.join();
        self.gpa.destroy(self);
    }

    fn sendSimpleCmd(self: *AudioEngine, tag: CommandTag) void {
        self.mutex.lockUncancelable(self.io);
        self.cmd_tag = tag;
        self.mutex.unlock(self.io);
        if (self.event_handle) |ev| _ = SetEvent(ev);
    }

    pub fn playFile(self: *AudioEngine, path: []const u8, start_sec: f64) void {
        self.mutex.lockUncancelable(self.io);
        const n = @min(path.len, self.cmd_path_buf.len);
        @memcpy(self.cmd_path_buf[0..n], path[0..n]);
        self.cmd_path_len = n;
        self.cmd_seek_sec = @max(0.0, start_sec);
        self.cmd_tag = .play_file;
        self.last_error_len = 0;
        self.mutex.unlock(self.io);
        self.track_ended.store(false, .release);
        self.play_state.store(@intFromEnum(PlayState.playing), .release);
        if (self.event_handle) |ev| _ = SetEvent(ev);
    }

    pub fn playDemo(self: *AudioEngine, demo_idx: usize, start_sec: f64) void {
        self.mutex.lockUncancelable(self.io);
        self.cmd_demo_idx = demo_idx % synth.DEMO_SONGS.len;
        self.cmd_seek_sec = @max(0.0, start_sec);
        self.cmd_tag = .play_demo;
        self.last_error_len = 0;
        self.mutex.unlock(self.io);
        self.track_ended.store(false, .release);
        self.play_state.store(@intFromEnum(PlayState.playing), .release);
        if (self.event_handle) |ev| _ = SetEvent(ev);
    }

    pub fn seekTo(self: *AudioEngine, sec: f64) void {
        self.mutex.lockUncancelable(self.io);
        self.cmd_seek_sec = @max(0.0, sec);
        self.cmd_tag = .seek;
        self.mutex.unlock(self.io);
        self.track_ended.store(false, .release);
        if (self.event_handle) |ev| _ = SetEvent(ev);
    }

    pub fn togglePause(self: *AudioEngine) void {
        const cur: PlayState = @enumFromInt(self.play_state.load(.acquire));
        switch (cur) {
            .playing => self.play_state.store(@intFromEnum(PlayState.paused), .release),
            .paused => self.play_state.store(@intFromEnum(PlayState.playing), .release),
            .stopped => {},
        }
        if (self.event_handle) |ev| _ = SetEvent(ev);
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
            if (self.event_handle) |ev| _ = SetEvent(ev);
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

    fn setErrorMsg(self: *AudioEngine, msg: []const u8) void {
        self.mutex.lockUncancelable(self.io);
        const n = @min(msg.len, self.last_error_buf.len);
        @memcpy(self.last_error_buf[0..n], msg[0..n]);
        self.last_error_len = n;
        self.mutex.unlock(self.io);
    }

    fn killFfmpeg(self: *AudioEngine) void {
        if (self.ffmpeg_child) |*child| {
            child.kill(self.io);
            self.ffmpeg_child = null;
        }
    }

    fn spawnFfmpeg(self: *AudioEngine, path: []const u8, start_sec: f64) bool {
        self.killFfmpeg();
        var ss_buf: [32]u8 = undefined;
        const ss_str = std.fmt.bufPrint(&ss_buf, "{d:.3}", .{@max(0.0, start_sec)}) catch "0.000";

        const argv = [_][]const u8{
            "ffmpeg",
            "-hide_banner",
            "-loglevel",
            "quiet",
            "-ss",
            ss_str,
            "-i",
            path,
            "-vn",
            "-f",
            "s16le",
            "-ac",
            "2",
            "-ar",
            "44100",
            "pipe:1",
        };

        const child = std.process.spawn(self.io, .{
            .argv = &argv,
            .stdin = .ignore,
            .stdout = .pipe,
            .stderr = .ignore,
            .create_no_window = true,
        }) catch {
            self.setErrorMsg("Failed to start ffmpeg decoder (check PATH)");
            return false;
        };

        self.ffmpeg_child = child;
        self.seek_base_samples = @intFromFloat(@max(0.0, start_sec) * 44100.0);
        self.samples_played_from_start = 0;
        return true;
    }

    fn readFfmpegBuffer(self: *AudioEngine, dst: []u8) usize {
        if (self.ffmpeg_child == null) return 0;
        const stdout_file = self.ffmpeg_child.?.stdout orelse return 0;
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

    fn openWaveOut(self: *AudioEngine) bool {
        self.event_handle = CreateEventW(null, 0, 0, null);
        var wfx = WAVEFORMATEX{
            .wFormatTag = WAVE_FORMAT_PCM,
            .nChannels = 2,
            .nSamplesPerSec = 44100,
            .nAvgBytesPerSec = 44100 * 4,
            .nBlockAlign = 4,
            .wBitsPerSample = 16,
            .cbSize = 0,
        };
        const res = waveOutOpen(
            &self.hwo,
            WAVE_MAPPER,
            &wfx,
            @intFromPtr(self.event_handle),
            0,
            CALLBACK_EVENT,
        );
        if (res != 0 or self.hwo == null) {
            self.setErrorMsg("Could not open Windows audio device (waveOutOpen)");
            return false;
        }
        for (0..NUM_BUFFERS) |i| {
            @memset(&self.pcm_bufs[i], 0);
            self.headers[i] = WAVEHDR{
                .lpData = &self.pcm_bufs[i],
                .dwBufferLength = BYTES_PER_BUF,
                .dwBytesRecorded = 0,
                .dwUser = i,
                .dwFlags = WHDR_DONE,
                .dwLoops = 0,
                .lpNext = null,
                .reserved = 0,
            };
            _ = waveOutPrepareHeader(self.hwo, &self.headers[i], @sizeOf(WAVEHDR));
            // Mark initially available for filling
            self.headers[i].dwFlags |= WHDR_DONE;
        }
        return true;
    }

    fn closeWaveOut(self: *AudioEngine) void {
        if (self.hwo != null) {
            _ = waveOutReset(self.hwo);
            for (0..NUM_BUFFERS) |i| {
                _ = waveOutUnprepareHeader(self.hwo, &self.headers[i], @sizeOf(WAVEHDR));
            }
            _ = waveOutClose(self.hwo);
            self.hwo = null;
        }
        if (self.event_handle != null) {
            _ = CloseHandle(self.event_handle);
            self.event_handle = null;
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
        self.cmd_tag = .none;
        self.mutex.unlock(self.io);

        switch (tag) {
            .none => return true,
            .quit => return false,
            .stop => {
                self.killFfmpeg();
                if (self.hwo != null) {
                    _ = waveOutReset(self.hwo);
                    for (0..NUM_BUFFERS) |i| self.headers[i].dwFlags |= WHDR_DONE;
                }
                self.eq.resetFilterStates();
                self.analyzer.clear();
                self.is_demo_active.store(false, .release);
                self.position_ms.store(0, .release);
            },
            .play_demo => {
                self.killFfmpeg();
                if (self.hwo != null) {
                    _ = waveOutReset(self.hwo);
                    for (0..NUM_BUFFERS) |i| self.headers[i].dwFlags |= WHDR_DONE;
                }
                self.current_is_demo = true;
                self.current_demo_idx = demo_idx;
                self.is_demo_active.store(true, .release);
                self.fm.reset(demo_idx);
                if (seek_sec > 0.0) self.fm.seekSeconds(seek_sec);
                self.eq.resetFilterStates();
                self.position_ms.store(@intFromFloat(self.fm.currentSeconds() * 1000.0), .release);
            },
            .play_file => {
                if (self.hwo != null) {
                    _ = waveOutReset(self.hwo);
                    for (0..NUM_BUFFERS) |i| self.headers[i].dwFlags |= WHDR_DONE;
                }
                self.current_is_demo = false;
                self.is_demo_active.store(false, .release);
                @memcpy(self.current_path_buf[0..path_len], path_copy[0..path_len]);
                self.current_path_len = path_len;
                self.eq.resetFilterStates();
                if (!self.spawnFfmpeg(self.current_path_buf[0..path_len], seek_sec)) {
                    self.play_state.store(@intFromEnum(PlayState.stopped), .release);
                } else {
                    self.position_ms.store(@intFromFloat(seek_sec * 1000.0), .release);
                }
            },
            .seek => {
                if (self.hwo != null) {
                    _ = waveOutReset(self.hwo);
                    for (0..NUM_BUFFERS) |i| self.headers[i].dwFlags |= WHDR_DONE;
                }
                self.eq.resetFilterStates();
                if (self.current_is_demo) {
                    self.fm.seekSeconds(seek_sec);
                    self.position_ms.store(@intFromFloat(self.fm.currentSeconds() * 1000.0), .release);
                } else if (self.current_path_len > 0) {
                    _ = self.spawnFfmpeg(self.current_path_buf[0..self.current_path_len], seek_sec);
                    self.position_ms.store(@intFromFloat(seek_sec * 1000.0), .release);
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
        } else {
            var raw_tmp: [BYTES_PER_BUF]u8 = undefined;
            const n = self.readFfmpegBuffer(&raw_tmp);
            const frames_read = n / 4;
            if (frames_read == 0) {
                self.killFfmpeg();
                return false; // EOF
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
        for (0..FRAMES_PER_BUF) |f| {
            const eq_out = self.eq.processFrame(left_f[f], right_f[f]);
            const ol = std.math.clamp(eq_out.l * vol_gain * pan_l, -1.0, 1.0);
            const or_ = std.math.clamp(eq_out.r * vol_gain * pan_r, -1.0, 1.0);
            left_f[f] = ol;
            right_f[f] = or_;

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

        // Feed real-time visualizer analyzer with post-EQ stereo audio!
        self.analyzer.pushSamples(&left_f, &right_f);

        if (self.hwo != null) {
            self.headers[buf_idx].dwFlags &= ~WHDR_DONE;
            _ = waveOutWrite(self.hwo, &self.headers[buf_idx], @sizeOf(WAVEHDR));
        }

        return !eof;
    }

    fn audioThreadMain(self: *AudioEngine) void {
        const has_device = self.openWaveOut();
        defer self.closeWaveOut();
        defer self.killFfmpeg();

        while (self.running.load(.acquire)) {
            if (!self.processCommand()) break;

            const st: PlayState = @enumFromInt(self.play_state.load(.acquire));
            if (st != .playing) {
                if (self.event_handle) |ev| {
                    _ = WaitForSingleObject(ev, 20);
                } else {
                    Sleep(20);
                }
                continue;
            }

            if (!has_device) {
                // Headless fallback pacing (keeps visualizer & clock running even if no soundcard)
                if (!self.fillAndSubmitBuffer(0)) {
                    self.play_state.store(@intFromEnum(PlayState.stopped), .release);
                    self.track_ended.store(true, .release);
                }
                Sleep(23);
                continue;
            }

            var submitted_any = false;
            for (0..NUM_BUFFERS) |i| {
                if ((self.headers[i].dwFlags & WHDR_DONE) != 0) {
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
                    _ = WaitForSingleObject(ev, 15);
                } else {
                    Sleep(10);
                }
            }
        }
    }
};

/// Fast metadata extraction via ffprobe (duration, bitrate, sample rate, codec, title, artist, album)
pub fn probeMetadata(gpa: std.mem.Allocator, io: std.Io, path: []const u8) TrackMeta {
    var meta = TrackMeta{};

    // Derive fallback codec badge from file extension
    const ext = std.fs.path.extension(path);
    if (ext.len > 1) {
        const raw_ext = ext[1..];
        const n = @min(raw_ext.len, meta.codec.len);
        for (0..n) |i| meta.codec[i] = std.ascii.toUpper(raw_ext[i]);
        meta.codec_len = n;
    }

    const argv = [_][]const u8{
        "ffprobe",
        "-v",
        "error",
        "-select_streams",
        "a:0",
        "-show_entries",
        "format=duration,bit_rate:stream=sample_rate,codec_name:format_tags=title,artist,album",
        "-of",
        "default=noprint_wrappers=1",
        path,
    };

    const res = std.process.run(gpa, io, .{
        .argv = &argv,
        .create_no_window = true,
    }) catch return meta;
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
        } else if (std.mem.eql(u8, key, "codec_name")) {
            const n = @min(val.len, meta.codec.len);
            for (0..n) |i| meta.codec[i] = std.ascii.toUpper(val[i]);
            meta.codec_len = n;
        } else if (std.ascii.eqlIgnoreCase(key, "TAG:title")) {
            if (meta.title) |old| gpa.free(old);
            meta.title = gpa.dupe(u8, val) catch null;
        } else if (std.ascii.eqlIgnoreCase(key, "TAG:artist")) {
            if (meta.artist) |old| gpa.free(old);
            meta.artist = gpa.dupe(u8, val) catch null;
        } else if (std.ascii.eqlIgnoreCase(key, "TAG:album")) {
            if (meta.album) |old| gpa.free(old);
            meta.album = gpa.dupe(u8, val) catch null;
        }
    }

    return meta;
}
