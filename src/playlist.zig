const std = @import("std");
const builtin = @import("builtin");
const audio = @import("audio.zig");
const synth = @import("synth.zig");
const formats = @import("formats.zig");

const is_windows = (builtin.os.tag == .windows);

// Windows Drive Discovery APIs (kernel32 — only linked on Windows)
const win_drives = if (is_windows) struct {
    extern "kernel32" fn GetLogicalDrives() callconv(.winapi) u32;
    extern "kernel32" fn GetDriveTypeW(lpRootPathName: [*:0]const u16) callconv(.winapi) u32;
    extern "kernel32" fn GetVolumeInformationW(
        lpRootPathName: [*:0]const u16,
        lpVolumeNameBuffer: ?[*]u16,
        nVolumeNameSize: u32,
        lpVolumeSerialNumber: ?*u32,
        lpMaximumComponentLength: ?*u32,
        lpFileSystemFlags: ?*u32,
        lpFileSystemNameBuffer: ?[*]u16,
        nFileSystemNameSize: u32,
    ) callconv(.winapi) i32;
} else struct {};

pub const RepeatMode = enum(u8) {
    off = 0,
    all = 1,
    one = 2,

    pub fn next(self: RepeatMode) RepeatMode {
        return switch (self) {
            .off => .all,
            .all => .one,
            .one => .off,
        };
    }

    pub fn label(self: RepeatMode) []const u8 {
        return switch (self) {
            .off => " REP:OFF",
            .all => " REP:ALL",
            .one => " REP:1",
        };
    }
};

pub const Track = struct {
    is_demo: bool = false,
    demo_idx: usize = 0,
    path: []u8,
    display_name: []u8,
    artist: []u8,
    codec: [8]u8 = .{ 'A', 'U', 'D', 0, 0, 0, 0, 0 },
    codec_len: usize = 3,
    duration_sec: f64 = 0.0,
    bitrate_kbps: u32 = 320,
    sample_rate: u32 = 44100,
    probed: bool = false,

    pub fn deinit(self: *Track, gpa: std.mem.Allocator) void {
        gpa.free(self.path);
        gpa.free(self.display_name);
        gpa.free(self.artist);
    }

    pub fn codecSlice(self: *const Track) []const u8 {
        return self.codec[0..self.codec_len];
    }
};

pub fn isSupportedAudio(name: []const u8) bool {
    return formats.isSupported(name);
}

/// Cross-platform path prefix check with directory boundary enforcement
pub fn pathIsInsideFolder(track_path: []const u8, folder_path: []const u8) bool {
    const clean_f = std.mem.trimEnd(u8, folder_path, "\\/");
    if (clean_f.len == 0) {
        // POSIX root "/"
        return !is_windows and track_path.len > 0 and track_path[0] == '/';
    }
    if (track_path.len < clean_f.len) return false;
    for (0..clean_f.len) |i| {
        if (is_windows) {
            var a = std.ascii.toLower(track_path[i]);
            var b = std.ascii.toLower(clean_f[i]);
            if (a == '/') a = '\\';
            if (b == '/') b = '\\';
            if (a != b) return false;
        } else {
            if (track_path[i] != clean_f[i]) return false;
        }
    }
    if (track_path.len == clean_f.len) return true;
    const next_c = track_path[clean_f.len];
    return next_c == '\\' or next_c == '/';
}

fn isFilesystemRoot(p: []const u8) bool {
    if (is_windows) {
        if (p.len == 2 and std.ascii.isAlphabetic(p[0]) and p[1] == ':') return true;
        if (p.len == 3 and std.ascii.isAlphabetic(p[0]) and p[1] == ':' and (p[2] == '\\' or p[2] == '/')) return true;
        return false;
    }
    return std.mem.eql(u8, p, "/");
}

pub const Playlist = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    tracks: std.ArrayList(Track) = .empty,
    current_idx: ?usize = null,
    selected_idx: usize = 0,
    scroll_top: usize = 0,
    shuffle: bool = false,
    repeat: RepeatMode = .all,
    rng: std.Random.DefaultPrng,

    pub fn init(gpa: std.mem.Allocator, io: std.Io) Playlist {
        return .{
            .gpa = gpa,
            .io = io,
            .rng = std.Random.DefaultPrng.init(0x5EED_4A19),
        };
    }

    pub fn deinit(self: *Playlist) void {
        for (self.tracks.items) |*t| t.deinit(self.gpa);
        self.tracks.deinit(self.gpa);
    }

    pub fn clear(self: *Playlist) void {
        for (self.tracks.items) |*t| t.deinit(self.gpa);
        self.tracks.clearRetainingCapacity();
        self.current_idx = null;
        self.selected_idx = 0;
        self.scroll_top = 0;
    }

    pub fn hasExactPath(self: *const Playlist, path: []const u8) bool {
        for (self.tracks.items) |t| {
            if (!t.is_demo and std.ascii.eqlIgnoreCase(t.path, path)) return true;
        }
        return false;
    }

    pub fn hasDemoIdx(self: *const Playlist, demo_idx: usize) bool {
        for (self.tracks.items) |t| {
            if (t.is_demo and t.demo_idx == demo_idx) return true;
        }
        return false;
    }

    pub fn addSingleDemo(self: *Playlist, idx: usize) !bool {
        if (idx >= synth.DEMO_SONGS.len or self.hasDemoIdx(idx)) return false;
        const song = synth.DEMO_SONGS[idx];
        var codec_arr = [8]u8{ 'R', 'A', 'D', 0, 0, 0, 0, 0 };
        const clen = @min(song.format_tag.len, 8);
        @memcpy(codec_arr[0..clen], song.format_tag[0..clen]);

        var path_buf: [64]u8 = undefined;
        const demo_path = std.fmt.bufPrint(&path_buf, "demo://{s}/{d}", .{ @tagName(song.style), idx }) catch "demo://fm-synth";

        const t = Track{
            .is_demo = true,
            .demo_idx = idx,
            .path = try self.gpa.dupe(u8, demo_path),
            .display_name = try self.gpa.dupe(u8, song.title),
            .artist = try self.gpa.dupe(u8, song.artist),
            .codec = codec_arr,
            .codec_len = clen,
            .duration_sec = song.duration_sec,
            .bitrate_kbps = 1411,
            .sample_rate = 44100,
            .probed = true,
        };
        try self.tracks.append(self.gpa, t);
        return true;
    }

    pub fn loadDemoTracks(self: *Playlist) !usize {
        var added: usize = 0;
        for (0..synth.DEMO_SONGS.len) |idx| {
            if (try self.addSingleDemo(idx)) added += 1;
        }
        return added;
    }

    pub fn addFile(self: *Playlist, path: []const u8, probe_now: bool) !bool {
        if (self.hasExactPath(path)) return false;

        const base = std.fs.path.basename(path);
        const ext = std.fs.path.extension(base);
        const stem = if (ext.len > 0 and ext.len < base.len) base[0 .. base.len - ext.len] else base;

        const badge = formats.badgeFor(base);
        var codec_arr = [8]u8{ 'A', 'U', 'D', 0, 0, 0, 0, 0 };
        const clen = @min(badge.len, codec_arr.len);
        @memcpy(codec_arr[0..clen], badge[0..clen]);

        var track = Track{
            .is_demo = false,
            .path = try self.gpa.dupe(u8, path),
            .display_name = try self.gpa.dupe(u8, stem),
            .artist = try self.gpa.dupe(u8, ""),
            .codec = codec_arr,
            .codec_len = clen,
            .duration_sec = 0.0,
            .bitrate_kbps = 0,
            .sample_rate = 44100,
            .probed = false,
        };

        if (probe_now) {
            self.probeTrack(&track);
        }
        try self.tracks.append(self.gpa, track);
        return true;
    }

    pub fn probeTrack(self: *Playlist, track: *Track) void {
        if (track.is_demo or track.probed) return;
        track.probed = true;
        var meta = audio.probeMetadata(self.gpa, self.io, track.path);
        defer meta.deinit(self.gpa);

        if (meta.duration_sec > 0.0) track.duration_sec = meta.duration_sec;
        if (meta.bitrate_kbps > 0) track.bitrate_kbps = meta.bitrate_kbps;
        if (meta.sample_rate > 0) track.sample_rate = meta.sample_rate;
        if (meta.codec_len > 0) {
            track.codec = meta.codec;
            track.codec_len = meta.codec_len;
        }
        if (meta.title) |t| {
            if (self.gpa.dupe(u8, t)) |dup| {
                self.gpa.free(track.display_name);
                track.display_name = dup;
            } else |_| {}
        }
        if (meta.artist) |a| {
            if (self.gpa.dupe(u8, a)) |dup| {
                self.gpa.free(track.artist);
                track.artist = dup;
            } else |_| {}
        }
    }

    pub fn addPath(self: *Playlist, path_str: []const u8) !usize {
        var added: usize = 0;
        if (std.Io.Dir.cwd().openDir(self.io, path_str, .{ .iterate = true })) |dir_val| {
            var dir = dir_val;
            defer dir.close(self.io);
            added += try self.scanDir(path_str, 0, 4);
            return added;
        } else |_| {}

        if (isSupportedAudio(path_str)) {
            if (try self.addFile(path_str, self.tracks.items.len < 8)) added += 1;
        } else {
            if (std.Io.Dir.cwd().openFile(self.io, path_str, .{})) |f| {
                f.close(self.io);
                if (try self.addFile(path_str, self.tracks.items.len < 8)) added += 1;
            } else |_| {}
        }
        return added;
    }

    pub fn addDir(self: *Playlist, dir_path: []const u8, recursive: bool) !usize {
        return self.scanDir(dir_path, 0, if (recursive) 4 else 0);
    }

    fn scanDir(self: *Playlist, dir_path: []const u8, depth: usize, max_depth: usize) !usize {
        if (depth > max_depth) return 0;
        var dir = std.Io.Dir.cwd().openDir(self.io, dir_path, .{ .iterate = true }) catch return 0;
        defer dir.close(self.io);

        var file_names: std.ArrayList([]u8) = .empty;
        var sub_dirs: std.ArrayList([]u8) = .empty;
        defer {
            for (file_names.items) |s| self.gpa.free(s);
            file_names.deinit(self.gpa);
            for (sub_dirs.items) |s| self.gpa.free(s);
            sub_dirs.deinit(self.gpa);
        }

        var it = dir.iterate();
        while (it.next(self.io) catch null) |entry| {
            if (entry.name.len == 0 or entry.name[0] == '.') continue;
            switch (entry.kind) {
                .file => {
                    if (isSupportedAudio(entry.name)) {
                        try file_names.append(self.gpa, try self.gpa.dupe(u8, entry.name));
                    }
                },
                .directory => {
                    if (depth < max_depth) {
                        try sub_dirs.append(self.gpa, try self.gpa.dupe(u8, entry.name));
                    }
                },
                else => {},
            }
        }

        std.mem.sort([]u8, file_names.items, {}, lessStr);
        std.mem.sort([]u8, sub_dirs.items, {}, lessStr);

        var count: usize = 0;
        for (file_names.items) |name| {
            const full = try std.fs.path.join(self.gpa, &.{ dir_path, name });
            defer self.gpa.free(full);
            if (try self.addFile(full, self.tracks.items.len < 6)) {
                count += 1;
            }
        }
        if (depth < max_depth) {
            for (sub_dirs.items) |sub| {
                const full = try std.fs.path.join(self.gpa, &.{ dir_path, sub });
                defer self.gpa.free(full);
                count += try self.scanDir(full, depth + 1, max_depth);
            }
        }
        return count;
    }

    pub fn removeAt(self: *Playlist, idx: usize) bool {
        if (idx >= self.tracks.items.len) return false;
        var removed = self.tracks.orderedRemove(idx);
        removed.deinit(self.gpa);
        if (self.current_idx) |cur| {
            if (cur == idx) {
                self.current_idx = null;
            } else if (cur > idx) {
                self.current_idx = cur - 1;
            }
        }
        if (self.tracks.items.len == 0) {
            self.selected_idx = 0;
            self.scroll_top = 0;
        } else if (self.selected_idx >= self.tracks.items.len) {
            self.selected_idx = self.tracks.items.len - 1;
        }
        return true;
    }

    pub fn removeSelected(self: *Playlist) void {
        _ = self.removeAt(self.selected_idx);
    }

    /// Removes every track inside `folder_path` (including subfolders). Returns count removed.
    pub fn removeFolder(self: *Playlist, folder_path: []const u8) usize {
        var removed_count: usize = 0;
        var i: usize = self.tracks.items.len;
        while (i > 0) {
            i -= 1;
            const tr = &self.tracks.items[i];
            if (!tr.is_demo and pathIsInsideFolder(tr.path, folder_path)) {
                _ = self.removeAt(i);
                removed_count += 1;
            }
        }
        return removed_count;
    }

    /// Winamp-style Remove Folder: removes all tracks sharing the folder of the selected track
    /// (or if selected track is a Demo Synth track, removes all Demo tracks of that same style pack!)
    pub fn removeSelectedFolder(self: *Playlist) struct { count: usize, was_demo: bool } {
        if (self.selected_idx >= self.tracks.items.len) return .{ .count = 0, .was_demo = false };
        const sel = &self.tracks.items[self.selected_idx];

        if (sel.is_demo) {
            const target_style = synth.DEMO_SONGS[sel.demo_idx % synth.DEMO_SONGS.len].style;
            var count: usize = 0;
            var i: usize = self.tracks.items.len;
            while (i > 0) {
                i -= 1;
                const tr = &self.tracks.items[i];
                if (tr.is_demo and synth.DEMO_SONGS[tr.demo_idx % synth.DEMO_SONGS.len].style == target_style) {
                    _ = self.removeAt(i);
                    count += 1;
                }
            }
            return .{ .count = count, .was_demo = true };
        }

        const dir = std.fs.path.dirname(sel.path) orelse return .{ .count = 0, .was_demo = false };
        const dir_copy = self.gpa.dupe(u8, dir) catch return .{ .count = 0, .was_demo = false };
        defer self.gpa.free(dir_copy);
        return .{ .count = self.removeFolder(dir_copy), .was_demo = false };
    }

    pub fn currentTrack(self: *Playlist) ?*Track {
        const idx = self.current_idx orelse return null;
        if (idx >= self.tracks.items.len) return null;
        return &self.tracks.items[idx];
    }

    pub fn nextIndex(self: *Playlist, auto_advance: bool) ?usize {
        const len = self.tracks.items.len;
        if (len == 0) return null;
        const cur = self.current_idx orelse return 0;

        if (auto_advance and self.repeat == .one) {
            return cur;
        }
        if (self.shuffle and len > 1) {
            var pick = self.rng.random().uintLessThan(usize, len);
            if (pick == cur) pick = (pick + 1) % len;
            return pick;
        }
        if (cur + 1 < len) return cur + 1;
        if (self.repeat == .all or !auto_advance) return 0;
        return null;
    }

    pub fn prevIndex(self: *Playlist) ?usize {
        const len = self.tracks.items.len;
        if (len == 0) return null;
        const cur = self.current_idx orelse return 0;
        if (cur > 0) return cur - 1;
        return len - 1;
    }

    pub fn totalDuration(self: *const Playlist) f64 {
        var total: f64 = 0.0;
        for (self.tracks.items) |t| total += t.duration_sec;
        return total;
    }
};

pub const BrowserEntryKind = enum {
    parent,
    drive,
    dir,
    file,
};

pub const BrowserEntry = struct {
    name: []u8, // Display label (e.g., "H:\  [Workspace] (Local)")
    path_token: []u8, // Actual path or filename to join (e.g., "H:\" or "Music")
    kind: BrowserEntryKind,

    pub fn isFolderLike(self: BrowserEntry) bool {
        return self.kind == .dir or self.kind == .drive or self.kind == .parent;
    }
};

pub const FileBrowser = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    open: bool = false,
    in_drives_view: bool = false,
    cwd_path: []u8,
    entries: std.ArrayList(BrowserEntry) = .empty,
    selected: usize = 0,
    scroll: usize = 0,
    status_msg: [112]u8 = @splat(0),
    status_len: usize = 0,

    pub fn init(gpa: std.mem.Allocator, io: std.Io) !FileBrowser {
        var cwd_buf: [std.fs.max_path_bytes]u8 = undefined;
        const cwd = if (std.process.currentPath(io, &cwd_buf)) |n|
            try gpa.dupe(u8, cwd_buf[0..n])
        else |_|
            try gpa.dupe(u8, if (is_windows) "C:\\" else "/");
        var fb = FileBrowser{
            .gpa = gpa,
            .io = io,
            .cwd_path = cwd,
        };
        try fb.refresh();
        return fb;
    }

    pub fn deinit(self: *FileBrowser) void {
        self.clearEntries();
        self.entries.deinit(self.gpa);
        self.gpa.free(self.cwd_path);
    }

    fn clearEntries(self: *FileBrowser) void {
        for (self.entries.items) |e| {
            self.gpa.free(e.name);
            self.gpa.free(e.path_token);
        }
        self.entries.clearRetainingCapacity();
    }

    pub fn setStatus(self: *FileBrowser, msg: []const u8) void {
        const n = @min(msg.len, self.status_msg.len);
        @memcpy(self.status_msg[0..n], msg[0..n]);
        self.status_len = n;
    }

    pub fn statusSlice(self: *const FileBrowser) []const u8 {
        return self.status_msg[0..self.status_len];
    }

    pub fn showDrivesRoot(self: *FileBrowser) !void {
        self.in_drives_view = true;
        try self.refresh();
    }

    pub fn setDirectory(self: *FileBrowser, dir_path: []const u8) void {
        if (dir_path.len == 0) return;
        // Only apply if directory actually exists
        if (std.Io.Dir.cwd().openDir(self.io, dir_path, .{ .iterate = true })) |d| {
            var dir = d;
            dir.close(self.io);
            if (self.gpa.dupe(u8, dir_path)) |dup| {
                self.gpa.free(self.cwd_path);
                self.cwd_path = dup;
                self.in_drives_view = false;
                self.refresh() catch {};
            } else |_| {}
        } else |_| {}
    }

    pub fn refresh(self: *FileBrowser) !void {
        self.clearEntries();
        self.selected = 0;
        self.scroll = 0;

        if (self.in_drives_view) {
            try self.populateDriveRoots();
            return;
        }

        const at_root = isFilesystemRoot(self.cwd_path);
        const parent_label = if (at_root)
            (if (is_windows) "..  [All Drives / My Computer]" else "..  [Drives & Mount Points]")
        else
            "..";
        try self.entries.append(self.gpa, .{
            .name = try self.gpa.dupe(u8, parent_label),
            .path_token = try self.gpa.dupe(u8, ".."),
            .kind = .parent,
        });

        var dir = std.Io.Dir.cwd().openDir(self.io, self.cwd_path, .{ .iterate = true }) catch {
            self.setStatus("Cannot open folder (access denied or unavailable)");
            return;
        };
        defer dir.close(self.io);

        var dirs: std.ArrayList([]u8) = .empty;
        var files: std.ArrayList([]u8) = .empty;
        defer {
            for (dirs.items) |s| self.gpa.free(s);
            dirs.deinit(self.gpa);
            for (files.items) |s| self.gpa.free(s);
            files.deinit(self.gpa);
        }

        var it = dir.iterate();
        while (it.next(self.io) catch null) |entry| {
            if (entry.name.len == 0) continue;
            switch (entry.kind) {
                .directory => try dirs.append(self.gpa, try self.gpa.dupe(u8, entry.name)),
                .file => {
                    if (isSupportedAudio(entry.name)) {
                        try files.append(self.gpa, try self.gpa.dupe(u8, entry.name));
                    }
                },
                else => {},
            }
        }

        std.mem.sort([]u8, dirs.items, {}, lessStr);
        std.mem.sort([]u8, files.items, {}, lessStr);

        for (dirs.items) |d| {
            try self.entries.append(self.gpa, .{
                .name = try self.gpa.dupe(u8, d),
                .path_token = try self.gpa.dupe(u8, d),
                .kind = .dir,
            });
        }
        for (files.items) |f| {
            try self.entries.append(self.gpa, .{
                .name = try self.gpa.dupe(u8, f),
                .path_token = try self.gpa.dupe(u8, f),
                .kind = .file,
            });
        }
    }

    fn populateDriveRoots(self: *FileBrowser) !void {
        if (comptime is_windows) {
            const mask = win_drives.GetLogicalDrives();
            var letter: u8 = 'A';
            while (letter <= 'Z') : (letter += 1) {
                const bit: u32 = @as(u32, 1) << @intCast(letter - 'A');
                if ((mask & bit) == 0) continue;

                const root_w = [_:0]u16{ letter, ':', '\\' };
                const dtype = win_drives.GetDriveTypeW(&root_w);
                const type_str: []const u8 = switch (dtype) {
                    2 => "Removable",
                    3 => "Local Disk",
                    4 => "Network",
                    5 => "CD/DVD",
                    6 => "RAM Disk",
                    else => "Drive",
                };

                var vol_w: [64]u16 = @splat(0);
                var vol_utf8: [128]u8 = @splat(0);
                var vol_len: usize = 0;
                if (win_drives.GetVolumeInformationW(&root_w, &vol_w, 64, null, null, null, null, 0) != 0) {
                    var wlen: usize = 0;
                    while (wlen < 64 and vol_w[wlen] != 0) : (wlen += 1) {}
                    if (wlen > 0) {
                        vol_len = std.unicode.wtf16LeToWtf8(&vol_utf8, vol_w[0..wlen]);
                    }
                }

                var root_buf: [4]u8 = .{ letter, ':', '\\', 0 };
                const root_slice = root_buf[0..3];

                var label_buf: [160]u8 = undefined;
                const display = if (vol_len > 0)
                    (std.fmt.bufPrint(&label_buf, "{s}  [{s}] ({s})", .{ root_slice, vol_utf8[0..vol_len], type_str }) catch root_slice)
                else
                    (std.fmt.bufPrint(&label_buf, "{s}  ({s})", .{ root_slice, type_str }) catch root_slice);

                try self.entries.append(self.gpa, .{
                    .name = try self.gpa.dupe(u8, display),
                    .path_token = try self.gpa.dupe(u8, root_slice),
                    .kind = .drive,
                });
            }
        } else {
            // Linux / macOS: Root filesystem + mounted volumes (/Volumes, /mnt, /media, /home, /Users)
            try self.entries.append(self.gpa, .{
                .name = try self.gpa.dupe(u8, "/  [Root Filesystem]"),
                .path_token = try self.gpa.dupe(u8, "/"),
                .kind = .drive,
            });
            const mount_parents = if (builtin.os.tag == .macos)
                [_][]const u8{ "/Volumes", "/Users" }
            else
                [_][]const u8{ "/home", "/mnt", "/media", "/run/media" };

            for (mount_parents) |mp| {
                var dir = std.Io.Dir.cwd().openDir(self.io, mp, .{ .iterate = true }) catch continue;
                defer dir.close(self.io);
                var it = dir.iterate();
                while (it.next(self.io) catch null) |entry| {
                    if (entry.kind != .directory or entry.name.len == 0 or entry.name[0] == '.') continue;
                    const full = try std.fs.path.join(self.gpa, &.{ mp, entry.name });
                    var lbl_buf: [192]u8 = undefined;
                    const lbl = std.fmt.bufPrint(&lbl_buf, "{s}  ({s})", .{ full, entry.name }) catch full;
                    try self.entries.append(self.gpa, .{
                        .name = try self.gpa.dupe(u8, lbl),
                        .path_token = full,
                        .kind = .drive,
                    });
                }
            }
        }
    }

    pub fn goParent(self: *FileBrowser) !void {
        if (self.in_drives_view) return;
        if (isFilesystemRoot(self.cwd_path)) {
            self.in_drives_view = true;
            try self.refresh();
            return;
        }
        if (std.fs.path.dirname(self.cwd_path)) |parent| {
            const need_slash = is_windows and (parent.len == 2 and parent[1] == ':');
            const dup = if (need_slash)
                try std.fmt.allocPrint(self.gpa, "{s}\\", .{parent})
            else
                try self.gpa.dupe(u8, parent);
            self.gpa.free(self.cwd_path);
            self.cwd_path = dup;
            try self.refresh();
        } else {
            self.in_drives_view = true;
            try self.refresh();
        }
    }

    /// Returns allocated path for the target folder of Add/Remove Folder action
    pub fn targetFolderForAction(self: *const FileBrowser) !?[]u8 {
        if (self.selected >= self.entries.items.len) {
            if (self.in_drives_view) return null;
            return try self.gpa.dupe(u8, self.cwd_path);
        }
        const entry = self.entries.items[self.selected];
        return switch (entry.kind) {
            .drive => try self.gpa.dupe(u8, entry.path_token),
            .dir => try std.fs.path.join(self.gpa, &.{ self.cwd_path, entry.path_token }),
            .parent, .file => if (self.in_drives_view) null else try self.gpa.dupe(u8, self.cwd_path),
        };
    }

    /// Returns allocated file path if a file was chosen, or `null` if navigated into a folder/drive
    pub fn enterSelected(self: *FileBrowser) !?[]u8 {
        if (self.selected >= self.entries.items.len) return null;
        const entry = self.entries.items[self.selected];
        switch (entry.kind) {
            .parent => {
                try self.goParent();
                return null;
            },
            .drive => {
                const next_dir = try self.gpa.dupe(u8, entry.path_token);
                self.gpa.free(self.cwd_path);
                self.cwd_path = next_dir;
                self.in_drives_view = false;
                try self.refresh();
                return null;
            },
            .dir => {
                const full = try std.fs.path.join(self.gpa, &.{ self.cwd_path, entry.path_token });
                self.gpa.free(self.cwd_path);
                self.cwd_path = full;
                self.in_drives_view = false;
                try self.refresh();
                return null;
            },
            .file => {
                return try std.fs.path.join(self.gpa, &.{ self.cwd_path, entry.path_token });
            },
        }
    }

    /// Returns allocated path of highlighted file/dir without navigating into it (for queuing with Space/+)
    pub fn selectedEntryPath(self: *const FileBrowser) !?[]u8 {
        if (self.selected >= self.entries.items.len) return null;
        const entry = self.entries.items[self.selected];
        return switch (entry.kind) {
            .parent => null,
            .drive => try self.gpa.dupe(u8, entry.path_token),
            .dir, .file => try std.fs.path.join(self.gpa, &.{ self.cwd_path, entry.path_token }),
        };
    }
};

pub fn isDirectory(io: std.Io, path_str: []const u8) bool {
    if (std.Io.Dir.cwd().openDir(io, path_str, .{})) |dir_val| {
        var dir = dir_val;
        dir.close(io);
        return true;
    } else |_| return false;
}

pub fn countSubdirs(io: std.Io, dir_path: []const u8) usize {
    var dir = std.Io.Dir.cwd().openDir(io, dir_path, .{ .iterate = true }) catch return 0;
    defer dir.close(io);
    var count: usize = 0;
    var it = dir.iterate();
    while (it.next(io) catch null) |entry| {
        if (entry.name.len == 0 or entry.name[0] == '.') continue;
        if (entry.kind == .directory) count += 1;
    }
    return count;
}

fn lessStr(_: void, a: []u8, b: []u8) bool {
    return std.ascii.lessThanIgnoreCase(a, b);
}
