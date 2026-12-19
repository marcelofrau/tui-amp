const std = @import("std");
const term_mod = @import("term.zig");
const themes = @import("themes.zig");
const dsp = @import("dsp.zig");
const audio = @import("audio.zig");
const pl_mod = @import("playlist.zig");
const formats = @import("formats.zig");
const ui = @import("ui.zig");

pub fn main(init: std.process.Init) !void {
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
            \\TUI-AMP v1.0 — Winamp + AdTracker II / RAD Terminal Music Player (Zig)
            \\
            \\Usage:
            \\  tui-amp [files or folders...]
            \\  tui-amp --demo
            \\
            \\Supported formats (165+ via FFmpeg/libopenmpt/libgme + vgmstream + zxtune123):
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
            \\  ?              Help Overlay   Q             Quit
            \\
        ;
        var out_buf: [2048]u8 = undefined;
        var stdout_w = std.Io.File.stdout().writer(io, &out_buf);
        try stdout_w.interface.writeAll(help_txt);
        try stdout_w.interface.flush();
        return;
    }

    // Core subsystems
    var eq = dsp.GraphicEq.init();
    var analyzer = dsp.Analyzer.init();

    var playlist = pl_mod.Playlist.init(gpa, io);
    defer playlist.deinit();

    for (cli_paths.items) |p| {
        _ = playlist.addPath(p) catch 0;
    }
    if (playlist.tracks.items.len == 0 or start_demo) {
        _ = try playlist.loadDemoTracks();
    }

    var browser = try pl_mod.FileBrowser.init(gpa, io);
    defer browser.deinit();

    var engine = try audio.AudioEngine.init(gpa, io, &eq, &analyzer);
    defer engine.deinit();
    try engine.start();

    var term = try term_mod.Terminal.init(gpa);
    defer term.deinit();

    var view = ui.AppView{};
    if (playlist.tracks.items.len > 0) {
        playTrackIndex(&playlist, engine, 0);
        if (playlist.tracks.items[0].is_demo) {
            view.setToast("12 Built-in RAD/OPL2/FT2 Tracks loaded! [O]Browse Drives [V]Vis [T]Themes");
        }
    }

    var running = true;
    var last_ts = std.Io.Timestamp.now(io, .awake);

    // Main 60 FPS TUI Loop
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
                    if (!handleKey(ke, &view, &playlist, &browser, engine, &eq)) {
                        running = false;
                        break;
                    }
                },
                .mouse => |me| {
                    handleMouse(me, &view, &playlist, &browser, engine, &eq);
                },
            }
        }
        if (!running) break;

        _ = try term.checkResize();

        // Auto-advance playlist when track finishes
        if (engine.takeTrackEnded()) {
            if (playlist.nextIndex(true)) |next_i| {
                playTrackIndex(&playlist, engine, next_i);
            }
        }

        // Update animations & DSP real-time analyzer
        view.anim_time += dt;
        if (engine.getState() == .playing) {
            view.marquee_offset += dt * 7.5;
        }
        if (view.toast_timer > 0.0) {
            view.toast_timer = @max(0.0, view.toast_timer - dt);
        }

        const live_override = engine.getTrackerSnapshot();
        analyzer.update(dt, engine.getState() == .playing, live_override);

        // Render and flush diff frame
        ui.render(&term, &view, engine, &eq, &analyzer, &playlist, &browser);
        try term.flush();

        // ~60 FPS frame pacing
        term_mod.Sleep(16);
    }
}

fn playTrackIndex(playlist: *pl_mod.Playlist, engine: *audio.AudioEngine, idx: usize) void {
    if (idx >= playlist.tracks.items.len) return;
    playlist.current_idx = idx;
    playlist.selected_idx = idx;
    const track = &playlist.tracks.items[idx];
    if (track.is_demo) {
        engine.playDemo(track.demo_idx, 0.0);
    } else {
        playlist.probeTrack(track);
        engine.playFile(track.path, 0.0);
    }
}

fn handleKey(
    ke: term_mod.KeyEvent,
    view: *ui.AppView,
    playlist: *pl_mod.Playlist,
    browser: *pl_mod.FileBrowser,
    engine: *audio.AudioEngine,
    eq: *dsp.GraphicEq,
) bool {
    if (ke.ctrl and (ke.ch == 'c' or ke.ch == 'C' or ke.ch == 3)) return false;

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

    // Modal: File Browser (Multi-Drive Windows Browser + Add/Remove Folder)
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
                browser.setStatus("Showing all mounted Windows drives");
            },
            .backspace => {
                browser.goParent() catch {};
            },
            .delete => {
                browserRemoveFolderAction(browser, playlist, engine, view);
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
                } else if (c == ' ' or c == '+') {
                    if (browser.selectedEntryPath() catch null) |target_path| {
                        defer browser.gpa.free(target_path);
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
            if (view.focus == .playlist) {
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
                engine.seekTo(@max(0.0, pos - 5.0));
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
                engine.seekTo(pos + 5.0);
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

    const before = playlist.tracks.items.len;
    const added = playlist.addPath(folder) catch 0;
    var msg: [96]u8 = undefined;
    if (added > 0) {
        const s = std.fmt.bufPrint(&msg, "+Added {d} track(s) from {s}", .{ added, folder }) catch "+Added folder!";
        browser.setStatus(s);
        view.setToast(s);
        if (playlist.current_idx == null and before < playlist.tracks.items.len) {
            playTrackIndex(playlist, engine, before);
        }
    } else {
        const s = std.fmt.bufPrint(&msg, "No new supported audio files in {s}", .{folder}) catch "No new audio files found.";
        browser.setStatus(s);
    }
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

fn handleMouse(
    me: term_mod.MouseEvent,
    view: *ui.AppView,
    playlist: *pl_mod.Playlist,
    browser: *pl_mod.FileBrowser,
    engine: *audio.AudioEngine,
    eq: *dsp.GraphicEq,
) void {
    const mx: i32 = @intCast(me.x);
    const my: i32 = @intCast(me.y);
    const h = &view.hits;

    if (view.show_about) {
        if (me.kind == .left_down) view.show_about = false;
        return;
    }

    if (view.show_help) {
        if (me.kind == .left_down) view.show_help = false;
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
                browser.setStatus("Showing all mounted Windows drives");
                return;
            } else if (h.br_btn_add_dir.contains(mx, my)) {
                browserAddFolderAction(browser, playlist, engine, view);
                return;
            } else if (h.br_btn_rem_dir.contains(mx, my)) {
                browserRemoveFolderAction(browser, playlist, engine, view);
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
        .stdin_handle = null,
        .stdout_handle = null,
        .is_tty = false,
    };
    defer term.deinit();

    const sizes = [_][2]u16{ .{ 60, 20 }, .{ 100, 30 }, .{ 140, 40 } };
    var view = ui.AppView{};
    for (sizes) |sz| {
        try term.resizeBuffers(sz[0], sz[1]);
        for (0..themes.themes.len) |ti| {
            view.theme_idx = ti;
            for (0..4) |vm| {
                view.vis_mode = @enumFromInt(vm);
                ui.render(&term, &view, engine, &eq, &analyzer, &playlist, &browser);
            }
        }
    }
    // Also exercise modal overlays
    view.show_about = true;
    ui.render(&term, &view, engine, &eq, &analyzer, &playlist, &browser);
    view.show_about = false;
    view.show_help = true;
    ui.render(&term, &view, engine, &eq, &analyzer, &playlist, &browser);
    view.show_help = false;
    // Render Drives view in File Browser modal
    browser.open = true;
    ui.render(&term, &view, engine, &eq, &analyzer, &playlist, &browser);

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
}
