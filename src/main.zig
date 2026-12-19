const std = @import("std");
const builtin = @import("builtin");
const term_mod = @import("term.zig");
const themes = @import("themes.zig");
const dsp = @import("dsp.zig");
const audio = @import("audio.zig");
const midi = @import("midi.zig");
const pl_mod = @import("playlist.zig");
const formats = @import("formats.zig");
const config = @import("config.zig");
const ui = @import("ui.zig");

pub fn main(init: std.process.Init) !void {
    if (comptime builtin.os.tag != .windows) {
        // Ignore SIGPIPE so probing/failing over POSIX audio sinks (paplay/pw-cat/aplay) never terminates the app
        const sa = std.posix.Sigaction{
            .handler = .{ .handler = std.posix.SIG.IGN },
            .mask = std.posix.sigemptyset(),
            .flags = 0,
        };
        std.posix.sigaction(std.posix.SIG.PIPE, &sa, null);
    }

    const gpa = init.gpa;
    const io = init.io;

    // Parse CLI arguments
    var cli_paths: std.ArrayList([]u8) = .empty;
    defer {
        for (cli_paths.items) |p| gpa.free(p);
        cli_paths.deinit(gpa);
    }

    var start_demo = false;
    var show_cli_help = false;

    var arg_it = try init.minimal.args.iterateAllocator(gpa);
    defer arg_it.deinit();
    _ = arg_it.skip(); // exe name
    while (arg_it.next()) |arg| {
        if (std.mem.eql(u8, arg, "--help") or std.mem.eql(u8, arg, "-h")) {
            show_cli_help = true;
        } else if (std.mem.eql(u8, arg, "--demo")) {
            start_demo = true;
        } else {
            try cli_paths.append(gpa, try gpa.dupe(u8, arg));
        }
    }

    if (show_cli_help) {
        const help_txt =
            \\TUI-AMP v1.2.1 — Winamp + AdTracker II / RAD Terminal Music Player (Zig)
            \\
            \\Usage:
            \\  tui-amp [files or folders...]
            \\  tui-amp --demo
            \\
            \\Supported formats (165+ via 6-Engine Built-in MIDI Synth + FFmpeg/openmpt/gme + vgmstream + zxtune123):
            \\  Modern/Hi-Res: FLAC, WAV, AIFF, ALAC, WV, APE, TTA, TAK, SHN, DSD, QOA, LC3, MP3, OGG, OPUS, M4A, AAC, WMA
            \\  Trackers:      MOD, XM, S3M, IT, MPTM, MED, STM, MTM, 669, OKT, FAR, ULT, AMF, UMX, J2B, MO3, PSM...
            \\  Consoles:      NES(NSF), SNES(SPC), GB(GBS), Mega Drive(VGM/VGZ/GYM), PS1(PSF/XA/STR/VAG), PS2/3/PSP,
            \\                 N64(USF/ADX), GBA(GSF), NDS(2SF), GC/Wii/3DS/Switch(BRSTM/BFSTM/BCSTM/DSP/HPS), Saturn, DC
            \\  Retro/MIDI:    C64(SID), AdLib OPL2(RAD/A2M/DRO/HSC/D00), PCE(HES), MSX(KSS), ZX(AY), Atari(SAP), MIDI
            \\
            \\Controls:
            \\  Space / X / C  Play/Pause     Z / B         Prev/Next
            \\  V / 1..4       Visualizers    T             Cycle 6 Retro Themes
            \\  E / P          EQ On/Preset   Tab           Focus EQ / Playlist
            \\  O              File Browser   D             Load OPL2/RAD Demo Synth
            \\  Ctrl+P / F4    Preferences    I / F2        About TUI-AMP
            \\  ?              Help Overlay   Q             Quit
            \\
        ;
        var out_buf: [2048]u8 = undefined;
        var stdout_w = std.Io.File.stdout().writer(io, &out_buf);
        try stdout_w.interface.writeAll(help_txt);
        try stdout_w.interface.flush();
        return;
    }

    // Core subsystems + Persistent Winamp-style State
    var store = try config.ConfigStore.init(gpa, io, init.environ_map);
    defer store.deinit();

    var settings = store.loadSettings();

    var eq = dsp.GraphicEq.init();
    var analyzer = dsp.Analyzer.init();

    var playlist = pl_mod.Playlist.init(gpa, io);
    defer playlist.deinit();

    var browser = try pl_mod.FileBrowser.init(gpa, io);
    defer browser.deinit();

    var engine = try audio.AudioEngine.init(gpa, io, &eq, &analyzer);
    defer engine.deinit();
    try engine.start();

    var term = try term_mod.Terminal.init(gpa);
    defer term.deinit();

    var view = ui.AppView{};
    applySettingsToApp(&settings, &view, &eq, engine, &playlist, &browser);

    // First-run Nerd Fonts prerequisite notice (shown once until dismissed)
    if (!settings.nerd_font_notice_seen) {
        view.show_welcome = true;
    }

    // Winamp-style startup: CLI args replace playlist; no args resumes last session & playlist!
    if (cli_paths.items.len > 0) {
        for (cli_paths.items) |p| {
            _ = playlist.addPath(p) catch 0;
        }
        if (playlist.tracks.items.len > 0) {
            playTrackIndexAt(&playlist, engine, 0, 0.0);
        }
    } else if (start_demo) {
        _ = try playlist.loadDemoTracks();
        if (playlist.tracks.items.len > 0) {
            playTrackIndexAt(&playlist, engine, 0, 0.0);
        }
    } else {
        var restored_pl: usize = 0;
        if (settings.remember_playlist) {
            restored_pl = store.loadPlaylist(&playlist);
        }
        const first_run_demos = (playlist.tracks.items.len == 0 and settings.auto_load_demos);
        if (first_run_demos) {
            _ = try playlist.loadDemoTracks();
        }

        if (playlist.tracks.items.len > 0) {
            const target_idx: usize = if (restored_pl > 0 and settings.last_track_idx >= 0 and @as(usize, @intCast(settings.last_track_idx)) < playlist.tracks.items.len)
                @intCast(settings.last_track_idx)
            else
                0;
            const resume_sec: f64 = if (restored_pl > 0 and settings.remember_position) settings.last_pos_sec else 0.0;
            playlist.selected_idx = target_idx;
            playlist.current_idx = target_idx;

            if (first_run_demos or (settings.auto_resume and settings.was_playing)) {
                playTrackIndexAt(&playlist, engine, target_idx, resume_sec);
                if (first_run_demos) {
                    view.setToast("12 Built-in RAD/OPL2/FT2 Tracks loaded! [O]Browse Drives [F4]Settings [T]Themes");
                } else if (resume_sec > 1.0) {
                    view.setToast("Resumed previous Winamp session & playlist!");
                }
            } else if (restored_pl > 0) {
                view.setToast("Restored last playlist — press [Space] to play, [F4] for Settings");
            }
        }
    }

    // Always persist full state & playlist on clean exit!
    defer persistState(&store, &settings, &view, &eq, engine, &playlist, &browser);

    var running = true;
    var autosave_accum: f32 = 0.0;
    var last_ts = std.Io.Timestamp.now(io, .awake);

    // Main UI Loop (respects configured FPS cap: 30 / 60 / 120)
    while (running) {
        const now_ts = std.Io.Timestamp.now(io, .awake);
        const dt_ns = last_ts.durationTo(now_ts).nanoseconds;
        last_ts = now_ts;
        const dt: f32 = std.math.clamp(@as(f32, @floatFromInt(dt_ns)) / 1_000_000_000.0, 0.005, 0.08);

        // Poll all queued console input events
        while (true) {
            const ev = term.pollEvent();
            switch (ev) {
                .none => break,
                .resize => |sz| {
                    try term.resizeBuffers(sz.w, sz.h);
                },
                .key => |ke| {
                    if (!handleKey(ke, &view, &playlist, &browser, engine, &eq, &settings, &store)) {
                        running = false;
                        break;
                    }
                },
                .mouse => |me| {
                    handleMouse(me, &view, &playlist, &browser, engine, &eq, &settings, &store);
                },
            }
        }
        if (!running) break;

        _ = try term.checkResize();

        // Auto-advance playlist when track finishes
        if (engine.takeTrackEnded()) {
            if (playlist.nextIndex(true)) |next_i| {
                playTrackIndexAt(&playlist, engine, next_i, 0.0);
            }
        }

        // Update animations & DSP real-time analyzer
        view.anim_time += dt;
        if (engine.getState() == .playing and settings.marquee_speed > 0) {
            view.marquee_offset += dt * @as(f32, @floatFromInt(settings.marquee_speed));
        }
        if (view.toast_timer > 0.0) {
            view.toast_timer = @max(0.0, view.toast_timer - dt);
        }

        // Periodic background state autosave (every 10 seconds)
        autosave_accum += dt;
        if (autosave_accum >= 10.0) {
            autosave_accum = 0.0;
            persistState(&store, &settings, &view, &eq, engine, &playlist, &browser);
        }

        const live_override = engine.getTrackerSnapshot();
        analyzer.update(dt, engine.getState() == .playing, live_override);

        // Render and flush diff frame
        ui.render(&term, &view, engine, &eq, &analyzer, &playlist, &browser, &settings, store.config_path);
        try term.flush();

        const sleep_ms: u32 = if (settings.fps_cap <= 35) 33 else if (settings.fps_cap >= 100) 8 else 16;
        term_mod.sleepMs(sleep_ms);
    }
}

fn applySettingsToApp(
    s: *const config.Settings,
    view: *ui.AppView,
    eq: *dsp.GraphicEq,
    engine: *audio.AudioEngine,
    playlist: *pl_mod.Playlist,
    browser: *pl_mod.FileBrowser,
) void {
    view.theme_idx = s.theme_idx % themes.themes.len;
    view.vis_mode = @enumFromInt(s.vis_mode % 4);
    view.show_eq = s.show_eq;
    view.show_pl = s.show_pl;
    view.show_remaining = s.show_remaining;

    engine.setVolume(@intCast(s.volume));
    engine.setBalance(s.balance);
    engine.muted.store(s.muted, .release);
    engine.setMidiEngine(midi.MidiEngine.fromInt(s.midi_engine));

    playlist.shuffle = s.shuffle;
    playlist.repeat = @enumFromInt(s.repeat % 3);

    eq.enabled = s.eq_enabled;
    eq.preset_idx = s.eq_preset % dsp.EQ_PRESETS.len;
    eq.preamp_db = s.eq_preamp;
    eq.gains_db = s.eq_bands;
    eq.dirty.store(true, .release);

    if (s.last_browser_dir_len > 0) {
        browser.setDirectory(s.browserDirSlice());
    }
}

fn syncSettingsFromApp(
    s: *config.Settings,
    view: *const ui.AppView,
    eq: *const dsp.GraphicEq,
    engine: *audio.AudioEngine,
    playlist: *const pl_mod.Playlist,
    browser: *const pl_mod.FileBrowser,
) void {
    s.theme_idx = view.theme_idx % themes.themes.len;
    s.vis_mode = @intFromEnum(view.vis_mode);
    s.show_eq = view.show_eq;
    s.show_pl = view.show_pl;
    s.show_remaining = view.show_remaining;

    s.volume = engine.getVolume();
    s.balance = engine.getBalance();
    s.muted = engine.isMuted();
    s.midi_engine = @intFromEnum(engine.getMidiEngine());

    s.shuffle = playlist.shuffle;
    s.repeat = @intFromEnum(playlist.repeat);

    s.eq_enabled = eq.enabled;
    s.eq_preset = eq.preset_idx;
    s.eq_preamp = eq.preamp_db;
    s.eq_bands = eq.gains_db;

    s.last_track_idx = if (playlist.current_idx) |ci| @intCast(ci) else -1;
    s.last_pos_sec = engine.getPositionSec();
    s.was_playing = (engine.getState() == .playing);
    if (!browser.in_drives_view) {
        s.setBrowserDir(browser.cwd_path);
    }
}

fn persistState(
    store: *const config.ConfigStore,
    s: *config.Settings,
    view: *const ui.AppView,
    eq: *const dsp.GraphicEq,
    engine: *audio.AudioEngine,
    playlist: *const pl_mod.Playlist,
    browser: *const pl_mod.FileBrowser,
) void {
    syncSettingsFromApp(s, view, eq, engine, playlist, browser);
    store.saveSettings(s);
    if (s.remember_playlist) {
        store.savePlaylist(playlist);
    }
}

fn playTrackIndex(playlist: *pl_mod.Playlist, engine: *audio.AudioEngine, idx: usize) void {
    playTrackIndexAt(playlist, engine, idx, 0.0);
}

fn playTrackIndexAt(playlist: *pl_mod.Playlist, engine: *audio.AudioEngine, idx: usize, start_sec: f64) void {
    if (idx >= playlist.tracks.items.len) return;
    playlist.current_idx = idx;
    playlist.selected_idx = idx;
    const track = &playlist.tracks.items[idx];
    if (track.is_demo) {
        engine.playDemo(track.demo_idx, start_sec);
    } else {
        playlist.probeTrack(track);
        engine.playFile(track.path, start_sec);
    }
}

fn handleKey(
    ke: term_mod.KeyEvent,
    view: *ui.AppView,
    playlist: *pl_mod.Playlist,
    browser: *pl_mod.FileBrowser,
    engine: *audio.AudioEngine,
    eq: *dsp.GraphicEq,
    settings: *config.Settings,
    store: *const config.ConfigStore,
) bool {
    if (ke.ctrl and (ke.ch == 'c' or ke.ch == 'C' or ke.ch == 3)) return false;
    // Winamp classic Ctrl+P opens/closes Preferences!
    if (ke.ctrl and (ke.ch == 'p' or ke.ch == 'P' or ke.ch == 16)) {
        view.show_settings = !view.show_settings;
        if (view.show_settings) {
            view.show_about = false;
            view.show_help = false;
            browser.open = false;
        }
        return true;
    }

    // Modal: First-Run Welcome & Nerd Fonts Prerequisite Notice
    if (view.show_welcome) {
        switch (ke.code) {
            .enter, .escape => {
                view.show_welcome = false;
                settings.nerd_font_notice_seen = true;
                persistState(store, settings, view, eq, engine, playlist, browser);
            },
            .char => {
                const raw: u8 = if (ke.ch < 128) @intCast(ke.ch) else 0;
                const c = std.ascii.toLower(raw);
                if (c == ' ' or c == 'y' or c == 'q') {
                    view.show_welcome = false;
                    settings.nerd_font_notice_seen = true;
                    persistState(store, settings, view, eq, engine, playlist, browser);
                }
            },
            else => {},
        }
        return true;
    }

    // Modal: Preferences / Settings
    if (view.show_settings) {
        switch (ke.code) {
            .escape, .f4 => {
                persistState(store, settings, view, eq, engine, playlist, browser);
                view.show_settings = false;
            },
            .up => {
                if (view.settings_selected > 0) view.settings_selected -= 1;
            },
            .down => {
                if (view.settings_selected + 1 < ui.SETTINGS_COUNT) view.settings_selected += 1;
            },
            .left => adjustSettingItem(view.settings_selected, -1, settings, view, eq, engine),
            .right, .enter => adjustSettingItem(view.settings_selected, 1, settings, view, eq, engine),
            .char => {
                const raw: u8 = if (ke.ch < 128) @intCast(ke.ch) else 0;
                const c = std.ascii.toLower(raw);
                if (c == 'q' or c == 'g') {
                    persistState(store, settings, view, eq, engine, playlist, browser);
                    view.show_settings = false;
                } else if (c == 'j') {
                    if (view.settings_selected + 1 < ui.SETTINGS_COUNT) view.settings_selected += 1;
                } else if (c == 'k') {
                    if (view.settings_selected > 0) view.settings_selected -= 1;
                } else if (c == ' ') {
                    adjustSettingItem(view.settings_selected, 1, settings, view, eq, engine);
                } else if (c == 's') {
                    persistState(store, settings, view, eq, engine, playlist, browser);
                    view.setToast("Settings & playlist saved to config.ini!");
                } else if (c == 'r') {
                    settings.resetDefaults();
                    applySettingsToApp(settings, view, eq, engine, playlist, browser);
                    view.setToast("Preferences reset to defaults");
                }
            },
            else => {},
        }
        return true;
    }

    // Modal: About overlay
    if (view.show_about) {
        if (ke.code == .escape or ke.code == .enter or ke.code == .f2 or ke.ch == 'i' or ke.ch == 'I' or ke.ch == 'q' or ke.ch == 'Q' or ke.ch == ' ') {
            view.show_about = false;
        }
        return true;
    }

    // Modal: Help overlay
    if (view.show_help) {
        if (ke.code == .escape or ke.ch == '?' or ke.ch == 'h' or ke.ch == 'H' or ke.ch == 'q' or ke.ch == 'Q') {
            view.show_help = false;
        }
        return true;
    }

    // Modal: Subfolder Recursive Add Confirmation (over File Browser)
    if (view.pending_add_dir.active) {
        switch (ke.code) {
            .escape => {
                view.pending_add_dir.clear();
                browser.setStatus("Cancelled folder add.");
            },
            .enter => {
                var pcopy: [std.fs.max_path_bytes]u8 = undefined;
                const plen = view.pending_add_dir.path_len;
                @memcpy(pcopy[0..plen], view.pending_add_dir.path_buf[0..plen]);
                view.pending_add_dir.clear();
                executeAddDirWithMode(browser, playlist, engine, view, pcopy[0..plen], true);
            },
            .char => {
                const c = std.ascii.toLower(@truncate(ke.ch));
                if (c == 'r' or c == 'y') {
                    var pcopy: [std.fs.max_path_bytes]u8 = undefined;
                    const plen = view.pending_add_dir.path_len;
                    @memcpy(pcopy[0..plen], view.pending_add_dir.path_buf[0..plen]);
                    view.pending_add_dir.clear();
                    executeAddDirWithMode(browser, playlist, engine, view, pcopy[0..plen], true);
                } else if (c == 'f' or c == 'n') {
                    var pcopy: [std.fs.max_path_bytes]u8 = undefined;
                    const plen = view.pending_add_dir.path_len;
                    @memcpy(pcopy[0..plen], view.pending_add_dir.path_buf[0..plen]);
                    view.pending_add_dir.clear();
                    executeAddDirWithMode(browser, playlist, engine, view, pcopy[0..plen], false);
                } else if (c == 'q') {
                    view.pending_add_dir.clear();
                    browser.setStatus("Cancelled folder add.");
                }
            },
            else => {},
        }
        return true;
    }

    // Modal: File Browser (Multi-Drive Browser + Add/Remove Folder + Remove All)
    if (browser.open) {
        switch (ke.code) {
            .escape => browser.open = false,
            .up => {
                if (browser.selected > 0) browser.selected -= 1;
            },
            .down => {
                if (browser.selected + 1 < browser.entries.items.len) browser.selected += 1;
            },
            .page_up => {
                browser.selected = browser.selected -| 10;
            },
            .page_down => {
                if (browser.entries.items.len > 0) {
                    browser.selected = @min(browser.entries.items.len - 1, browser.selected + 10);
                }
            },
            .home => {
                browser.showDrivesRoot() catch {};
                browser.setStatus("Showing all mounted drives & roots");
            },
            .backspace => {
                browser.goParent() catch {};
            },
            .delete => {
                if (ke.shift) {
                    engine.stop();
                    playlist.clear();
                    browser.setStatus("Cleared all tracks from playlist.");
                    view.setToast("Removed all tracks from playlist");
                } else {
                    browserRemoveFolderAction(browser, playlist, engine, view);
                }
            },
            .enter => {
                if (browser.enterSelected() catch null) |file_path| {
                    defer browser.gpa.free(file_path);
                    const start_idx = playlist.tracks.items.len;
                    const added = playlist.addFile(file_path, true) catch false;
                    if (added and playlist.tracks.items.len > start_idx) {
                        playTrackIndex(playlist, engine, start_idx);
                        browser.open = false;
                        view.setToast("Added & playing track");
                    } else {
                        // Already in playlist: find and play it
                        for (playlist.tracks.items, 0..) |t, ti| {
                            if (!t.is_demo and std.ascii.eqlIgnoreCase(t.path, file_path)) {
                                playTrackIndex(playlist, engine, ti);
                                browser.open = false;
                                break;
                            }
                        }
                    }
                }
            },
            .char => {
                const c = std.ascii.toLower(@truncate(ke.ch));
                if (c == 'q') {
                    browser.open = false;
                } else if (c == 'g') {
                    browser.showDrivesRoot() catch {};
                    browser.setStatus("Showing all mounted Windows drives");
                } else if (c == 'a') {
                    browserAddFolderAction(browser, playlist, engine, view);
                } else if (c == 'r') {
                    browserRemoveFolderAction(browser, playlist, engine, view);
                } else if (c == 'x') {
                    engine.stop();
                    playlist.clear();
                    browser.setStatus("Cleared all tracks from playlist.");
                    view.setToast("Removed all tracks from playlist");
                } else if (c == ' ' or c == '+') {
                    if (browser.selectedEntryPath() catch null) |target_path| {
                        defer browser.gpa.free(target_path);
                        if (pl_mod.isDirectory(playlist.io, target_path)) {
                            const sub_n = pl_mod.countSubdirs(playlist.io, target_path);
                            if (sub_n > 0) {
                                view.pending_add_dir.set(target_path, sub_n);
                            } else {
                                executeAddDirWithMode(browser, playlist, engine, view, target_path, false);
                            }
                        } else {
                            const before = playlist.tracks.items.len;
                            const added = playlist.addPath(target_path) catch 0;
                            var msg: [80]u8 = undefined;
                            if (added > 0) {
                                const s = std.fmt.bufPrint(&msg, "Queued +{d} track(s) to playlist", .{added}) catch "Queued!";
                                browser.setStatus(s);
                                view.setToast(s);
                                if (playlist.current_idx == null and before < playlist.tracks.items.len) {
                                    playTrackIndex(playlist, engine, before);
                                }
                            } else {
                                browser.setStatus("Already in playlist or no supported audio found.");
                            }
                        }
                    }
                } else if (c == 'j') {
                    if (browser.selected + 1 < browser.entries.items.len) browser.selected += 1;
                } else if (c == 'k') {
                    if (browser.selected > 0) browser.selected -= 1;
                }
            },
            else => {},
        }
        return true;
    }

    // Normal Deck Controls
    switch (ke.code) {
        .escape => return false,
        .tab => {
            view.focus = if (view.focus == .playlist) .equalizer else .playlist;
            view.setToast(if (view.focus == .equalizer) "Focus: 10-Band Equalizer (Left/Right select band, Up/Down +/- dB)" else "Focus: Playlist Editor");
            return true;
        },
        .enter => {
            if (view.focus == .playlist and playlist.tracks.items.len > 0) {
                playTrackIndex(playlist, engine, playlist.selected_idx);
            }
            return true;
        },
        .delete => {
            if (ke.shift) {
                engine.stop();
                playlist.clear();
                view.setToast("Removed all tracks from playlist");
            } else if (view.focus == .playlist) {
                const was_cur = (playlist.current_idx != null and playlist.current_idx.? == playlist.selected_idx);
                playlist.removeSelected();
                if (was_cur) engine.stop();
                view.setToast("Removed track from playlist");
            }
            return true;
        },
        .up => {
            if (view.focus == .equalizer) {
                adjustSelectedEq(eq, view.eq_selected_col, 1.0);
            } else if (playlist.selected_idx > 0) {
                playlist.selected_idx -= 1;
            }
            return true;
        },
        .down => {
            if (view.focus == .equalizer) {
                adjustSelectedEq(eq, view.eq_selected_col, -1.0);
            } else if (playlist.selected_idx + 1 < playlist.tracks.items.len) {
                playlist.selected_idx += 1;
            }
            return true;
        },
        .left => {
            if (ke.shift) {
                stepSubsong(engine, view, -1);
            } else if (view.focus == .equalizer) {
                if (view.eq_selected_col > 0) view.eq_selected_col -= 1;
            } else {
                const pos = engine.getPositionSec();
                const step_f: f64 = @floatFromInt(settings.seek_step_sec);
                engine.seekTo(@max(0.0, pos - step_f));
            }
            return true;
        },
        .right => {
            if (ke.shift) {
                stepSubsong(engine, view, 1);
            } else if (view.focus == .equalizer) {
                if (view.eq_selected_col < dsp.NUM_EQ_BANDS) view.eq_selected_col += 1;
            } else {
                const pos = engine.getPositionSec();
                const step_f: f64 = @floatFromInt(settings.seek_step_sec);
                engine.seekTo(pos + step_f);
            }
            return true;
        },
        .page_up => {
            playlist.selected_idx = playlist.selected_idx -| 8;
            return true;
        },
        .page_down => {
            if (playlist.tracks.items.len > 0) {
                playlist.selected_idx = @min(playlist.tracks.items.len - 1, playlist.selected_idx + 8);
            }
            return true;
        },
        .f1 => {
            view.show_help = !view.show_help;
            return true;
        },
        .f2 => {
            view.show_about = !view.show_about;
            return true;
        },
        .f4 => {
            view.show_settings = !view.show_settings;
            return true;
        },
        .char => {
            const raw: u8 = if (ke.ch < 128) @intCast(ke.ch) else 0;
            const c = std.ascii.toLower(raw);
            switch (c) {
                'q' => return false,
                ' ' => {
                    if (engine.getState() == .stopped and playlist.tracks.items.len > 0) {
                        playTrackIndex(playlist, engine, playlist.current_idx orelse playlist.selected_idx);
                    } else {
                        engine.togglePause();
                    }
                },
                'c' => {
                    if (ke.shift) {
                        engine.stop();
                        playlist.clear();
                        view.setToast("Playlist cleared");
                    } else if (engine.getState() == .stopped and playlist.tracks.items.len > 0) {
                        playTrackIndex(playlist, engine, playlist.current_idx orelse playlist.selected_idx);
                    } else {
                        engine.togglePause();
                    }
                },
                'x' => {
                    if (engine.getState() == .paused) {
                        engine.resumePlayback();
                    } else if (playlist.tracks.items.len > 0) {
                        playTrackIndex(playlist, engine, playlist.current_idx orelse playlist.selected_idx);
                    }
                },
                's' => {
                    engine.stop();
                },
                'z', '<', ',' => {
                    if (playlist.prevIndex()) |pi| playTrackIndex(playlist, engine, pi);
                },
                'b', '>', '.' => {
                    if (playlist.nextIndex(false)) |ni| playTrackIndex(playlist, engine, ni);
                },
                '+', '=' => {
                    engine.setVolume(@as(i32, @intCast(engine.getVolume())) + 5);
                },
                '-', '_' => {
                    engine.setVolume(@as(i32, @intCast(engine.getVolume())) - 5);
                },
                '(' => stepSubsong(engine, view, -1),
                ')' => stepSubsong(engine, view, 1),
                '[' => {
                    engine.setBalance(engine.getBalance() - 10);
                },
                ']' => {
                    engine.setBalance(engine.getBalance() + 10);
                },
                'm' => {
                    engine.toggleMute();
                    view.setToast(if (engine.isMuted()) "Audio Muted" else "Audio Unmuted");
                },
                'v' => {
                    view.vis_mode = view.vis_mode.next();
                    var b: [48]u8 = undefined;
                    view.setToast(std.fmt.bufPrint(&b, "Visualizer: {s}", .{view.vis_mode.label()}) catch "Visualizer");
                },
                '1' => view.vis_mode = .winamp_fft,
                '2' => view.vis_mode = .adtracker,
                '3' => view.vis_mode = .oscilloscope,
                '4' => view.vis_mode = .waterfall,
                't' => {
                    view.theme_idx = (view.theme_idx + 1) % themes.themes.len;
                    var b: [64]u8 = undefined;
                    view.setToast(std.fmt.bufPrint(&b, "Theme: {s}", .{view.theme().name}) catch "Theme");
                },
                'y' => {
                    const cur = engine.getMidiEngine();
                    const next_eng = if (ke.shift) cur.prev() else cur.next();
                    engine.setMidiEngine(next_eng);
                    settings.midi_engine = @intFromEnum(next_eng);
                    var b: [72]u8 = undefined;
                    view.setToast(std.fmt.bufPrint(&b, "MIDI Synth: {s}", .{next_eng.name()}) catch "MIDI Synth");
                },
                'e' => {
                    eq.enabled = !eq.enabled;
                    view.setToast(if (eq.enabled) "10-Band Graphic EQ: ON" else "10-Band Graphic EQ: BYPASSED");
                },
                'p' => {
                    const next_p = (eq.preset_idx + 1) % dsp.EQ_PRESETS.len;
                    eq.applyPreset(next_p);
                    var b: [64]u8 = undefined;
                    view.setToast(std.fmt.bufPrint(&b, "EQ Preset: {s}", .{dsp.EQ_PRESETS[next_p].name}) catch "EQ Preset");
                },
                'r' => {
                    playlist.repeat = playlist.repeat.next();
                    view.setToast(playlist.repeat.label());
                },
                'f' => {
                    playlist.shuffle = !playlist.shuffle;
                    view.setToast(if (playlist.shuffle) "Shuffle: ON" else "Shuffle: OFF");
                },
                'o', 'l' => {
                    browser.open = true;
                    browser.refresh() catch {};
                },
                'd' => {
                    if (ke.shift) {
                        playlistRemoveFolderAction(playlist, engine, view);
                    } else {
                        const start = playlist.tracks.items.len;
                        const added = playlist.loadDemoTracks() catch 0;
                        if (added > 0) {
                            var b: [80]u8 = undefined;
                            view.setToast(std.fmt.bufPrint(&b, "Loaded +{d} built-in RAD/OPL2/FT2 Demo tracks!", .{added}) catch "Loaded demos!");
                            if (playlist.current_idx == null and start < playlist.tracks.items.len) {
                                playTrackIndex(playlist, engine, start);
                            }
                        } else {
                            view.setToast("All 12 built-in FM/Tracker Demo tracks are already in playlist");
                        }
                    }
                },
                '?', 'h' => {
                    view.show_help = !view.show_help;
                },
                'i' => {
                    view.show_about = !view.show_about;
                },
                'g' => {
                    view.show_settings = !view.show_settings;
                },
                'j' => {
                    if (view.focus == .playlist and playlist.selected_idx + 1 < playlist.tracks.items.len) {
                        playlist.selected_idx += 1;
                    }
                },
                'k' => {
                    if (view.focus == .playlist and playlist.selected_idx > 0) {
                        playlist.selected_idx -= 1;
                    }
                },
                else => {},
            }
        },
        else => {},
    }
    return true;
}

fn stepSubsong(engine: *audio.AudioEngine, view: *ui.AppView, delta: i32) void {
    const cur: i32 = @intCast(engine.getSubsong());
    const next_s: u32 = @intCast(std.math.clamp(cur + delta, 0, 255));
    engine.setSubsong(next_s);
    var b: [48]u8 = undefined;
    view.setToast(std.fmt.bufPrint(&b, "Subsong #{d:0>2}", .{next_s + 1}) catch "Subsong");
}

fn adjustSelectedEq(eq: *dsp.GraphicEq, col: usize, delta_db: f32) void {
    if (col == 0) {
        eq.setPreamp(eq.preamp_db + delta_db);
    } else {
        const b = col - 1;
        if (b < dsp.NUM_EQ_BANDS) {
            eq.setBand(b, eq.gains_db[b] + delta_db);
        }
    }
}

fn executeAddDirWithMode(
    browser: *pl_mod.FileBrowser,
    playlist: *pl_mod.Playlist,
    engine: *audio.AudioEngine,
    view: *ui.AppView,
    folder: []const u8,
    recursive: bool,
) void {
    const before = playlist.tracks.items.len;
    const added = playlist.addDir(folder, recursive) catch 0;
    var msg: [128]u8 = undefined;
    const mode_lbl: []const u8 = if (recursive) " (recursive)" else " (folder only)";
    if (added > 0) {
        const s = std.fmt.bufPrint(&msg, "+Added {d} track(s){s} from {s}", .{ added, mode_lbl, folder }) catch "+Added folder!";
        browser.setStatus(s);
        view.setToast(s);
        if (playlist.current_idx == null and before < playlist.tracks.items.len) {
            playTrackIndex(playlist, engine, before);
        }
    } else {
        const s = std.fmt.bufPrint(&msg, "No new supported audio files{s} in {s}", .{ mode_lbl, folder }) catch "No new audio files found.";
        browser.setStatus(s);
    }
}

fn browserAddFolderAction(
    browser: *pl_mod.FileBrowser,
    playlist: *pl_mod.Playlist,
    engine: *audio.AudioEngine,
    view: *ui.AppView,
) void {
    const folder_opt = browser.targetFolderForAction() catch null;
    const folder = folder_opt orelse {
        browser.setStatus("Select a drive or folder first.");
        return;
    };
    defer browser.gpa.free(folder);

    const sub_n = pl_mod.countSubdirs(playlist.io, folder);
    if (sub_n > 0) {
        view.pending_add_dir.set(folder, sub_n);
        return;
    }
    executeAddDirWithMode(browser, playlist, engine, view, folder, false);
}

fn browserRemoveFolderAction(
    browser: *pl_mod.FileBrowser,
    playlist: *pl_mod.Playlist,
    engine: *audio.AudioEngine,
    view: *ui.AppView,
) void {
    const folder_opt = browser.targetFolderForAction() catch null;
    const folder = folder_opt orelse {
        browser.setStatus("Select a drive or folder first.");
        return;
    };
    defer browser.gpa.free(folder);

    const had_cur = playlist.current_idx != null;
    const removed = playlist.removeFolder(folder);
    if (had_cur and playlist.current_idx == null) engine.stop();
    var msg: [96]u8 = undefined;
    if (removed > 0) {
        const s = std.fmt.bufPrint(&msg, "-Removed {d} track(s) from {s}", .{ removed, folder }) catch "-Removed folder!";
        browser.setStatus(s);
        view.setToast(s);
    } else {
        const s = std.fmt.bufPrint(&msg, "No playlist tracks belong to {s}", .{folder}) catch "Folder not in playlist.";
        browser.setStatus(s);
    }
}

fn playlistRemoveFolderAction(
    playlist: *pl_mod.Playlist,
    engine: *audio.AudioEngine,
    view: *ui.AppView,
) void {
    const had_cur = playlist.current_idx != null;
    const res = playlist.removeSelectedFolder();
    if (had_cur and playlist.current_idx == null) engine.stop();
    var msg: [96]u8 = undefined;
    if (res.count > 0) {
        const s = if (res.was_demo)
            (std.fmt.bufPrint(&msg, "-Removed {d} Demo tracks from style pack", .{res.count}) catch "-Removed Demo pack")
        else
            (std.fmt.bufPrint(&msg, "-Removed {d} track(s) from folder", .{res.count}) catch "-Removed folder");
        view.setToast(s);
    } else {
        view.setToast("Nothing to remove");
    }
}

fn adjustSettingItem(idx: usize, dir: i32, s: *config.Settings, view: *ui.AppView, eq: *dsp.GraphicEq, engine: *audio.AudioEngine) void {
    const fwd = (dir >= 0);
    switch (idx) {
        0 => {
            const n = themes.themes.len;
            view.theme_idx = if (fwd) (view.theme_idx + 1) % n else (view.theme_idx + n - 1) % n;
        },
        1 => {
            const cur = @intFromEnum(view.vis_mode);
            view.vis_mode = @enumFromInt(if (fwd) (cur + 1) % 4 else (cur + 3) % 4);
        },
        2 => {
            const cur = midi.MidiEngine.fromInt(s.midi_engine);
            const next_e = if (fwd) cur.next() else cur.prev();
            s.midi_engine = @intFromEnum(next_e);
            engine.setMidiEngine(next_e);
        },
        3 => s.auto_resume = !s.auto_resume,
        4 => s.remember_position = !s.remember_position,
        5 => s.remember_playlist = !s.remember_playlist,
        6 => s.auto_load_demos = !s.auto_load_demos,
        7 => eq.enabled = !eq.enabled,
        8 => {
            const n = dsp.EQ_PRESETS.len;
            const next_p = if (fwd) (eq.preset_idx + 1) % n else (eq.preset_idx + n - 1) % n;
            eq.applyPreset(next_p);
        },
        9 => {
            const steps = [_]u32{ 1, 2, 5, 10, 15, 30 };
            var cur_i: usize = 2;
            for (steps, 0..) |v, i| {
                if (v == s.seek_step_sec) cur_i = i;
            }
            const next_i = if (fwd) (cur_i + 1) % steps.len else (cur_i + steps.len - 1) % steps.len;
            s.seek_step_sec = steps[next_i];
        },
        10 => {
            const speeds = [_]u32{ 0, 4, 8, 14 };
            var cur_i: usize = 2;
            for (speeds, 0..) |v, i| {
                if (v == s.marquee_speed) cur_i = i;
            }
            const next_i = if (fwd) (cur_i + 1) % speeds.len else (cur_i + speeds.len - 1) % speeds.len;
            s.marquee_speed = speeds[next_i];
        },
        11 => s.vu_peak_hold = !s.vu_peak_hold,
        12 => {
            const fps_opts = [_]u32{ 30, 60, 120 };
            var cur_i: usize = 1;
            for (fps_opts, 0..) |v, i| {
                if (v == s.fps_cap) cur_i = i;
            }
            const next_i = if (fwd) (cur_i + 1) % fps_opts.len else (cur_i + fps_opts.len - 1) % fps_opts.len;
            s.fps_cap = fps_opts[next_i];
        },
        13 => view.show_eq = !view.show_eq,
        14 => view.show_pl = !view.show_pl,
        15 => view.show_remaining = !view.show_remaining,
        else => {},
    }
}

fn handleMouse(
    me: term_mod.MouseEvent,
    view: *ui.AppView,
    playlist: *pl_mod.Playlist,
    browser: *pl_mod.FileBrowser,
    engine: *audio.AudioEngine,
    eq: *dsp.GraphicEq,
    settings: *config.Settings,
    store: *const config.ConfigStore,
) void {
    const mx: i32 = @intCast(me.x);
    const my: i32 = @intCast(me.y);
    const h = &view.hits;

    if (view.show_welcome) {
        if (me.kind == .left_down or me.kind == .double_click) {
            view.show_welcome = false;
            settings.nerd_font_notice_seen = true;
            persistState(store, settings, view, eq, engine, playlist, browser);
        }
        return;
    }

    if (view.show_settings) {
        if (me.kind == .wheel_up and view.settings_selected > 0) view.settings_selected -= 1;
        if (me.kind == .wheel_down and view.settings_selected + 1 < ui.SETTINGS_COUNT) view.settings_selected += 1;
        if (me.kind == .left_down or me.kind == .double_click) {
            if (h.cfg_btn_close.contains(mx, my)) {
                persistState(store, settings, view, eq, engine, playlist, browser);
                view.show_settings = false;
                return;
            } else if (h.cfg_btn_save.contains(mx, my)) {
                persistState(store, settings, view, eq, engine, playlist, browser);
                view.setToast("Settings & playlist saved to config.ini!");
                return;
            } else if (h.cfg_btn_reset.contains(mx, my)) {
                settings.resetDefaults();
                applySettingsToApp(settings, view, eq, engine, playlist, browser);
                view.setToast("Preferences reset to defaults");
                return;
            } else if (h.cfg_list.contains(mx, my)) {
                const rel: usize = @intCast(my - h.cfg_list.y);
                const idx = view.settings_scroll + rel;
                if (idx < ui.SETTINGS_COUNT) {
                    view.settings_selected = idx;
                    adjustSettingItem(idx, 1, settings, view, eq, engine);
                }
                return;
            }
        }
        return;
    }

    if (view.show_about) {
        if (me.kind == .left_down) view.show_about = false;
        return;
    }

    if (view.show_help) {
        if (me.kind == .left_down) view.show_help = false;
        return;
    }

    if (view.pending_add_dir.active) {
        if (me.kind == .left_down or me.kind == .double_click) {
            if (h.confirm_btn_recursive.contains(mx, my)) {
                var pcopy: [std.fs.max_path_bytes]u8 = undefined;
                const plen = view.pending_add_dir.path_len;
                @memcpy(pcopy[0..plen], view.pending_add_dir.path_buf[0..plen]);
                view.pending_add_dir.clear();
                executeAddDirWithMode(browser, playlist, engine, view, pcopy[0..plen], true);
            } else if (h.confirm_btn_flat.contains(mx, my)) {
                var pcopy: [std.fs.max_path_bytes]u8 = undefined;
                const plen = view.pending_add_dir.path_len;
                @memcpy(pcopy[0..plen], view.pending_add_dir.path_buf[0..plen]);
                view.pending_add_dir.clear();
                executeAddDirWithMode(browser, playlist, engine, view, pcopy[0..plen], false);
            } else if (h.confirm_btn_cancel.contains(mx, my)) {
                view.pending_add_dir.clear();
                browser.setStatus("Cancelled folder add.");
            }
        }
        return;
    }

    if (browser.open) {
        if (me.kind == .wheel_up and browser.selected > 0) browser.selected -= 1;
        if (me.kind == .wheel_down and browser.selected + 1 < browser.entries.items.len) browser.selected += 1;
        if (me.kind == .left_down) {
            if (h.br_btn_close.contains(mx, my)) {
                browser.open = false;
                return;
            } else if (h.br_btn_drives.contains(mx, my)) {
                browser.showDrivesRoot() catch {};
                browser.setStatus("Showing all mounted drives & roots");
                return;
            } else if (h.br_btn_add_dir.contains(mx, my)) {
                browserAddFolderAction(browser, playlist, engine, view);
                return;
            } else if (h.br_btn_rem_dir.contains(mx, my)) {
                browserRemoveFolderAction(browser, playlist, engine, view);
                return;
            } else if (h.br_btn_clr_all.contains(mx, my)) {
                engine.stop();
                playlist.clear();
                browser.setStatus("Cleared all tracks from playlist.");
                view.setToast("Removed all tracks from playlist");
                return;
            }
        }
        if ((me.kind == .left_down or me.kind == .double_click) and h.browser_list.contains(mx, my)) {
            const rel: usize = @intCast(my - h.browser_list.y);
            const idx = browser.scroll + rel;
            if (idx < browser.entries.items.len) {
                browser.selected = idx;
                if (me.kind == .double_click) {
                    if (browser.enterSelected() catch null) |file_path| {
                        defer browser.gpa.free(file_path);
                        const start_idx = playlist.tracks.items.len;
                        const added = playlist.addFile(file_path, true) catch false;
                        if (added and playlist.tracks.items.len > start_idx) {
                            playTrackIndex(playlist, engine, start_idx);
                            browser.open = false;
                        } else {
                            for (playlist.tracks.items, 0..) |t, ti| {
                                if (!t.is_demo and std.ascii.eqlIgnoreCase(t.path, file_path)) {
                                    playTrackIndex(playlist, engine, ti);
                                    browser.open = false;
                                    break;
                                }
                            }
                        }
                    }
                }
            }
        }
        return;
    }

    // Mouse wheel scrolls playlist or adjusts volume
    if (me.kind == .wheel_up or me.kind == .wheel_down) {
        if (h.pl_list.contains(mx, my)) {
            if (me.kind == .wheel_up and playlist.selected_idx > 0) {
                playlist.selected_idx -= 1;
            } else if (me.kind == .wheel_down and playlist.selected_idx + 1 < playlist.tracks.items.len) {
                playlist.selected_idx += 1;
            }
        } else {
            const delta: i32 = if (me.kind == .wheel_up) 5 else -5;
            engine.setVolume(@as(i32, @intCast(engine.getVolume())) + delta);
        }
        return;
    }

    // Draggable sliders (Volume, Balance, Seek, EQ Faders)
    if (me.kind == .left_down or me.kind == .left_drag) {
        if (h.vol_bar.contains(mx, my)) {
            const pct = @divTrunc((mx - h.vol_bar.x) * 100, @max(1, h.vol_bar.w - 1));
            engine.setVolume(pct);
            return;
        }
        if (h.bal_bar.contains(mx, my)) {
            const bal = @divTrunc((mx - h.bal_bar.x) * 200, @max(1, h.bal_bar.w - 1)) - 100;
            engine.setBalance(bal);
            return;
        }
        if (h.seek_bar.contains(mx, my)) {
            if (playlist.currentTrack()) |ct| {
                if (ct.duration_sec > 0.0) {
                    const frac = @as(f64, @floatFromInt(mx - h.seek_bar.x)) / @as(f64, @floatFromInt(@max(1, h.seek_bar.w - 1)));
                    engine.seekTo(std.math.clamp(frac, 0.0, 1.0) * ct.duration_sec);
                }
            }
            return;
        }
        if (h.eq_preamp.contains(mx, my)) {
            view.focus = .equalizer;
            view.eq_selected_col = 0;
            const norm = 1.0 - (@as(f32, @floatFromInt(my - h.eq_preamp.y)) / @as(f32, @floatFromInt(@max(1, h.eq_preamp.h - 1))));
            eq.setPreamp(norm * 24.0 - 12.0);
            return;
        }
        for (0..dsp.NUM_EQ_BANDS) |b| {
            const r = h.eq_bands[b];
            if (r.contains(mx, my)) {
                view.focus = .equalizer;
                view.eq_selected_col = b + 1;
                const norm = 1.0 - (@as(f32, @floatFromInt(my - r.y)) / @as(f32, @floatFromInt(@max(1, r.h - 1))));
                eq.setBand(b, norm * 24.0 - 12.0);
                return;
            }
        }
    }

    if (me.kind != .left_down and me.kind != .double_click) return;

    // Clickable Buttons & Panels
    for (0..4) |ti| {
        if (h.btn_vis_tabs[ti].contains(mx, my)) {
            view.vis_mode = @enumFromInt(ti);
            var b: [48]u8 = undefined;
            view.setToast(std.fmt.bufPrint(&b, "Visualizer: {s}", .{view.vis_mode.label()}) catch "Visualizer");
            return;
        }
    }
    if (h.btn_sub_prev.contains(mx, my)) {
        stepSubsong(engine, view, -1);
    } else if (h.btn_sub_next.contains(mx, my)) {
        stepSubsong(engine, view, 1);
    } else if (h.btn_midi_engine.contains(mx, my)) {
        const next_eng = engine.getMidiEngine().next();
        engine.setMidiEngine(next_eng);
        settings.midi_engine = @intFromEnum(next_eng);
        var b: [72]u8 = undefined;
        view.setToast(std.fmt.bufPrint(&b, "MIDI Synth: {s}", .{next_eng.name()}) catch "MIDI Synth");
    } else if (h.btn_prev.contains(mx, my)) {
        if (playlist.prevIndex()) |pi| playTrackIndex(playlist, engine, pi);
    } else if (h.btn_play.contains(mx, my)) {
        if (engine.getState() == .paused) {
            engine.resumePlayback();
        } else if (playlist.tracks.items.len > 0) {
            playTrackIndex(playlist, engine, playlist.current_idx orelse playlist.selected_idx);
        }
    } else if (h.btn_pause.contains(mx, my)) {
        engine.togglePause();
    } else if (h.btn_stop.contains(mx, my)) {
        engine.stop();
    } else if (h.btn_next.contains(mx, my)) {
        if (playlist.nextIndex(false)) |ni| playTrackIndex(playlist, engine, ni);
    } else if (h.btn_open.contains(mx, my)) {
        browser.open = true;
        browser.refresh() catch {};
    } else if (h.btn_shuf.contains(mx, my)) {
        playlist.shuffle = !playlist.shuffle;
        view.setToast(if (playlist.shuffle) "Shuffle: ON" else "Shuffle: OFF");
    } else if (h.btn_rep.contains(mx, my)) {
        playlist.repeat = playlist.repeat.next();
        view.setToast(playlist.repeat.label());
    } else if (h.btn_theme.contains(mx, my)) {
        view.theme_idx = (view.theme_idx + 1) % themes.themes.len;
        var b: [64]u8 = undefined;
        view.setToast(std.fmt.bufPrint(&b, "Theme: {s}", .{view.theme().name}) catch "Theme");
    } else if (h.btn_vis.contains(mx, my) or h.vis_area.contains(mx, my)) {
        view.vis_mode = view.vis_mode.next();
        var b: [48]u8 = undefined;
        view.setToast(std.fmt.bufPrint(&b, "Visualizer: {s}", .{view.vis_mode.label()}) catch "Visualizer");
    } else if (h.btn_eq_panel.contains(mx, my)) {
        view.show_eq = !view.show_eq;
    } else if (h.btn_pl_panel.contains(mx, my)) {
        view.show_pl = !view.show_pl;
    } else if (h.btn_eq_toggle.contains(mx, my)) {
        eq.enabled = !eq.enabled;
        view.setToast(if (eq.enabled) "10-Band Graphic EQ: ON" else "10-Band Graphic EQ: BYPASSED");
    } else if (h.btn_eq_preset.contains(mx, my)) {
        const next_p = (eq.preset_idx + 1) % dsp.EQ_PRESETS.len;
        eq.applyPreset(next_p);
        var b: [64]u8 = undefined;
        view.setToast(std.fmt.bufPrint(&b, "EQ Preset: {s}", .{dsp.EQ_PRESETS[next_p].name}) catch "EQ Preset");
    } else if (h.btn_demo.contains(mx, my) or h.pl_btn_demo.contains(mx, my)) {
        const start = playlist.tracks.items.len;
        const added = playlist.loadDemoTracks() catch 0;
        if (added > 0) {
            var b: [80]u8 = undefined;
            view.setToast(std.fmt.bufPrint(&b, "Loaded +{d} built-in RAD/OPL2/FT2 Demo tracks!", .{added}) catch "Loaded demos!");
            if (playlist.current_idx == null and start < playlist.tracks.items.len) playTrackIndex(playlist, engine, start);
        } else {
            view.setToast("All 12 built-in FM/Tracker Demo tracks are already in playlist");
        }
    } else if (h.pl_btn_add.contains(mx, my)) {
        browser.open = true;
        browser.refresh() catch {};
    } else if (h.pl_btn_rem.contains(mx, my)) {
        const was_cur = (playlist.current_idx != null and playlist.current_idx.? == playlist.selected_idx);
        playlist.removeSelected();
        if (was_cur) engine.stop();
        view.setToast("Removed track from playlist");
    } else if (h.pl_btn_rem_dir.contains(mx, my)) {
        playlistRemoveFolderAction(playlist, engine, view);
    } else if (h.pl_btn_clr.contains(mx, my)) {
        engine.stop();
        playlist.clear();
        view.setToast("Playlist cleared");
    } else if (h.btn_settings.contains(mx, my)) {
        view.show_settings = !view.show_settings;
    } else if (h.btn_about.contains(mx, my)) {
        view.show_about = !view.show_about;
    } else if (h.btn_help.contains(mx, my)) {
        view.show_help = !view.show_help;
    } else if (h.time_lcd.contains(mx, my)) {
        view.show_remaining = !view.show_remaining;
    } else if (h.pl_list.contains(mx, my)) {
        view.focus = .playlist;
        const rel: usize = @intCast(my - h.pl_list.y);
        const idx = playlist.scroll_top + rel;
        if (idx < playlist.tracks.items.len) {
            const same = (playlist.selected_idx == idx);
            playlist.selected_idx = idx;
            if (me.kind == .double_click or same) {
                playTrackIndex(playlist, engine, idx);
            }
        }
    }
}

test "synth, dsp analyzer, and full UI render across all visualizers and themes" {
    _ = dsp;
    const gpa = std.testing.allocator;
    const io = std.testing.io;

    var eq = dsp.GraphicEq.init();
    eq.applyPreset(1); // Winamp Rock
    var analyzer = dsp.Analyzer.init();

    // Verify all 3 built-in FM synth songs produce live stereo audio
    const synth_mod = @import("synth.zig");
    var buf_l: [1024]f32 = undefined;
    var buf_r: [1024]f32 = undefined;
    for (0..synth_mod.DEMO_SONGS.len) |song_i| {
        var fm = synth_mod.FmSynth.init(song_i);
        var energy: f32 = 0.0;
        for (0..4) |_| {
            _ = fm.renderStereo(&buf_l, &buf_r);
            for (0..1024) |k| {
                const eq_out = eq.processFrame(buf_l[k], buf_r[k]);
                buf_l[k] = eq_out.l;
                buf_r[k] = eq_out.r;
                energy += @abs(eq_out.l) + @abs(eq_out.r);
            }
            analyzer.pushSamples(&buf_l, &buf_r);
        }
        try std.testing.expect(energy > 50.0);
        analyzer.update(0.016, true, fm.snapshot);
    }

    try std.testing.expect(analyzer.vu_l > 0.05);
    try std.testing.expect(analyzer.vu_r > 0.05);

    // Render all 4 visualizer modes & 5 themes across multiple screen sizes without panics
    var playlist = pl_mod.Playlist.init(gpa, io);
    defer playlist.deinit();
    const demo_loaded = try playlist.loadDemoTracks();
    try std.testing.expectEqual(@as(usize, 12), demo_loaded);
    playlist.current_idx = 0;

    var browser = try pl_mod.FileBrowser.init(gpa, io);
    defer browser.deinit();
    try browser.showDrivesRoot();
    try std.testing.expect(browser.entries.items.len >= 1);

    var engine = try audio.AudioEngine.init(gpa, io, &eq, &analyzer);
    defer gpa.destroy(engine);
    engine.play_state.store(@intFromEnum(audio.PlayState.playing), .release);

    var term = term_mod.Terminal{
        .allocator = gpa,
        .is_tty = false,
    };
    defer term.deinit();

    const sizes = [_][2]u16{ .{ 60, 20 }, .{ 100, 30 }, .{ 140, 40 } };
    var view = ui.AppView{};
    var settings = config.Settings{};
    for (sizes) |sz| {
        try term.resizeBuffers(sz[0], sz[1]);
        for (0..themes.themes.len) |ti| {
            view.theme_idx = ti;
            for (0..4) |vm| {
                view.vis_mode = @enumFromInt(vm);
                ui.render(&term, &view, engine, &eq, &analyzer, &playlist, &browser, &settings, "config.ini");
            }
        }
    }
    // Also exercise modal overlays (Welcome, Settings, About, Help, Drives Browser)
    view.show_welcome = true;
    ui.render(&term, &view, engine, &eq, &analyzer, &playlist, &browser, &settings, "config.ini");
    view.show_welcome = false;
    view.show_settings = true;
    ui.render(&term, &view, engine, &eq, &analyzer, &playlist, &browser, &settings, "config.ini");
    view.show_settings = false;
    view.show_about = true;
    ui.render(&term, &view, engine, &eq, &analyzer, &playlist, &browser, &settings, "config.ini");
    view.show_about = false;
    view.show_help = true;
    ui.render(&term, &view, engine, &eq, &analyzer, &playlist, &browser, &settings, "config.ini");
    view.show_help = false;
    // Render Drives view & Recursive-Add Subfolder Confirmation modal
    browser.open = true;
    ui.render(&term, &view, engine, &eq, &analyzer, &playlist, &browser, &settings, "config.ini");
    view.pending_add_dir.set("H:\\Music\\Retro", 3);
    ui.render(&term, &view, engine, &eq, &analyzer, &playlist, &browser, &settings, "config.ini");
    view.pending_add_dir.clear();
    browser.open = false;

    // Verify Settings + M3U8 Playlist persistence round-trip
    var test_store = try config.ConfigStore.initInDir(gpa, io, ".zig-cache/test-config");
    defer test_store.deinit();
    settings.theme_idx = 2;
    settings.vis_mode = 3;
    settings.volume = 67;
    settings.seek_step_sec = 10;
    settings.midi_engine = 3; // NES 8-Bit
    settings.last_track_idx = 4;
    settings.last_pos_sec = 42.5;
    settings.was_playing = true;
    test_store.saveSettings(&settings);
    test_store.savePlaylist(&playlist);

    const loaded_s = test_store.loadSettings();
    try std.testing.expectEqual(@as(usize, 2), loaded_s.theme_idx);
    try std.testing.expectEqual(@as(u8, 3), loaded_s.vis_mode);
    try std.testing.expectEqual(@as(u32, 67), loaded_s.volume);
    try std.testing.expectEqual(@as(u32, 10), loaded_s.seek_step_sec);
    try std.testing.expectEqual(@as(u8, 3), loaded_s.midi_engine);
    try std.testing.expectEqual(@as(i32, 4), loaded_s.last_track_idx);
    try std.testing.expect(loaded_s.last_pos_sec > 42.0 and loaded_s.last_pos_sec < 43.0);

    var reloaded_pl = pl_mod.Playlist.init(gpa, io);
    defer reloaded_pl.deinit();
    const pl_n = test_store.loadPlaylist(&reloaded_pl);
    try std.testing.expectEqual(@as(usize, 12), pl_n);

    // Verify Windows folder prefix matching & removeFolder behavior
    try std.testing.expect(pl_mod.pathIsInsideFolder("H:\\Music\\Rock\\song.mp3", "h:\\music"));
    try std.testing.expect(!pl_mod.pathIsInsideFolder("H:\\Music2\\song.mp3", "H:\\Music"));
    const rem_demo = playlist.removeSelectedFolder();
    try std.testing.expectEqual(@as(usize, 4), rem_demo.count);
    // Verify universal 165+ format registry covers consoles, trackers, retro & modern audio
    try std.testing.expectEqualStrings("NES", formats.badgeFor("megaman2.nsf"));
    try std.testing.expectEqualStrings("SNES", formats.badgeFor("chrono_trigger.spc"));
    try std.testing.expectEqualStrings("GB", formats.badgeFor("tetris.gbs"));
    try std.testing.expectEqualStrings("VGM", formats.badgeFor("green_hill_zone.vgm"));
    try std.testing.expectEqualStrings("MD", formats.badgeFor("streets_of_rage.gym"));
    try std.testing.expectEqualStrings("PS1", formats.badgeFor("ff7_battle.psf"));
    try std.testing.expectEqualStrings("PS1", formats.badgeFor("castlevania.xa"));
    try std.testing.expectEqualStrings("N64", formats.badgeFor("ocarina.usf"));
    try std.testing.expectEqualStrings("WII", formats.badgeFor("galaxy.brstm"));
    try std.testing.expectEqualStrings("GCN", formats.badgeFor("melee.hps"));
    try std.testing.expectEqualStrings("C64", formats.badgeFor("commando.sid"));
    try std.testing.expectEqualStrings("RAD", formats.badgeFor("adlib_song.rad"));
    try std.testing.expectEqualStrings("XM", formats.badgeFor("keygen.xm"));
    try std.testing.expectEqualStrings("FLAC", formats.badgeFor("album.flac"));
    try std.testing.expectEqualStrings("LC3", formats.badgeFor("modern.lc3"));
    try std.testing.expectEqualStrings("MIDI", formats.badgeFor("doom_e1m1.mid"));
    try std.testing.expectEqualStrings("MIDI", formats.badgeFor("canyon.rmi"));
}

comptime {
    _ = midi;
}
