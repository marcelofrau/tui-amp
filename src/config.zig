const std = @import("std");
const builtin = @import("builtin");
const dsp = @import("dsp.zig");
const pl_mod = @import("playlist.zig");
const synth = @import("synth.zig");
const midi = @import("midi.zig");
const themes = @import("themes.zig");

pub const Settings = struct {
    // Visual & Layout
    theme_idx: usize = 0,
    vis_mode: u8 = 1, // 0=winamp_fft, 1=adtracker, 2=oscilloscope, 3=waterfall
    show_eq: bool = true,
    show_pl: bool = true,
    show_remaining: bool = false,
    vu_peak_hold: bool = true,
    marquee_speed: u32 = 8, // 0=Off, 4=Slow, 8=Normal, 14=Fast
    fps_cap: u32 = 60, // 30, 60, 120

    // Playback & Winamp Resume Behavior
    auto_resume: bool = true,
    remember_position: bool = true,
    remember_playlist: bool = true,
    auto_load_demos: bool = true,
    seek_step_sec: u32 = 5, // 1, 2, 5, 10, 15, 30
    midi_engine: u8 = 0, // 0=OPL3, 1=OPL2, 2=Genesis YM2612, 3=NES 8-Bit, 4=MT-32, 5=SC-55, 6=External

    // Audio & EQ State
    volume: u32 = 82,
    balance: i32 = 0,
    muted: bool = false,
    shuffle: bool = false,
    repeat: u8 = 1, // RepeatMode.all
    eq_enabled: bool = true,
    eq_preset: usize = 0,
    eq_preamp: f32 = 0.0,
    eq_bands: [dsp.NUM_EQ_BANDS]f32 = @splat(0.0),

    // Last Session State
    last_track_idx: i32 = -1,
    last_pos_sec: f64 = 0.0,
    was_playing: bool = false,
    nerd_font_notice_seen: bool = false,
    last_browser_dir: [std.fs.max_path_bytes]u8 = @splat(0),
    last_browser_dir_len: usize = 0,

    pub fn setBrowserDir(self: *Settings, dir: []const u8) void {
        const n = @min(dir.len, self.last_browser_dir.len);
        @memcpy(self.last_browser_dir[0..n], dir[0..n]);
        self.last_browser_dir_len = n;
    }

    pub fn browserDirSlice(self: *const Settings) []const u8 {
        return self.last_browser_dir[0..self.last_browser_dir_len];
    }

    pub fn resetDefaults(self: *Settings) void {
        const saved_dir = self.last_browser_dir;
        const saved_dir_len = self.last_browser_dir_len;
        const saved_track = self.last_track_idx;
        const saved_pos = self.last_pos_sec;
        const saved_notice = self.nerd_font_notice_seen;
        self.* = Settings{};
        self.last_browser_dir = saved_dir;
        self.last_browser_dir_len = saved_dir_len;
        self.last_track_idx = saved_track;
        self.last_pos_sec = saved_pos;
        self.nerd_font_notice_seen = saved_notice;
    }
};

pub const ConfigStore = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    dir_path: []u8,
    config_path: []u8,
    playlist_path: []u8,

    pub fn init(gpa: std.mem.Allocator, io: std.Io, environ_map: ?*const std.process.Environ.Map) !ConfigStore {
        const dir_path = blk: {
            if (environ_map) |env| {
                if (builtin.os.tag == .windows) {
                    if (env.get("APPDATA")) |appdata| {
                        if (appdata.len > 0) {
                            break :blk try std.fs.path.join(gpa, &.{ appdata, "tui-amp" });
                        }
                    }
                    if (env.get("USERPROFILE")) |home| {
                        if (home.len > 0) {
                            break :blk try std.fs.path.join(gpa, &.{ home, ".tui-amp" });
                        }
                    }
                } else if (builtin.os.tag == .macos) {
                    if (env.get("HOME")) |home| {
                        if (home.len > 0) {
                            break :blk try std.fs.path.join(gpa, &.{ home, "Library", "Application Support", "tui-amp" });
                        }
                    }
                } else {
                    if (env.get("XDG_CONFIG_HOME")) |xdg| {
                        if (xdg.len > 0) {
                            break :blk try std.fs.path.join(gpa, &.{ xdg, "tui-amp" });
                        }
                    }
                    if (env.get("HOME")) |home| {
                        if (home.len > 0) {
                            break :blk try std.fs.path.join(gpa, &.{ home, ".config", "tui-amp" });
                        }
                    }
                }
            }
            break :blk try gpa.dupe(u8, ".tui-amp");
        };
        errdefer gpa.free(dir_path);

        const config_path = try std.fs.path.join(gpa, &.{ dir_path, "config.ini" });
        errdefer gpa.free(config_path);
        const playlist_path = try std.fs.path.join(gpa, &.{ dir_path, "playlist.m3u8" });

        return .{
            .gpa = gpa,
            .io = io,
            .dir_path = dir_path,
            .config_path = config_path,
            .playlist_path = playlist_path,
        };
    }

    pub fn initInDir(gpa: std.mem.Allocator, io: std.Io, dir: []const u8) !ConfigStore {
        const dir_path = try gpa.dupe(u8, dir);
        errdefer gpa.free(dir_path);
        const config_path = try std.fs.path.join(gpa, &.{ dir_path, "config.ini" });
        errdefer gpa.free(config_path);
        const playlist_path = try std.fs.path.join(gpa, &.{ dir_path, "playlist.m3u8" });
        return .{
            .gpa = gpa,
            .io = io,
            .dir_path = dir_path,
            .config_path = config_path,
            .playlist_path = playlist_path,
        };
    }

    pub fn deinit(self: *ConfigStore) void {
        self.gpa.free(self.dir_path);
        self.gpa.free(self.config_path);
        self.gpa.free(self.playlist_path);
    }

    fn ensureDir(self: *const ConfigStore) void {
        std.Io.Dir.cwd().createDirPath(self.io, self.dir_path) catch {};
    }

    fn readWholeFile(self: *const ConfigStore, path: []const u8) ?[]u8 {
        const file = std.Io.Dir.cwd().openFile(self.io, path, .{}) catch return null;
        defer file.close(self.io);

        var buf: std.ArrayList(u8) = .empty;
        errdefer buf.deinit(self.gpa);

        var chunk: [4096]u8 = undefined;
        while (buf.items.len < 2 * 1024 * 1024) {
            var slices = [1][]u8{&chunk};
            const n = file.readStreaming(self.io, &slices) catch |err| switch (err) {
                error.EndOfStream => break,
                else => break,
            };
            if (n == 0) break;
            buf.appendSlice(self.gpa, chunk[0..n]) catch break;
        }
        return buf.toOwnedSlice(self.gpa) catch null;
    }

    fn writeWholeFile(self: *const ConfigStore, path: []const u8, data: []const u8) void {
        self.ensureDir();
        const file = std.Io.Dir.cwd().createFile(self.io, path, .{ .truncate = true }) catch return;
        defer file.close(self.io);
        file.writeStreamingAll(self.io, data) catch {};
    }

    pub fn loadSettings(self: *const ConfigStore) Settings {
        var s = Settings{};
        const content = self.readWholeFile(self.config_path) orelse return s;
        defer self.gpa.free(content);

        var lines = std.mem.splitScalar(u8, content, '\n');
        while (lines.next()) |raw| {
            const line = std.mem.trim(u8, raw, " \t\r\n");
            if (line.len == 0 or line[0] == '#' or line[0] == ';' or line[0] == '[') continue;
            const eq = std.mem.indexOfScalar(u8, line, '=') orelse continue;
            const key = std.mem.trim(u8, line[0..eq], " \t");
            const val = std.mem.trim(u8, line[eq + 1 ..], " \t");

            if (std.mem.eql(u8, key, "theme_idx")) {
                s.theme_idx = (std.fmt.parseInt(usize, val, 10) catch s.theme_idx) % themes.themes.len;
            } else if (std.mem.eql(u8, key, "vis_mode")) {
                s.vis_mode = @intCast((std.fmt.parseInt(u8, val, 10) catch s.vis_mode) % 4);
            } else if (std.mem.eql(u8, key, "show_eq")) {
                s.show_eq = parseBool(val, s.show_eq);
            } else if (std.mem.eql(u8, key, "show_pl")) {
                s.show_pl = parseBool(val, s.show_pl);
            } else if (std.mem.eql(u8, key, "show_remaining")) {
                s.show_remaining = parseBool(val, s.show_remaining);
            } else if (std.mem.eql(u8, key, "vu_peak_hold")) {
                s.vu_peak_hold = parseBool(val, s.vu_peak_hold);
            } else if (std.mem.eql(u8, key, "marquee_speed")) {
                s.marquee_speed = std.math.clamp(std.fmt.parseInt(u32, val, 10) catch s.marquee_speed, 0, 24);
            } else if (std.mem.eql(u8, key, "fps_cap")) {
                const f = std.fmt.parseInt(u32, val, 10) catch s.fps_cap;
                s.fps_cap = if (f <= 35) 30 else if (f >= 100) 120 else 60;
            } else if (std.mem.eql(u8, key, "auto_resume")) {
                s.auto_resume = parseBool(val, s.auto_resume);
            } else if (std.mem.eql(u8, key, "remember_position")) {
                s.remember_position = parseBool(val, s.remember_position);
            } else if (std.mem.eql(u8, key, "remember_playlist")) {
                s.remember_playlist = parseBool(val, s.remember_playlist);
            } else if (std.mem.eql(u8, key, "auto_load_demos")) {
                s.auto_load_demos = parseBool(val, s.auto_load_demos);
            } else if (std.mem.eql(u8, key, "seek_step_sec")) {
                s.seek_step_sec = std.math.clamp(std.fmt.parseInt(u32, val, 10) catch s.seek_step_sec, 1, 60);
            } else if (std.mem.eql(u8, key, "midi_engine")) {
                s.midi_engine = @intCast((std.fmt.parseInt(u8, val, 10) catch s.midi_engine) % midi.MidiEngine.COUNT);
            } else if (std.mem.eql(u8, key, "volume")) {
                s.volume = std.math.clamp(std.fmt.parseInt(u32, val, 10) catch s.volume, 0, 100);
            } else if (std.mem.eql(u8, key, "balance")) {
                s.balance = std.math.clamp(std.fmt.parseInt(i32, val, 10) catch s.balance, -100, 100);
            } else if (std.mem.eql(u8, key, "muted")) {
                s.muted = parseBool(val, s.muted);
            } else if (std.mem.eql(u8, key, "shuffle")) {
                s.shuffle = parseBool(val, s.shuffle);
            } else if (std.mem.eql(u8, key, "repeat")) {
                s.repeat = @intCast((std.fmt.parseInt(u8, val, 10) catch s.repeat) % 3);
            } else if (std.mem.eql(u8, key, "eq_enabled")) {
                s.eq_enabled = parseBool(val, s.eq_enabled);
            } else if (std.mem.eql(u8, key, "eq_preset")) {
                s.eq_preset = (std.fmt.parseInt(usize, val, 10) catch s.eq_preset) % dsp.EQ_PRESETS.len;
            } else if (std.mem.eql(u8, key, "eq_preamp")) {
                s.eq_preamp = std.math.clamp(std.fmt.parseFloat(f32, val) catch s.eq_preamp, -12.0, 12.0);
            } else if (std.mem.startsWith(u8, key, "eq_band_")) {
                const idx = std.fmt.parseInt(usize, key["eq_band_".len..], 10) catch dsp.NUM_EQ_BANDS;
                if (idx < dsp.NUM_EQ_BANDS) {
                    s.eq_bands[idx] = std.math.clamp(std.fmt.parseFloat(f32, val) catch 0.0, -12.0, 12.0);
                }
            } else if (std.mem.eql(u8, key, "last_track_idx")) {
                s.last_track_idx = std.fmt.parseInt(i32, val, 10) catch s.last_track_idx;
            } else if (std.mem.eql(u8, key, "last_pos_sec")) {
                s.last_pos_sec = @max(0.0, std.fmt.parseFloat(f64, val) catch s.last_pos_sec);
            } else if (std.mem.eql(u8, key, "was_playing")) {
                s.was_playing = parseBool(val, s.was_playing);
            } else if (std.mem.eql(u8, key, "nerd_font_notice_seen")) {
                s.nerd_font_notice_seen = parseBool(val, s.nerd_font_notice_seen);
            } else if (std.mem.eql(u8, key, "last_browser_dir")) {
                s.setBrowserDir(val);
            }
        }
        return s;
    }

    pub fn saveSettings(self: *const ConfigStore, s: *const Settings) void {
        var out: std.ArrayList(u8) = .empty;
        defer out.deinit(self.gpa);

        var line_buf: [512]u8 = undefined;
        const a = self.gpa;

        out.appendSlice(a, "# TUI-AMP Persistent Configuration (Winamp-style state)\n") catch return;
        appendFmt(&out, a, &line_buf, "theme_idx={d}\n", .{s.theme_idx});
        appendFmt(&out, a, &line_buf, "vis_mode={d}\n", .{s.vis_mode});
        appendFmt(&out, a, &line_buf, "show_eq={d}\n", .{@intFromBool(s.show_eq)});
        appendFmt(&out, a, &line_buf, "show_pl={d}\n", .{@intFromBool(s.show_pl)});
        appendFmt(&out, a, &line_buf, "show_remaining={d}\n", .{@intFromBool(s.show_remaining)});
        appendFmt(&out, a, &line_buf, "vu_peak_hold={d}\n", .{@intFromBool(s.vu_peak_hold)});
        appendFmt(&out, a, &line_buf, "marquee_speed={d}\n", .{s.marquee_speed});
        appendFmt(&out, a, &line_buf, "fps_cap={d}\n", .{s.fps_cap});

        appendFmt(&out, a, &line_buf, "auto_resume={d}\n", .{@intFromBool(s.auto_resume)});
        appendFmt(&out, a, &line_buf, "remember_position={d}\n", .{@intFromBool(s.remember_position)});
        appendFmt(&out, a, &line_buf, "remember_playlist={d}\n", .{@intFromBool(s.remember_playlist)});
        appendFmt(&out, a, &line_buf, "auto_load_demos={d}\n", .{@intFromBool(s.auto_load_demos)});
        appendFmt(&out, a, &line_buf, "seek_step_sec={d}\n", .{s.seek_step_sec});
        appendFmt(&out, a, &line_buf, "midi_engine={d}\n", .{s.midi_engine});

        appendFmt(&out, a, &line_buf, "volume={d}\n", .{s.volume});
        appendFmt(&out, a, &line_buf, "balance={d}\n", .{s.balance});
        appendFmt(&out, a, &line_buf, "muted={d}\n", .{@intFromBool(s.muted)});
        appendFmt(&out, a, &line_buf, "shuffle={d}\n", .{@intFromBool(s.shuffle)});
        appendFmt(&out, a, &line_buf, "repeat={d}\n", .{s.repeat});

        appendFmt(&out, a, &line_buf, "eq_enabled={d}\n", .{@intFromBool(s.eq_enabled)});
        appendFmt(&out, a, &line_buf, "eq_preset={d}\n", .{s.eq_preset});
        appendFmt(&out, a, &line_buf, "eq_preamp={d:.2}\n", .{s.eq_preamp});
        for (0..dsp.NUM_EQ_BANDS) |i| {
            appendFmt(&out, a, &line_buf, "eq_band_{d}={d:.2}\n", .{ i, s.eq_bands[i] });
        }

        appendFmt(&out, a, &line_buf, "last_track_idx={d}\n", .{s.last_track_idx});
        appendFmt(&out, a, &line_buf, "last_pos_sec={d:.2}\n", .{s.last_pos_sec});
        appendFmt(&out, a, &line_buf, "was_playing={d}\n", .{@intFromBool(s.was_playing)});
        appendFmt(&out, a, &line_buf, "nerd_font_notice_seen={d}\n", .{@intFromBool(s.nerd_font_notice_seen)});
        if (s.last_browser_dir_len > 0) {
            out.appendSlice(a, "last_browser_dir=") catch {};
            out.appendSlice(a, s.browserDirSlice()) catch {};
            out.append(a, '\n') catch {};
        }

        self.writeWholeFile(self.config_path, out.items);
    }

    pub fn savePlaylist(self: *const ConfigStore, playlist: *const pl_mod.Playlist) void {
        var out: std.ArrayList(u8) = .empty;
        defer out.deinit(self.gpa);
        const a = self.gpa;
        var buf: [256]u8 = undefined;

        out.appendSlice(a, "#EXTM3U\n") catch return;
        for (playlist.tracks.items) |tr| {
            if (tr.is_demo) {
                appendFmt(&out, a, &buf, "#EXTINF:{d},{s} - {s}\n", .{
                    @as(i64, @intFromFloat(tr.duration_sec)),
                    tr.artist,
                    tr.display_name,
                });
                appendFmt(&out, a, &buf, "demo://{d}\n", .{tr.demo_idx});
            } else {
                appendFmt(&out, a, &buf, "#EXTINF:{d},{s}\n", .{
                    @as(i64, @intFromFloat(tr.duration_sec)),
                    tr.display_name,
                });
                out.appendSlice(a, tr.path) catch {};
                out.append(a, '\n') catch {};
            }
        }
        self.writeWholeFile(self.playlist_path, out.items);
    }

    pub fn loadPlaylist(self: *const ConfigStore, playlist: *pl_mod.Playlist) usize {
        const content = self.readWholeFile(self.playlist_path) orelse return 0;
        defer self.gpa.free(content);

        var loaded: usize = 0;
        var lines = std.mem.splitScalar(u8, content, '\n');
        while (lines.next()) |raw| {
            const line = std.mem.trim(u8, raw, " \t\r\n");
            if (line.len == 0 or line[0] == '#') continue;

            if (std.mem.startsWith(u8, line, "demo://")) {
                const rest = line["demo://".len..];
                const last_slash = std.mem.lastIndexOfScalar(u8, rest, '/');
                const num_s = if (last_slash) |ls| rest[ls + 1 ..] else rest;
                const demo_idx = std.fmt.parseInt(usize, num_s, 10) catch continue;
                if (demo_idx < synth.DEMO_SONGS.len) {
                    if (playlist.addSingleDemo(demo_idx) catch false) loaded += 1;
                }
            } else {
                // Verify file still exists before adding to restored playlist
                if (std.Io.Dir.cwd().openFile(self.io, line, .{})) |f| {
                    f.close(self.io);
                    if (playlist.addFile(line, false) catch false) loaded += 1;
                } else |_| {}
            }
        }
        return loaded;
    }
};

fn parseBool(val: []const u8, fallback: bool) bool {
    if (std.mem.eql(u8, val, "1") or std.ascii.eqlIgnoreCase(val, "true") or std.ascii.eqlIgnoreCase(val, "on")) return true;
    if (std.mem.eql(u8, val, "0") or std.ascii.eqlIgnoreCase(val, "false") or std.ascii.eqlIgnoreCase(val, "off")) return false;
    return fallback;
}

fn appendFmt(out: *std.ArrayList(u8), gpa: std.mem.Allocator, tmp: []u8, comptime fmt: []const u8, args: anytype) void {
    const s = std.fmt.bufPrint(tmp, fmt, args) catch return;
    out.appendSlice(gpa, s) catch {};
}
