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

const Terminal = term_mod.Terminal;
const BrailleCanvas = term_mod.BrailleCanvas;
const Rgb = themes.Rgb;
const Theme = themes.Theme;

pub const VisMode = enum(u8) {
    winamp_fft = 0,
    adtracker = 1,
    oscilloscope = 2,
    waterfall = 3,

    pub fn next(self: VisMode) VisMode {
        return @enumFromInt((@intFromEnum(self) + 1) % 4);
    }

    pub fn label(self: VisMode) []const u8 {
        return switch (self) {
            .winamp_fft => "WINAMP FFT",
            .adtracker => "ADTRACKER",
            .oscilloscope => "CRT SCOPE",
            .waterfall => "WATERFALL",
        };
    }
};

pub const FocusPane = enum(u8) {
    playlist = 0,
    equalizer = 1,
};

pub const Rect = struct {
    x: i32 = 0,
    y: i32 = 0,
    w: i32 = 0,
    h: i32 = 0,

    pub fn contains(self: Rect, px: i32, py: i32) bool {
        return self.w > 0 and self.h > 0 and px >= self.x and px < self.x + self.w and py >= self.y and py < self.y + self.h;
    }
};

pub const HitMap = struct {
    btn_prev: Rect = .{},
    btn_play: Rect = .{},
    btn_pause: Rect = .{},
    btn_stop: Rect = .{},
    btn_next: Rect = .{},
    btn_open: Rect = .{},
    btn_shuf: Rect = .{},
    btn_rep: Rect = .{},
    btn_theme: Rect = .{},
    btn_vis: Rect = .{},
    btn_vis_tabs: [4]Rect = @splat(.{}),
    btn_eq_toggle: Rect = .{},
    btn_eq_panel: Rect = .{},
    btn_pl_panel: Rect = .{},
    btn_eq_preset: Rect = .{},
    btn_help: Rect = .{},
    btn_about: Rect = .{},
    btn_settings: Rect = .{},
    btn_demo: Rect = .{},
    btn_sub_prev: Rect = .{},
    btn_sub_next: Rect = .{},
    btn_midi_engine: Rect = .{},
    time_lcd: Rect = .{},
    seek_bar: Rect = .{},
    vol_bar: Rect = .{},
    bal_bar: Rect = .{},
    vis_area: Rect = .{},
    eq_preamp: Rect = .{},
    eq_bands: [dsp.NUM_EQ_BANDS]Rect = @splat(.{}),
    pl_list: Rect = .{},
    pl_btn_add: Rect = .{},
    pl_btn_rem: Rect = .{},
    pl_btn_rem_dir: Rect = .{},
    pl_btn_clr: Rect = .{},
    pl_btn_demo: Rect = .{},
    browser_list: Rect = .{},
    br_btn_drives: Rect = .{},
    br_btn_add_dir: Rect = .{},
    br_btn_rem_dir: Rect = .{},
    br_btn_clr_all: Rect = .{},
    br_btn_close: Rect = .{},
    confirm_btn_recursive: Rect = .{},
    confirm_btn_flat: Rect = .{},
    confirm_btn_cancel: Rect = .{},
    welcome_btn_ok: Rect = .{},
    cfg_list: Rect = .{},
    cfg_btn_save: Rect = .{},
    cfg_btn_reset: Rect = .{},
    cfg_btn_close: Rect = .{},
};

pub const SETTINGS_COUNT: usize = 16;

pub const PendingAddDir = struct {
    active: bool = false,
    path_buf: [std.fs.max_path_bytes]u8 = @splat(0),
    path_len: usize = 0,
    subdir_count: usize = 0,

    pub fn set(self: *PendingAddDir, path: []const u8, subdirs: usize) void {
        const n = @min(path.len, self.path_buf.len);
        @memcpy(self.path_buf[0..n], path[0..n]);
        self.path_len = n;
        self.subdir_count = subdirs;
        self.active = true;
    }

    pub fn clear(self: *PendingAddDir) void {
        self.active = false;
        self.path_len = 0;
        self.subdir_count = 0;
    }

    pub fn slice(self: *const PendingAddDir) []const u8 {
        return self.path_buf[0..self.path_len];
    }
};

pub const AppView = struct {
    theme_idx: usize = 0,
    vis_mode: VisMode = .adtracker,
    focus: FocusPane = .playlist,
    show_eq: bool = true,
    show_pl: bool = true,
    show_remaining: bool = false,
    show_help: bool = false,
    show_about: bool = false,
    show_settings: bool = false,
    show_welcome: bool = false,
    pending_add_dir: PendingAddDir = .{},
    settings_selected: usize = 0,
    settings_scroll: usize = 0,
    eq_selected_col: usize = 0, // 0 = preamp, 1..10 = bands 0..9
    marquee_offset: f32 = 0.0,
    anim_time: f32 = 0.0,
    toast_buf: [96]u8 = @splat(0),
    toast_len: usize = 0,
    toast_timer: f32 = 0.0,
    hits: HitMap = .{},

    pub fn setToast(self: *AppView, msg: []const u8) void {
        const n = @min(msg.len, self.toast_buf.len);
        @memcpy(self.toast_buf[0..n], msg[0..n]);
        self.toast_len = n;
        self.toast_timer = 2.6;
    }

    pub fn theme(self: *const AppView) *const Theme {
        return &themes.themes[self.theme_idx % themes.themes.len];
    }
};

fn fmtTime(buf: []u8, sec_in: f64) []const u8 {
    const s_total: u64 = if (sec_in > 0.0) @intFromFloat(sec_in) else 0;
    const mins = @min(99, s_total / 60);
    const secs = s_total % 60;
    return std.fmt.bufPrint(buf, "{d:0>2}:{d:0>2}", .{ mins, secs }) catch "00:00";
}

pub fn render(
    term: *Terminal,
    view: *AppView,
    engine: *audio.AudioEngine,
    eq: *const dsp.GraphicEq,
    analyzer: *const dsp.Analyzer,
    playlist: *pl_mod.Playlist,
    browser: *pl_mod.FileBrowser,
    settings: *const config.Settings,
    config_path: []const u8,
) void {
    view.hits = .{};
    const th = view.theme();
    const w: i32 = @intCast(term.width);
    const h: i32 = @intCast(term.height);

    term.clear(th.bg_outer);

    if (w < 54 or h < 18) {
        _ = term.putStr(2, 2, w - 4, "TUI-AMP: Please enlarge terminal (min 54x18)", th.text_highlight, th.bg_outer, true);
        return;
    }

    // Responsive vertical layout:
    // 1. Winamp Main Deck (top 9 rows)
    // 2. Visualizer + Dual VU + AdTracker Deck (middle)
    // 3. Bottom Split: Graphic EQ + Playlist Editor
    // 4. Bottom Powerline Status Bar (1 row)
    const main_h: i32 = 9;
    const status_h: i32 = 1;
    const avail_h = h - main_h - status_h;

    const show_bottom = (view.show_eq or view.show_pl) and avail_h >= 12;
    const vis_h: i32 = if (!show_bottom)
        avail_h
    else if (avail_h >= 24)
        13
    else if (avail_h >= 18)
        10
    else
        @max(7, @divTrunc(avail_h, 2));

    const bottom_y = main_h + vis_h;
    const bottom_h = h - bottom_y - status_h;

    drawMainDeck(term, view, engine, analyzer, playlist, browser.open, th, 0, 0, w, main_h);
    drawVisualizerDeck(term, view, engine, analyzer, settings, th, 0, main_h, w, vis_h);

    if (show_bottom and bottom_h >= 6) {
        if (view.show_eq and view.show_pl and w >= 102) {
            const eq_w: i32 = @min(56, @max(46, @divTrunc(w * 46, 100)));
            const pl_w = w - eq_w;
            drawEqPanel(term, view, eq, th, 0, bottom_y, eq_w, bottom_h);
            drawPlaylistPanel(term, view, engine, playlist, th, eq_w, bottom_y, pl_w, bottom_h);
        } else if (view.show_eq and (!view.show_pl or view.focus == .equalizer)) {
            drawEqPanel(term, view, eq, th, 0, bottom_y, w, bottom_h);
        } else if (view.show_pl) {
            drawPlaylistPanel(term, view, engine, playlist, th, 0, bottom_y, w, bottom_h);
        }
    }

    drawStatusBar(term, view, engine, eq, th, 0, h - 1, w);

    // Modals rendered on top
    if (view.show_welcome) {
        drawWelcomeModal(term, view, th, w, h);
    } else if (browser.open) {
        drawBrowserModal(term, view, browser, th, w, h);
        if (view.pending_add_dir.active) {
            drawRecursivePromptModal(term, view, th, w, h);
        }
    } else if (view.show_settings) {
        drawSettingsModal(term, view, settings, eq, config_path, th, w, h);
    } else if (view.show_about) {
        drawAboutModal(term, view, th, w, h);
    } else if (view.show_help) {
        drawHelpModal(term, th, w, h);
    }
}

fn drawTitleBar(
    term: *Terminal,
    th: *const Theme,
    x: i32,
    y: i32,
    w: i32,
    title: []const u8,
    right_badge: ?[]const u8,
    active_focus: bool,
) void {
    const bar_bg = if (active_focus) th.title_bg else th.chassis_alt;
    const stripe_fg = if (active_focus) th.title_stripe else th.bevel_lo;

    // Metallic horizontal grip stripes (classic Winamp titlebar signature)
    var cx: i32 = x;
    while (cx < x + w) : (cx += 1) {
        term.setCell(cx, y, 0x2550, stripe_fg, bar_bg, false); // ═
    }

    // Left Powerline pill with module title
    const pill_bg = if (active_focus) th.pill_primary_bg else th.pill_secondary_bg;
    const pill_fg = if (active_focus) th.pill_primary_fg else th.pill_secondary_fg;
    var px = x + 1;
    term.setCell(px, y, ' ', pill_fg, pill_bg, true);
    px += 1;
    px += term.putStr(px, y, w - 12, title, pill_fg, pill_bg, true);
    term.setCell(px, y, ' ', pill_fg, pill_bg, true);
    px += 1;
    term.setCell(px, y, term_mod.GLYPH_PL_RIGHT, pill_bg, bar_bg, false);

    if (right_badge) |rb| {
        const rlen: i32 = @intCast(rb.len);
        const rx = x + w - rlen - 5;
        if (rx > px + 2) {
            _ = term.drawPowerlinePill(rx, y, rb, th.pill_secondary_fg, th.pill_secondary_bg, bar_bg, true);
        }
    }
}

fn drawMainDeck(
    term: *Terminal,
    view: *AppView,
    engine: *audio.AudioEngine,
    analyzer: *const dsp.Analyzer,
    playlist: *pl_mod.Playlist,
    browser_open: bool,
    th: *const Theme,
    x: i32,
    y: i32,
    w: i32,
    h: i32,
) void {
    term.drawBevelBox(x, y, w, h, th.chassis_bg, th.bevel_hi, th.bevel_lo);

    // Row 0: Iconic Winamp Titlebar
    drawTitleBar(term, th, x + 1, y, w - 2, "TUI-AMP // WINAMP+TRACKER", null, true);

    // Top-right clickable rounded chips: EQ PL THEME
    const theme_tag = th.short_tag;
    var rx = x + w - 2;

    // Theme Powerline chevron pill
    const theme_w: i32 = @as(i32, @intCast(theme_tag.len)) + 4;
    rx -= theme_w;
    _ = term.drawPowerlinePill(rx, y, theme_tag, th.pill_secondary_fg, th.pill_secondary_bg, th.title_bg, true);
    view.hits.btn_theme = .{ .x = rx, .y = y, .w = theme_w, .h = 1 };

    rx -= 5;
    const pl_bg = if (view.show_pl) th.btn_active_bg else th.btn_bg;
    const pl_fg = if (view.show_pl) th.btn_active_fg else th.btn_fg;
    const pl_w = term.drawRoundedChip(rx, y, "PL", pl_fg, pl_bg, th.title_bg, true);
    view.hits.btn_pl_panel = .{ .x = rx, .y = y, .w = pl_w, .h = 1 };

    rx -= 5;
    const eq_bg = if (view.show_eq) th.btn_active_bg else th.btn_bg;
    const eq_fg = if (view.show_eq) th.btn_active_fg else th.btn_fg;
    const eq_w = term.drawRoundedChip(rx, y, "EQ", eq_fg, eq_bg, th.title_bg, true);
    view.hits.btn_eq_panel = .{ .x = rx, .y = y, .w = eq_w, .h = 1 };

    // Left Sunken LCD: Clutter bar + Giant 7-segment Time Display + Mini Scope
    const lcd_w: i32 = 27;
    const lcd_x = x + 2;
    const lcd_y = y + 1;
    const lcd_h: i32 = 5;
    term.drawLcdBox(lcd_x, lcd_y, lcd_w, lcd_h, th.lcd_bg, th.bevel_hi, th.bevel_lo);
    view.hits.time_lcd = .{ .x = lcd_x, .y = lcd_y, .w = lcd_w, .h = lcd_h };

    // Classic Winamp "O A I D V" clutter bar on left edge inside LCD
    const clutter = "OAIDV";
    for (0..3) |ci| {
        const c_fg = if (ci == 2) th.lcd_accent else th.lcd_fg_dim;
        term.setCell(lcd_x + 1, lcd_y + 1 + @as(i32, @intCast(ci)), clutter[ci], c_fg, th.lcd_bg, false);
    }

    // Play state indicator glyph inside LCD (Font Awesome)
    const st = engine.getState();
    const st_char: u21 = switch (st) {
        .playing => term_mod.GLYPH_PLAY,
        .paused => term_mod.GLYPH_PAUSE,
        .stopped => term_mod.GLYPH_STOP,
    };
    const st_col = switch (st) {
        .playing => th.lcd_fg,
        .paused => th.text_highlight,
        .stopped => th.vu_peak,
    };
    term.setCell(lcd_x + 3, lcd_y + 1, st_char, st_col, th.lcd_bg, true);

    // Format elapsed or remaining time
    const pos_sec = engine.getPositionSec();
    const cur_track = playlist.currentTrack();
    const dur_sec: f64 = if (cur_track) |ct| ct.duration_sec else 0.0;
    const disp_sec: f64 = if (view.show_remaining and dur_sec > 0.0) @max(0.0, dur_sec - pos_sec) else pos_sec;
    var tbuf: [16]u8 = undefined;
    const tstr = fmtTime(&tbuf, disp_sec);

    if (view.show_remaining and dur_sec > 0.0) {
        term.setCell(lcd_x + 3, lcd_y + 2, '-', th.lcd_accent, th.lcd_bg, true);
    } else {
        const beat_pulse = (st == .playing and @mod(view.anim_time * 2.0, 1.0) < 0.5);
        term.setCell(lcd_x + 3, lcd_y + 2, if (beat_pulse) 0x25C6 else 0x25C7, th.lcd_fg, th.lcd_bg, false); // ◆ / ◇
    }

    // Giant 3-row glowing 7-segment LCD digits: MM:SS
    const dx = lcd_x + 5;
    const dy = lcd_y + 1;
    term.drawBigDigit(dx, dy, tstr[0], th.lcd_fg, th.lcd_fg_dim, th.lcd_bg);
    term.drawBigDigit(dx + 4, dy, tstr[1], th.lcd_fg, th.lcd_fg_dim, th.lcd_bg);

    // Blinking colon separator
    const colon_on = (st != .paused) or (@mod(view.anim_time * 2.0, 1.0) < 0.5);
    const colon_col = if (colon_on) th.lcd_fg else th.lcd_fg_dim;
    term.setCell(dx + 8, dy + 1, 0x25A0, colon_col, th.lcd_bg, true);
    term.setCell(dx + 8, dy + 2, 0x25A0, colon_col, th.lcd_bg, true);

    term.drawBigDigit(dx + 10, dy, tstr[3], th.lcd_fg, th.lcd_fg_dim, th.lcd_bg);
    term.drawBigDigit(dx + 14, dy, tstr[4], th.lcd_fg, th.lcd_fg_dim, th.lcd_bg);

    // Right Display Area: Scrolling Marquee + Tech Spec Badges + Volume & Balance Sliders
    const rx_area = lcd_x + lcd_w + 1;
    const rw_area = x + w - rx_area - 2;

    if (rw_area >= 24) {
        // Row y+1..y+3: Scrolling Track Marquee LCD Box
        term.drawLcdBox(rx_area, y + 1, rw_area, 3, th.lcd_bg, th.bevel_hi, th.bevel_lo);

        // Build classic Winamp scrolling title text
        var title_full: [256]u8 = undefined;
        const marquee_text = blk: {
            if (cur_track) |ct| {
                var dur_b: [16]u8 = undefined;
                const ds = fmtTime(&dur_b, ct.duration_sec);
                const idx_num = (playlist.current_idx orelse 0) + 1;
                if (ct.artist.len > 0) {
                    break :blk std.fmt.bufPrint(&title_full, "{d}. {s} - {s} ({s})   ***   ", .{ idx_num, ct.artist, ct.display_name, ds }) catch ct.display_name;
                } else {
                    break :blk std.fmt.bufPrint(&title_full, "{d}. {s} ({s})   ***   ", .{ idx_num, ct.display_name, ds }) catch ct.display_name;
                }
            } else {
                break :blk "TUI-AMP READY -- Press [O] to Open Files or [D] for FM Demo Synth   ***   ";
            }
        };

        const inner_w: usize = @intCast(@max(1, rw_area - 2));
        if (marquee_text.len <= inner_w) {
            _ = term.putStr(rx_area + 1, y + 2, @intCast(inner_w), marquee_text, th.lcd_fg, th.lcd_bg, true);
        } else {
            const shift: usize = @as(usize, @intFromFloat(view.marquee_offset)) % marquee_text.len;
            var col: usize = 0;
            while (col < inner_w) : (col += 1) {
                const ch = marquee_text[(shift + col) % marquee_text.len];
                const cp: u21 = if (ch >= 0x20 and ch < 0x7F) ch else ' ';
                term.setCell(rx_area + 1 + @as(i32, @intCast(col)), y + 2, cp, th.lcd_fg, th.lcd_bg, true);
            }
        }

        // Row y+4: Rounded Powerline Tech Spec Chips (kbps / kHz / Codec / STEREO)
        var bx = rx_area;
        var spec_buf: [32]u8 = undefined;
        const kbps: u32 = if (cur_track) |ct| (if (ct.bitrate_kbps > 0) ct.bitrate_kbps else 320) else 0;
        const sr_khz: u32 = if (cur_track) |ct| (ct.sample_rate / 1000) else 44;
        const codec_s: []const u8 = if (cur_track) |ct| ct.codecSlice() else "---";

        const kb_s = std.fmt.bufPrint(&spec_buf, "{d} kbps", .{kbps}) catch "320 kbps";
        bx += term.drawRoundedChip(bx, y + 4, kb_s, th.lcd_fg, th.lcd_bg, th.chassis_bg, true) + 1;

        const sr_s = std.fmt.bufPrint(&spec_buf, "{d} kHz", .{sr_khz}) catch "44 kHz";
        if (bx + 9 < rx_area + rw_area) {
            bx += term.drawRoundedChip(bx, y + 4, sr_s, th.lcd_fg, th.lcd_bg, th.chassis_bg, true) + 1;
        }

        if (bx + 7 < rx_area + rw_area) {
            bx += term.drawRoundedChip(bx, y + 4, codec_s, th.pill_secondary_fg, th.pill_secondary_bg, th.chassis_bg, true) + 1;
        }

        if (bx + 10 < rx_area + rw_area) {
            bx += term.drawRoundedChip(bx, y + 4, "STEREO", th.btn_active_fg, th.btn_active_bg, th.chassis_bg, true) + 1;
        }

        // Multi-subsong selector chips for console ROM rips & multi-subsong trackers (NSF/GBS/HES/KSS/MOD/XM/FSB...)
        const supports_sub = if (cur_track) |ct| (!ct.is_demo and (if (formats.lookup(ct.path)) |fi| fi.supports_subsong else false)) else false;
        if (supports_sub and bx + 15 < rx_area + rw_area) {
            const sub_num = engine.getSubsong() + 1;
            bx += drawChipButton(term, bx, y + 4, "-", false, th, th.chassis_bg, &view.hits.btn_sub_prev);
            const sub_s = std.fmt.bufPrint(&spec_buf, "SUB #{d:0>2}", .{sub_num}) catch "SUB #01";
            bx += term.drawRoundedChip(bx, y + 4, sub_s, th.text_highlight, th.lcd_bg, th.chassis_bg, true);
            bx += drawChipButton(term, bx, y + 4, "+", false, th, th.chassis_bg, &view.hits.btn_sub_next) + 1;
        } else if (engine.isMidiPlaying()) {
            const eng_lbl = engine.getMidiEngine().badge();
            if (bx + @as(i32, @intCast(eng_lbl.len)) + 3 < rx_area + rw_area) {
                bx += drawChipButton(term, bx, y + 4, eng_lbl, true, th, th.chassis_bg, &view.hits.btn_midi_engine) + 1;
            }
        } else {
            var b_buf: [24]u8 = undefined;
            const b_lbl = engine.getActiveBackend(&b_buf);
            if (b_lbl.len > 0 and bx + @as(i32, @intCast(b_lbl.len)) + 3 < rx_area + rw_area) {
                bx += term.drawRoundedChip(bx, y + 4, b_lbl, th.lcd_accent, th.lcd_bg, th.chassis_bg, false) + 1;
            }
        }

        // Live mini-spectrum sparkline on right end of tech-spec row if room
        const spark_w = (rx_area + rw_area) - bx - 1;
        if (spark_w >= 8) {
            const count: usize = @min(16, @as(usize, @intCast(spark_w)));
            for (0..count) |si| {
                const v = analyzer.bars[(si * 2) % dsp.NUM_SPECTRUM_BARS];
                const idx: usize = @intFromFloat(std.math.clamp(v * 8.0, 0.0, 8.0));
                term.setCell(bx + @as(i32, @intCast(si)), y + 4, term_mod.VBARS[idx], th.vuColor(v), th.lcd_bg, false);
            }
        }

        // Row y+5: Tactile Volume Slider + Stereo Balance Slider
        const vol = engine.getVolume();
        const muted = engine.isMuted();
        const vol_glyph: u21 = if (muted or vol == 0) term_mod.GLYPH_MUTE else term_mod.GLYPH_VOL;
        term.setCell(rx_area, y + 5, vol_glyph, if (muted) th.vu_peak else th.text_highlight, th.chassis_bg, true);

        const vol_label_x = rx_area + 2;
        const vol_bar_w: i32 = @min(22, @max(10, @divTrunc(rw_area * 42, 100)));
        drawSliderBar(term, vol_label_x, y + 5, vol_bar_w, @as(f32, @floatFromInt(vol)) / 100.0, th, true);
        view.hits.vol_bar = .{ .x = vol_label_x, .y = y + 5, .w = vol_bar_w, .h = 1 };

        const vol_pct_s = std.fmt.bufPrint(&spec_buf, " {d:>3}%", .{vol}) catch " 100%";
        _ = term.putStr(vol_label_x + vol_bar_w, y + 5, 6, vol_pct_s, if (muted) th.vu_peak else th.text_primary, th.chassis_bg, true);

        // Balance slider
        const bal_x = vol_label_x + vol_bar_w + 7;
        const bal_avail = (rx_area + rw_area) - bal_x;
        if (bal_avail >= 16) {
            _ = term.putStr(bal_x, y + 5, 5, "BAL L", th.text_muted, th.chassis_bg, false);
            const bal_w: i32 = @min(13, bal_avail - 10);
            const bal_val = engine.getBalance();
            const bal_norm = (@as(f32, @floatFromInt(bal_val)) + 100.0) / 200.0;
            const bal_bx = bal_x + 5;
            var bi: i32 = 0;
            const thumb_pos: i32 = @intFromFloat(bal_norm * @as(f32, @floatFromInt(@max(1, bal_w - 1))));
            while (bi < bal_w) : (bi += 1) {
                if (bi == thumb_pos) {
                    term.setCell(bal_bx + bi, y + 5, 0x25CF, th.lcd_accent, th.chassis_bg, true); // ●
                } else if (bi == @divTrunc(bal_w, 2)) {
                    term.setCell(bal_bx + bi, y + 5, 0x253C, th.text_muted, th.chassis_bg, false); // ┼ center detent
                } else {
                    term.setCell(bal_bx + bi, y + 5, 0x2500, th.bevel_hi, th.chassis_bg, false);
                }
            }
            view.hits.bal_bar = .{ .x = bal_bx, .y = y + 5, .w = bal_w, .h = 1 };
            _ = term.putStr(bal_bx + bal_w, y + 5, 2, "R", th.text_muted, th.chassis_bg, false);
        }
    }

    // Row y+6: Classic Metallic Seek / Position Bar
    const seek_y = y + 6;
    var el_buf: [16]u8 = undefined;
    var du_buf: [16]u8 = undefined;
    const el_s = fmtTime(&el_buf, pos_sec);
    const du_s = fmtTime(&du_buf, dur_sec);
    _ = term.putStr(x + 2, seek_y, 6, el_s, th.lcd_fg, th.chassis_bg, true);

    const seek_x = x + 8;
    const seek_w = w - 16;
    const prog: f32 = if (dur_sec > 0.01) std.math.clamp(@as(f32, @floatCast(pos_sec / dur_sec)), 0.0, 1.0) else 0.0;
    drawSeekRail(term, seek_x, seek_y, seek_w, prog, th);
    view.hits.seek_bar = .{ .x = seek_x, .y = seek_y, .w = seek_w, .h = 1 };
    _ = term.putStr(x + w - 7, seek_y, 6, du_s, th.text_muted, th.chassis_bg, false);

    // Row y+7: Classic Winamp Transport Deck — Font Awesome + Rounded Powerline Chips!
    const ty = y + 7;
    var tx = x + 2;

    tx += drawChipButton(term, tx, ty, "", false, th, th.chassis_bg, &view.hits.btn_prev) + 1;
    tx += drawChipButton(term, tx, ty, "", st == .playing, th, th.chassis_bg, &view.hits.btn_play) + 1;
    tx += drawChipButton(term, tx, ty, "", st == .paused, th, th.chassis_bg, &view.hits.btn_pause) + 1;
    tx += drawChipButton(term, tx, ty, "", st == .stopped, th, th.chassis_bg, &view.hits.btn_stop) + 1;
    tx += drawChipButton(term, tx, ty, "", false, th, th.chassis_bg, &view.hits.btn_next) + 2;
    tx += drawChipButton(term, tx, ty, " OPEN", browser_open, th, th.chassis_bg, &view.hits.btn_open) + 1;

    tx += drawChipButton(term, tx, ty, " SHUF", playlist.shuffle, th, th.chassis_bg, &view.hits.btn_shuf) + 1;
    tx += drawChipButton(term, tx, ty, playlist.repeat.label(), playlist.repeat != .off, th, th.chassis_bg, &view.hits.btn_rep) + 1;

    if (tx + 9 < x + w - 2) {
        tx += drawChipButton(term, tx, ty, " VIS", false, th, th.chassis_bg, &view.hits.btn_vis) + 1;
    }
    if (tx + 10 < x + w - 2) {
        tx += drawChipButton(term, tx, ty, " DEMO", engine.is_demo_active.load(.acquire), th, th.chassis_bg, &view.hits.btn_demo) + 1;
    }
    if (tx + 28 < x + w - 2) {
        const help_w = 8; //  HELP
        const about_w = 9; //  ABOUT
        const cfg_w = 7; //  CFG
        _ = drawChipButton(term, x + w - 2 - help_w - 1 - about_w - 1 - cfg_w, ty, " CFG", view.show_settings, th, th.chassis_bg, &view.hits.btn_settings);
        _ = drawChipButton(term, x + w - 2 - help_w - 1 - about_w, ty, " ABOUT", view.show_about, th, th.chassis_bg, &view.hits.btn_about);
        _ = drawChipButton(term, x + w - 2 - help_w, ty, " HELP", view.show_help, th, th.chassis_bg, &view.hits.btn_help);
    } else if (tx + 18 < x + w - 2) {
        const help_w = 8;
        const cfg_w = 7;
        _ = drawChipButton(term, x + w - 2 - help_w - 1 - cfg_w, ty, " CFG", view.show_settings, th, th.chassis_bg, &view.hits.btn_settings);
        _ = drawChipButton(term, x + w - 2 - help_w, ty, " HELP", view.show_help, th, th.chassis_bg, &view.hits.btn_help);
    } else if (tx + 9 < x + w - 2) {
        _ = drawChipButton(term, x + w - 10, ty, " HELP", view.show_help, th, th.chassis_bg, &view.hits.btn_help);
    }
}

fn drawChipButton(term: *Terminal, x: i32, y: i32, label: []const u8, active: bool, th: *const Theme, outer_bg: Rgb, hit: *Rect) i32 {
    const bg = if (active) th.btn_active_bg else th.btn_bg;
    const fg = if (active) th.btn_active_fg else th.btn_fg;
    const n = term.drawRoundedChip(x, y, label, fg, bg, outer_bg, active);
    hit.* = .{ .x = x, .y = y, .w = n, .h = 1 };
    return n;
}

fn drawSliderBar(term: *Terminal, x: i32, y: i32, w: i32, norm_in: f32, th: *const Theme, gradient: bool) void {
    if (w <= 1) return;
    const norm = std.math.clamp(norm_in, 0.0, 1.0);
    const thumb: i32 = @intFromFloat(norm * @as(f32, @floatFromInt(w - 1)));
    var i: i32 = 0;
    while (i < w) : (i += 1) {
        const t = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(@max(1, w - 1)));
        if (i == thumb) {
            term.setCell(x + i, y, 0x2588, th.text_highlight, th.chassis_bg, true);
        } else if (i < thumb) {
            const c = if (gradient) th.vuColor(t) else th.lcd_fg;
            term.setCell(x + i, y, 0x25AC, c, th.chassis_bg, false); // ▬
        } else {
            term.setCell(x + i, y, 0x2500, th.bevel_hi, th.chassis_bg, false);
        }
    }
}

fn drawSeekRail(term: *Terminal, x: i32, y: i32, w: i32, norm_in: f32, th: *const Theme) void {
    if (w <= 2) return;
    const norm = std.math.clamp(norm_in, 0.0, 1.0);
    const thumb: i32 = @intFromFloat(norm * @as(f32, @floatFromInt(w - 1)));
    var i: i32 = 0;
    while (i < w) : (i += 1) {
        if (i == thumb) {
            term.setCell(x + i, y, 0x25C6, th.text_highlight, th.lcd_bg, true); // ◆ glowing shuttle
        } else if (i < thumb) {
            const t = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(@max(1, w - 1)));
            term.setCell(x + i, y, 0x2501, Rgb.lerp(th.lcd_fg, th.lcd_accent, t), th.lcd_bg, true); // ━
        } else {
            term.setCell(x + i, y, 0x2500, th.lcd_grid, th.lcd_bg, false); // ─
        }
    }
}

fn drawVisualizerDeck(
    term: *Terminal,
    view: *AppView,
    engine: *audio.AudioEngine,
    analyzer: *const dsp.Analyzer,
    settings: *const config.Settings,
    th: *const Theme,
    x: i32,
    y: i32,
    w: i32,
    h: i32,
) void {
    term.drawBevelBox(x, y, w, h, th.chassis_alt, th.bevel_hi, th.bevel_lo);

    var title_buf: [64]u8 = undefined;
    const vis_title = std.fmt.bufPrint(&title_buf, "SPECTRUM & VU BRIDGE // {s}", .{view.vis_mode.label()}) catch "VISUALIZER";
    drawTitleBar(term, th, x + 1, y, w - 2, vis_title, null, false);

    // Clickable Rounded Powerline Visualizer Mode Chips right on the deck header!
    if (w >= 80) {
        const tab_labels = [4][]const u8{ "1:FFT", "2:TRK", "3:CRT", "4:WFL" };
        var tx_tab = x + w - 2;
        var ti: usize = 4;
        while (ti > 0) {
            ti -= 1;
            const lbl = tab_labels[ti];
            const tw: i32 = @as(i32, @intCast(lbl.len)) + 2;
            tx_tab -= tw;
            const active = (@intFromEnum(view.vis_mode) == ti);
            _ = drawChipButton(term, tx_tab, y, lbl, active, th, th.chassis_alt, &view.hits.btn_vis_tabs[ti]);
            tx_tab -= 1;
        }
    }

    // Top 3 rows inside Visualizer Deck: Dual Analog/LED Stereo VU Meters + dB Scale + Stereo Phase Correlator
    const inner_x = x + 2;
    const inner_w = w - 4;
    const vu_y = y + 1;

    const show_phase = inner_w >= 86;
    const phase_w: i32 = if (show_phase) 20 else 0;
    const vu_bar_w = inner_w - phase_w - 13;

    if (vu_bar_w >= 16) {
        // dB scale ticks
        _ = term.putStr(inner_x, vu_y, 4, "dB ", th.text_muted, th.chassis_alt, false);
        const marks = [_]struct { pos: f32, txt: []const u8 }{
            .{ .pos = 0.0, .txt = "-48" },
            .{ .pos = 0.25, .txt = "-36" },
            .{ .pos = 0.50, .txt = "-24" },
            .{ .pos = 0.68, .txt = "-12" },
            .{ .pos = 0.83, .txt = "-6" },
            .{ .pos = 0.92, .txt = "-3" },
            .{ .pos = 0.98, .txt = "0" },
        };
        for (marks) |m| {
            const mx = inner_x + 5 + @as(i32, @intFromFloat(m.pos * @as(f32, @floatFromInt(vu_bar_w - 1))));
            const mc = if (m.pos >= 0.88) th.vu_peak else th.text_muted;
            _ = term.putStr(mx, vu_y, 4, m.txt, mc, th.chassis_alt, false);
        }

        // L VU Meter
        var db_buf: [16]u8 = undefined;
        _ = term.putStr(inner_x, vu_y + 1, 4, "VU L", th.scope_l, th.chassis_alt, true);
        term.drawSmoothHBar(inner_x + 5, vu_y + 1, vu_bar_w, analyzer.vu_l, if (settings.vu_peak_hold) analyzer.peak_l else 0.0, th, th.lcd_bg);
        const dbl_s = std.fmt.bufPrint(&db_buf, " {d:>5.1}", .{analyzer.db_l}) catch " -48.0";
        _ = term.putStr(inner_x + 5 + vu_bar_w, vu_y + 1, 7, dbl_s, if (analyzer.db_l > -3.0) th.vu_peak else th.lcd_fg, th.chassis_alt, true);

        // R VU Meter
        _ = term.putStr(inner_x, vu_y + 2, 4, "VU R", th.scope_r, th.chassis_alt, true);
        term.drawSmoothHBar(inner_x + 5, vu_y + 2, vu_bar_w, analyzer.vu_r, if (settings.vu_peak_hold) analyzer.peak_r else 0.0, th, th.lcd_bg);
        const dbr_s = std.fmt.bufPrint(&db_buf, " {d:>5.1}", .{analyzer.db_r}) catch " -48.0";
        _ = term.putStr(inner_x + 5 + vu_bar_w, vu_y + 2, 7, dbr_s, if (analyzer.db_r > -3.0) th.vu_peak else th.lcd_fg, th.chassis_alt, true);

        // Stereo Phase Correlation Meter on right
        if (show_phase) {
            const px = inner_x + inner_w - phase_w + 1;
            _ = term.putStr(px, vu_y, phase_w, "  STEREO PHASE   ", th.text_muted, th.chassis_alt, false);
            _ = term.putStr(px, vu_y + 1, 3, "-1", th.vu_peak, th.chassis_alt, false);
            const pw = phase_w - 6;
            const norm_p = (analyzer.phase_corr + 1.0) * 0.5;
            const p_pos: i32 = @intFromFloat(std.math.clamp(norm_p, 0.0, 1.0) * @as(f32, @floatFromInt(@max(1, pw - 1))));
            var pi: i32 = 0;
            while (pi < pw) : (pi += 1) {
                if (pi == p_pos) {
                    term.setCell(px + 2 + pi, vu_y + 1, 0x25C6, th.lcd_accent, th.lcd_bg, true);
                } else if (pi == @divTrunc(pw, 2)) {
                    term.setCell(px + 2 + pi, vu_y + 1, 0x2502, th.text_muted, th.lcd_bg, false);
                } else {
                    term.setCell(px + 2 + pi, vu_y + 1, 0x2500, th.lcd_grid, th.lcd_bg, false);
                }
            }
            _ = term.putStr(px + 2 + pw, vu_y + 1, 3, "+1", th.lcd_fg, th.chassis_alt, false);

            const p_sign: []const u8 = if (analyzer.phase_corr >= 0.0) "+" else "";
            const p_val = std.fmt.bufPrint(&db_buf, " CORR: {s}{d:.2}", .{ p_sign, analyzer.phase_corr }) catch " CORR: +0.00";
            _ = term.putStr(px + 1, vu_y + 2, phase_w - 2, p_val, th.lcd_accent, th.chassis_alt, false);
        }
    }

    // Main CRT Visualizer Stage
    const stage_x = x + 2;
    const stage_y = y + 4;
    const stage_w = w - 4;
    const stage_h = h - 5;
    if (stage_h < 3 or stage_w < 20) return;

    term.drawLcdBox(stage_x, stage_y, stage_w, stage_h, th.lcd_bg, th.bevel_hi, th.bevel_lo);
    view.hits.vis_area = .{ .x = stage_x, .y = stage_y, .w = stage_w, .h = stage_h };

    const ix = stage_x + 1;
    const iy = stage_y + 1;
    const iw = stage_w - 2;
    const ih = stage_h - 2;
    if (ih <= 0 or iw <= 0) return;

    switch (view.vis_mode) {
        .winamp_fft => drawVisWinampFft(term, analyzer, th, ix, iy, iw, ih),
        .adtracker => drawVisAdTracker(term, engine, analyzer, th, ix, iy, iw, ih),
        .oscilloscope => drawVisOscilloscope(term, analyzer, th, ix, iy, iw, ih),
        .waterfall => drawVisWaterfall(term, analyzer, th, ix, iy, iw, ih),
    }
}

fn drawVisWinampFft(term: *Terminal, analyzer: *const dsp.Analyzer, th: *const Theme, x: i32, y: i32, w: i32, h: i32) void {
    const plot_h = @max(1, h - 1);
    const num_bars: i32 = @min(@as(i32, dsp.NUM_SPECTRUM_BARS), @divTrunc(w, 2));
    if (num_bars <= 0) return;

    const bar_w: i32 = if (w >= dsp.NUM_SPECTRUM_BARS * 3) 2 else 1;
    const stride: i32 = if (bar_w == 2) 3 else 2;
    const actual_total = num_bars * stride - 1;
    const start_x = x + @max(0, @divTrunc(w - actual_total, 2));

    var bi: i32 = 0;
    while (bi < num_bars) : (bi += 1) {
        const src_idx: usize = @min(dsp.NUM_SPECTRUM_BARS - 1, @as(usize, @intCast(bi)) * dsp.NUM_SPECTRUM_BARS / @as(usize, @intCast(num_bars)));
        const level = analyzer.bars[src_idx];
        const peak = analyzer.bar_peaks[src_idx];
        const total_eighths: i32 = @intFromFloat(level * @as(f32, @floatFromInt(plot_h * 8)));
        const peak_row: i32 = plot_h - 1 - @min(plot_h - 1, @as(i32, @intFromFloat(peak * @as(f32, @floatFromInt(plot_h - 1)))));

        const bx = start_x + bi * stride;
        var row: i32 = 0;
        while (row < plot_h) : (row += 1) {
            const from_bottom = plot_h - 1 - row;
            const norm_y = @as(f32, @floatFromInt(from_bottom)) / @as(f32, @floatFromInt(@max(1, plot_h - 1)));
            const seg = std.math.clamp(total_eighths - from_bottom * 8, 0, 8);
            const col = th.vuColor(norm_y);

            var bw: i32 = 0;
            while (bw < bar_w) : (bw += 1) {
                if (peak > 0.03 and row == peak_row) {
                    term.setCell(bx + bw, y + row, 0x2580, th.text_highlight, th.lcd_bg, true); // ▀ floating Winamp peak cap!
                } else if (seg > 0) {
                    term.setCell(bx + bw, y + row, term_mod.VBARS[@intCast(seg)], col, th.lcd_bg, false);
                } else if (from_bottom == 0) {
                    term.setCell(bx + bw, y + row, 0x2581, th.vu_off, th.lcd_bg, false);
                }
            }
        }
    }

    // Bottom frequency ruler
    if (h >= 2) {
        const fy = y + h - 1;
        const freqs = [_]struct { pos: f32, txt: []const u8 }{
            .{ .pos = 0.0, .txt = "35Hz" },
            .{ .pos = 0.20, .txt = "150Hz" },
            .{ .pos = 0.42, .txt = "600Hz" },
            .{ .pos = 0.62, .txt = "2KHz" },
            .{ .pos = 0.80, .txt = "6KHz" },
            .{ .pos = 0.94, .txt = "16K" },
        };
        for (freqs) |f| {
            const fx = start_x + @as(i32, @intFromFloat(f.pos * @as(f32, @floatFromInt(@max(1, actual_total - 4)))));
            _ = term.putStr(fx, fy, 6, f.txt, th.text_muted, th.lcd_bg, false);
        }
    }
}

fn drawVisAdTracker(term: *Terminal, engine: *audio.AudioEngine, analyzer: *const dsp.Analyzer, th: *const Theme, x: i32, y: i32, w: i32, h: i32) void {
    // Classic AdTracker II / RAD / FastTracker II fusion!
    // Top strip: Header with Pattern/Order/BPM + 8 Channel Live Status & VU Meters
    // Bottom area: Scrolling Live Hex Pattern Grid (Row | CH1..CH8 notes + vol)
    var buf: [64]u8 = undefined;
    const is_demo = engine.is_demo_active.load(.acquire);
    const hdr = std.fmt.bufPrint(&buf, " PAT:{X:0>2}  ROW:{X:0>2}  BPM:{d:>3}  SRC:{s} ", .{
        analyzer.tracker_pattern,
        analyzer.pattern_hist[analyzer.pattern_head].row_num,
        analyzer.detected_bpm,
        if (is_demo) "OPL2-SYNTH" else "FFT-TRACK ",
    }) catch " ADTRACKER II ";
    _ = term.putStr(x, y, w, hdr, th.lcd_accent, th.tracker_row_hi, true);

    if (h < 2) return;

    // Determine how many channels fit horizontally (up to 8)
    const ch_slot_w: i32 = @max(10, @divTrunc(w - 5, @as(i32, dsp.NUM_TRACKER_CH)));
    const vis_ch: usize = @min(dsp.NUM_TRACKER_CH, @as(usize, @intCast(@max(1, @divTrunc(w - 5, ch_slot_w)))));

    // Row y+1: Channel headers with live activity LED & note
    _ = term.putStr(x, y + 1, 4, "ROW ", th.text_muted, th.lcd_bg, true);
    for (0..vis_ch) |c| {
        const cx = x + 4 + @as(i32, @intCast(c)) * ch_slot_w;
        const ch = analyzer.tracker_ch[c];
        const led_col = if (ch.active) th.vuColor(ch.level) else th.vu_off;
        term.setCell(cx, y + 1, 0x2502, th.lcd_grid, th.lcd_bg, false);
        term.setCell(cx + 1, y + 1, if (ch.active) 0x25CF else 0x25CB, led_col, th.lcd_bg, true); // ● / ○
        const ch_lbl = std.fmt.bufPrint(&buf, "{d}:{s}", .{ c + 1, ch.name }) catch "CH";
        _ = term.putStr(cx + 2, y + 1, ch_slot_w - 3, ch_lbl, th.text_highlight, th.lcd_bg, true);
    }

    // Row y+2: Per-channel Horizontal VU Meters (signature AdTracker II / RAD look!)
    if (h >= 3) {
        _ = term.putStr(x, y + 2, 4, "VU  ", th.text_muted, th.lcd_bg, false);
        for (0..vis_ch) |c| {
            const cx = x + 4 + @as(i32, @intCast(c)) * ch_slot_w;
            const ch = analyzer.tracker_ch[c];
            term.setCell(cx, y + 2, 0x2502, th.lcd_grid, th.lcd_bg, false);
            term.drawSmoothHBar(cx + 1, y + 2, ch_slot_w - 1, ch.level, ch.peak, th, th.lcd_bg);
        }
    }

    // Rows y+3..y+h-1: Scrolling Hex Tracker Pattern Matrix!
    const pat_rows = h - 3;
    if (pat_rows <= 0) return;

    var pr: i32 = 0;
    while (pr < pat_rows) : (pr += 1) {
        const is_playhead = (pr == 0);
        const hist_idx = (analyzer.pattern_head + 16 - @as(usize, @intCast(pr))) % 16;
        const row_data = analyzer.pattern_hist[hist_idx];
        const row_bg = if (is_playhead) th.tracker_row_hi else th.lcd_bg;
        const fade: f32 = if (is_playhead) 1.0 else @max(0.32, 1.0 - @as(f32, @floatFromInt(pr)) * 0.14);

        const rnum_s = std.fmt.bufPrint(&buf, "{X:0>2} ", .{row_data.row_num}) catch "00 ";
        const rnum_fg = if (is_playhead) th.text_highlight else (if ((row_data.row_num & 3) == 0) th.lcd_accent.scale(fade) else th.text_muted.scale(fade));
        _ = term.putStr(x, y + 3 + pr, 4, if (is_playhead) ">" else " ", th.text_highlight, row_bg, true);
        _ = term.putStr(x + 1, y + 3 + pr, 3, rnum_s, rnum_fg, row_bg, is_playhead);

        for (0..vis_ch) |c| {
            const cx = x + 4 + @as(i32, @intCast(c)) * ch_slot_w;
            term.fillRect(cx, y + 3 + pr, ch_slot_w, 1, ' ', th.lcd_grid, row_bg);
            term.setCell(cx, y + 3 + pr, 0x2502, th.lcd_grid, row_bg, false);

            const note = row_data.notes[c];
            const has_note = note[0] != '-';
            const note_fg = if (has_note) th.tracker_note.scale(fade) else th.lcd_fg_dim;
            _ = term.putStr(cx + 1, y + 3 + pr, 3, &note, note_fg, row_bg, is_playhead and has_note);

            if (ch_slot_w >= 8) {
                const inst_s = if (has_note) (std.fmt.bufPrint(&buf, " {X:0>2}", .{c + 1}) catch " 01") else " ..";
                _ = term.putStr(cx + 4, y + 3 + pr, 3, inst_s, if (has_note) th.tracker_inst.scale(fade) else th.lcd_fg_dim, row_bg, false);
            }
            if (ch_slot_w >= 11) {
                const vol = row_data.vols[c];
                const vol_s = if (vol > 2) (std.fmt.bufPrint(&buf, " {X:0>2}", .{vol}) catch " 00") else " ..";
                _ = term.putStr(cx + 7, y + 3 + pr, 3, vol_s, if (vol > 2) th.tracker_vol.scale(fade) else th.lcd_fg_dim, row_bg, false);
            }
        }
    }
}

fn drawVisOscilloscope(term: *Terminal, analyzer: *const dsp.Analyzer, th: *const Theme, x: i32, y: i32, w: i32, h: i32) void {
    const show_xy = w >= 48;
    const xy_w: i32 = if (show_xy) @min(h * 2 + 6, @divTrunc(w, 3)) else 0;
    const scope_w = if (show_xy) w - xy_w - 1 else w;

    // Left: Triggered Dual-Trace Braille Stereo Oscilloscope
    if (scope_w >= 8) {
        var canvas = BrailleCanvas.init(@intCast(scope_w), @intCast(h));
        const pw = canvas.pixW();
        const ph = canvas.pixH();
        const mid_y = @divTrunc(ph, 2);
        const amp = @as(f32, @floatFromInt(ph - 2)) * 0.45;

        var prev_ly: i32 = mid_y;
        var prev_ry: i32 = mid_y;
        var px: i32 = 0;
        while (px < pw) : (px += 1) {
            const idx: usize = @min(511, @as(usize, @intCast(px)) * 512 / @as(usize, @intCast(@max(1, pw))));
            const sl = std.math.clamp(analyzer.scope_l[idx] * 1.35, -1.0, 1.0);
            const sr = std.math.clamp(analyzer.scope_r[idx] * 1.35, -1.0, 1.0);
            const ly: i32 = mid_y - @as(i32, @intFromFloat(sl * amp));
            const ry: i32 = mid_y - @as(i32, @intFromFloat(sr * amp));
            if (px > 0) {
                canvas.drawLine(px - 1, prev_ry, px, ry, th.scope_r);
                canvas.drawLine(px - 1, prev_ly, px, ly, th.scope_l);
            } else {
                canvas.setPixel(px, ry, th.scope_r);
                canvas.setPixel(px, ly, th.scope_l);
            }
            prev_ly = ly;
            prev_ry = ry;
        }
        canvas.blit(term, x, y, th.lcd_bg, th.lcd_grid);
        _ = term.putStr(x + 1, y, 16, "L/R CRT SCOPE", th.text_muted, th.lcd_bg, false);
    }

    // Right: Stereo Lissajous X-Y Vectorscope
    if (show_xy and xy_w >= 8) {
        const vx = x + scope_w;
        var row: i32 = 0;
        while (row < h) : (row += 1) {
            term.setCell(vx, y + row, 0x2502, th.lcd_grid, th.lcd_bg, false);
        }
        var xy = BrailleCanvas.init(@intCast(xy_w), @intCast(h));
        const pw = xy.pixW();
        const ph = xy.pixH();
        const cx = @divTrunc(pw, 2);
        const cy = @divTrunc(ph, 2);
        const rx = @as(f32, @floatFromInt(pw - 2)) * 0.44;
        const ry = @as(f32, @floatFromInt(ph - 2)) * 0.44;

        for (0..256) |i| {
            const sl = analyzer.scope_l[i * 2];
            const sr = analyzer.scope_r[i * 2];
            // M/S rotation so mono = vertical line, stereo = lush Lissajous bloom
            const sx = std.math.clamp((sl - sr) * 0.85, -1.0, 1.0);
            const sy = std.math.clamp((sl + sr) * 0.85, -1.0, 1.0);
            const px: i32 = cx + @as(i32, @intFromFloat(sx * rx));
            const py: i32 = cy - @as(i32, @intFromFloat(sy * ry));
            const t = @as(f32, @floatFromInt(i)) / 256.0;
            xy.setPixel(px, py, Rgb.lerp(th.scope_r, th.scope_l, t));
        }
        xy.blit(term, vx + 1, y, th.lcd_bg, th.lcd_grid);
        _ = term.putStr(vx + 2, y, xy_w - 2, "X/Y VECTOR", th.text_muted, th.lcd_bg, false);
    }
}

fn drawVisWaterfall(term: *Terminal, analyzer: *const dsp.Analyzer, th: *const Theme, x: i32, y: i32, w: i32, h: i32) void {
    const shades = [_]u21{ ' ', 0x2591, 0x2592, 0x2593, 0x2588 }; //  ░▒▓█
    var row: i32 = 0;
    while (row < h) : (row += 1) {
        const age: usize = @min(dsp.WATERFALL_ROWS - 1, @as(usize, @intCast(row)));
        const ridx = (analyzer.waterfall_head + dsp.WATERFALL_ROWS - age) % dsp.WATERFALL_ROWS;
        const fade = @max(0.28, 1.0 - @as(f32, @floatFromInt(row)) * 0.06);

        var col: i32 = 0;
        while (col < w) : (col += 1) {
            const b_idx: usize = @min(dsp.NUM_SPECTRUM_BARS - 1, @as(usize, @intCast(col)) * dsp.NUM_SPECTRUM_BARS / @as(usize, @intCast(@max(1, w))));
            const v = analyzer.waterfall[ridx][b_idx];
            const s_idx: usize = @min(4, @as(usize, @intFromFloat(std.math.clamp(v * 5.0, 0.0, 4.99))));
            const fg = th.vuColor(v).scale(fade);
            const bg = if (v > 0.55) th.vuColor(v * 0.5).scale(0.32 * fade) else th.lcd_bg;
            term.setCell(x + col, y + row, shades[s_idx], fg, bg, row == 0 and v > 0.7);
        }
    }
}

fn drawEqPanel(
    term: *Terminal,
    view: *AppView,
    eq: *const dsp.GraphicEq,
    th: *const Theme,
    x: i32,
    y: i32,
    w: i32,
    h: i32,
) void {
    const focused = (view.focus == .equalizer);
    term.drawBevelBox(x, y, w, h, th.chassis_bg, th.bevel_hi, th.bevel_lo);
    drawTitleBar(term, th, x + 1, y, w - 2, "WINAMP 10-BAND EQUALIZER", if (focused) "FOCUS" else "[TAB]", focused);

    // Controls strip at y+1 (Rounded Powerline Chips!)
    const cy = y + 1;
    const on_lbl = if (eq.enabled) "ON" else "OFF";
    const on_w = drawChipButton(term, x + 2, cy, on_lbl, eq.enabled, th, th.chassis_bg, &view.hits.btn_eq_toggle);

    var pbuf: [48]u8 = undefined;
    const preset_name = dsp.EQ_PRESETS[eq.preset_idx % dsp.EQ_PRESETS.len].name;
    const plbl = std.fmt.bufPrint(&pbuf, " {s}", .{preset_name}) catch "PRESET";
    const plen = drawChipButton(term, x + 3 + on_w, cy, plbl, false, th, th.chassis_bg, &view.hits.btn_eq_preset);

    // Selected band dB rounded chip
    const sel_db: f32 = if (view.eq_selected_col == 0) eq.preamp_db else eq.gains_db[view.eq_selected_col - 1];
    const sel_lbl: []const u8 = if (view.eq_selected_col == 0) "PRE" else dsp.EQ_LABELS[view.eq_selected_col - 1];
    const db_sign: []const u8 = if (sel_db > 0.05) "+" else "";
    const db_s = std.fmt.bufPrint(&pbuf, "{s} {s}{d:.0}dB", .{ sel_lbl, db_sign, sel_db }) catch "0dB";
    const db_w: i32 = @as(i32, @intCast(db_s.len)) + 2;
    if (x + 4 + on_w + plen + db_w < x + w - 2) {
        _ = term.drawRoundedChip(x + w - 2 - db_w, cy, db_s, th.lcd_fg, th.lcd_bg, th.chassis_bg, true);
    }

    // Optional Braille EQ Curve preview if enough vertical space (h >= 12)
    var slider_top = y + 2;
    if (h >= 11) {
        const curve_h: i32 = 3;
        const curve_w = w - 4;
        term.drawLcdBox(x + 2, y + 2, curve_w, curve_h, th.lcd_bg, th.bevel_hi, th.bevel_lo);
        if (curve_w >= 8) {
            var canvas = BrailleCanvas.init(@intCast(curve_w - 2), 1);
            const pw = canvas.pixW();
            const ph = canvas.pixH();
            var prev_y: i32 = @divTrunc(ph, 2);
            var px: i32 = 0;
            while (px < pw) : (px += 1) {
                const t = @as(f32, @floatFromInt(px)) / @as(f32, @floatFromInt(@max(1, pw - 1)));
                const f_hz = 50.0 * @exp(std.math.log(f32, std.math.e, 18000.0 / 50.0) * t);
                const db = eq.evaluateCurveDb(f_hz);
                const py: i32 = std.math.clamp(@divTrunc(ph, 2) - @as(i32, @intFromFloat((db / 14.0) * @as(f32, @floatFromInt(ph)) * 0.5)), 0, ph - 1);
                const col = if (eq.enabled) th.vuColor(std.math.clamp((db + 12.0) / 24.0, 0.0, 1.0)) else th.lcd_fg_dim;
                if (px > 0) canvas.drawLine(px - 1, prev_y, px, py, col) else canvas.setPixel(px, py, col);
                prev_y = py;
            }
            canvas.blit(term, x + 3, y + 3, th.lcd_bg, th.lcd_grid);
        }
        slider_top = y + 5;
    }

    // Vertical Fader Bank: Preamp + 10 classic Winamp bands
    const slider_bot = y + h - 3;
    const slider_h = @max(2, slider_bot - slider_top + 1);
    const label_y = y + h - 2;

    // dB axis labels on far left
    _ = term.putStr(x + 2, slider_top, 3, "+12", th.text_muted, th.chassis_bg, false);
    _ = term.putStr(x + 2, slider_top + @divTrunc(slider_h, 2), 3, "  0", th.text_muted, th.chassis_bg, false);
    _ = term.putStr(x + 2, slider_bot, 3, "-12", th.text_muted, th.chassis_bg, false);

    const bank_x = x + 6;
    const bank_w = w - 8;
    const step_x: i32 = @max(3, @divTrunc(bank_w, 12));

    // Preamp fader (column 0)
    drawEqFader(term, bank_x, slider_top, slider_h, label_y, eq.preamp_db, "PRE", focused and view.eq_selected_col == 0, eq.enabled, th, &view.hits.eq_preamp);

    // 10 Frequency Band faders (columns 1..10)
    for (0..dsp.NUM_EQ_BANDS) |b| {
        const fx = bank_x + step_x + 1 + @as(i32, @intCast(b)) * step_x;
        if (fx + 2 >= x + w - 1) break;
        drawEqFader(
            term,
            fx,
            slider_top,
            slider_h,
            label_y,
            eq.gains_db[b],
            dsp.EQ_LABELS[b],
            focused and view.eq_selected_col == b + 1,
            eq.enabled,
            th,
            &view.hits.eq_bands[b],
        );
    }
}

fn drawEqFader(
    term: *Terminal,
    x: i32,
    top_y: i32,
    h: i32,
    label_y: i32,
    db: f32,
    lbl: []const u8,
    selected: bool,
    enabled: bool,
    th: *const Theme,
    hit: *Rect,
) void {
    const norm = std.math.clamp((db + 12.0) / 24.0, 0.0, 1.0);
    const thumb_row = top_y + h - 1 - @as(i32, @intFromFloat(norm * @as(f32, @floatFromInt(@max(1, h - 1)))));
    const mid_row = top_y + @divTrunc(h, 2);

    hit.* = .{ .x = x, .y = top_y, .w = 3, .h = h };

    var ry: i32 = top_y;
    while (ry < top_y + h) : (ry += 1) {
        const row_norm = 1.0 - (@as(f32, @floatFromInt(ry - top_y)) / @as(f32, @floatFromInt(@max(1, h - 1))));
        const bg = if (selected) th.tracker_row_hi else th.lcd_bg;
        if (ry == thumb_row) {
            const tcol = if (selected) th.text_highlight else (if (enabled) th.lcd_accent else th.text_muted);
            term.setCell(x, ry, 0x2590, tcol, bg, true);
            term.setCell(x + 1, ry, 0x2588, tcol, bg, true);
            term.setCell(x + 2, ry, 0x258C, tcol, bg, true);
        } else {
            const filled = (ry >= thumb_row and ry <= mid_row) or (ry <= thumb_row and ry >= mid_row);
            const rail_col = if (!enabled) th.vu_off else if (filled) th.vuColor(row_norm) else th.lcd_grid;
            term.setCell(x, ry, ' ', rail_col, bg, false);
            term.setCell(x + 1, ry, if (filled) 0x2503 else 0x2502, rail_col, bg, filled);
            term.setCell(x + 2, ry, ' ', rail_col, bg, false);
        }
    }

    const lfg = if (selected) th.text_highlight else th.text_muted;
    _ = term.putStr(x, label_y, 3, lbl, lfg, th.chassis_bg, selected);
}

fn drawPlaylistPanel(
    term: *Terminal,
    view: *AppView,
    engine: *audio.AudioEngine,
    playlist: *pl_mod.Playlist,
    th: *const Theme,
    x: i32,
    y: i32,
    w: i32,
    h: i32,
) void {
    const focused = (view.focus == .playlist);
    term.drawBevelBox(x, y, w, h, th.chassis_bg, th.bevel_hi, th.bevel_lo);

    var hdr_buf: [48]u8 = undefined;
    var tot_buf: [16]u8 = undefined;
    const tot_s = fmtTime(&tot_buf, playlist.totalDuration());
    const right_s = std.fmt.bufPrint(&hdr_buf, "{d} TRK / {s}", .{ playlist.tracks.items.len, tot_s }) catch "PLAYLIST";
    drawTitleBar(term, th, x + 1, y, w - 2, "WINAMP PLAYLIST EDITOR", right_s, focused);

    const lx = x + 2;
    const ly = y + 1;
    const lw = w - 4;
    const lh = h - 3;
    if (lh <= 0 or lw <= 6) return;

    term.drawLcdBox(lx, ly, lw, lh + 1, th.lcd_bg, th.bevel_hi, th.bevel_lo);
    const list_x = lx + 1;
    const list_y = ly + 1;
    const list_w = lw - 2;
    const vis_rows: usize = @intCast(@max(1, lh - 1));
    view.hits.pl_list = .{ .x = list_x, .y = list_y, .w = list_w, .h = @intCast(vis_rows) };

    // Keep selected row visible
    if (playlist.selected_idx < playlist.scroll_top) {
        playlist.scroll_top = playlist.selected_idx;
    } else if (playlist.selected_idx >= playlist.scroll_top + vis_rows) {
        playlist.scroll_top = playlist.selected_idx + 1 - vis_rows;
    }

    if (playlist.tracks.items.len == 0) {
        _ = term.putStr(list_x + 2, list_y + 1, list_w - 4, "Playlist is empty. Press [O] to add music or [D] for FM Demo!", th.text_muted, th.lcd_bg, false);
    } else {
        const play_st = engine.getState();

        var row_buf: [160]u8 = undefined;
        var dbuf: [16]u8 = undefined;

        for (0..vis_rows) |r| {
            const idx = playlist.scroll_top + r;
            if (idx >= playlist.tracks.items.len) break;
            const tr = &playlist.tracks.items[idx];
            const is_cur = (playlist.current_idx != null and playlist.current_idx.? == idx);
            const is_sel = (playlist.selected_idx == idx);

            const row_bg = if (is_sel and focused) th.sel_bg else if (is_cur) th.tracker_row_hi else th.lcd_bg;
            const row_fg = if (is_sel and focused) th.sel_fg else if (is_cur) th.playing_fg else th.lcd_fg;
            const ry = list_y + @as(i32, @intCast(r));

            term.fillRect(list_x, ry, list_w, 1, ' ', row_fg, row_bg);

            // Clean Font Awesome Play / Pause / Stop icon on the active track
            if (is_cur) {
                const cur_glyph: u21 = switch (play_st) {
                    .playing => term_mod.GLYPH_PLAY,
                    .paused => term_mod.GLYPH_PAUSE,
                    .stopped => term_mod.GLYPH_STOP,
                };
                const cur_col = if (play_st == .playing) th.text_highlight else th.playing_fg;
                term.setCell(list_x, ry, cur_glyph, cur_col, row_bg, true);
            } else {
                term.setCell(list_x, ry, term_mod.GLYPH_FILE_AUDIO, if (is_sel and focused) th.sel_fg else th.text_muted, row_bg, false);
            }

            const title_s = if (tr.artist.len > 0)
                (std.fmt.bufPrint(&row_buf, " {d:0>3}. {s} - {s}", .{ idx + 1, tr.artist, tr.display_name }) catch tr.display_name)
            else
                (std.fmt.bufPrint(&row_buf, " {d:0>3}. {s}", .{ idx + 1, tr.display_name }) catch tr.display_name);

            const right_reserved: i32 = if (list_w >= 36) 15 else 7;
            _ = term.putStr(list_x + 1, ry, list_w - right_reserved - 1, title_s, row_fg, row_bg, is_cur or (is_sel and focused));

            // Rounded Powerline format chip + duration on right
            if (list_w >= 36) {
                const chip_bg = if (is_cur) th.pill_primary_bg else th.pill_secondary_bg;
                const chip_fg = if (is_cur) th.pill_primary_fg else th.lcd_accent;
                const cs = std.mem.trim(u8, tr.codecSlice(), " ");
                _ = term.drawRoundedChip(list_x + list_w - 14, ry, cs, chip_fg, chip_bg, row_bg, is_cur);
            }
            const ds = if (tr.duration_sec > 0.0) fmtTime(&dbuf, tr.duration_sec) else "--:--";
            _ = term.putStr(list_x + list_w - 6, ry, 6, ds, if (is_cur) th.text_highlight else th.text_muted, row_bg, is_cur);
        }
    }

    // Bottom Winamp-style Playlist Action Bar with Font Awesome + Rounded Powerline Chips!
    const fy = y + h - 1;
    var bx = x + 2;
    bx += drawChipButton(term, bx, fy, " ADD", false, th, th.chassis_bg, &view.hits.pl_btn_add) + 1;
    bx += drawChipButton(term, bx, fy, " REM", false, th, th.chassis_bg, &view.hits.pl_btn_rem) + 1;
    bx += drawChipButton(term, bx, fy, " -DIR", false, th, th.chassis_bg, &view.hits.pl_btn_rem_dir) + 1;
    bx += drawChipButton(term, bx, fy, " REM ALL", false, th, th.chassis_bg, &view.hits.pl_btn_clr) + 1;
    if (bx + 11 < x + w - 1) {
        bx += drawChipButton(term, bx, fy, " 12 DEMO", false, th, th.chassis_bg, &view.hits.pl_btn_demo) + 1;
    }
    if (bx + 16 < x + w - 1) {
        _ = term.putStr(bx, fy, x + w - bx - 1, " [Del]Rem [Shift+Del]RemAll", th.text_muted, th.chassis_bg, false);
    }
}

fn drawStatusBar(
    term: *Terminal,
    view: *AppView,
    engine: *audio.AudioEngine,
    eq: *const dsp.GraphicEq,
    th: *const Theme,
    x: i32,
    y: i32,
    w: i32,
) void {
    term.fillRect(x, y, w, 1, ' ', th.text_muted, th.bg_outer);

    var cx = x;
    const st = engine.getState();
    const st_txt = switch (st) {
        .playing => "  PLAYING ",
        .paused => "  PAUSED ",
        .stopped => "  STOPPED ",
    };
    const st_bg = switch (st) {
        .playing => th.btn_active_bg,
        .paused => th.pill_primary_bg,
        .stopped => th.pill_secondary_bg,
    };
    const st_fg = switch (st) {
        .playing => th.btn_active_fg,
        .paused => th.pill_primary_fg,
        .stopped => th.pill_secondary_fg,
    };

    cx += term.putStr(cx, y, 16, st_txt, st_fg, st_bg, true);
    term.setCell(cx, y, term_mod.GLYPH_PL_RIGHT, st_bg, th.pill_secondary_bg, false);
    cx += 1;

    var seg_buf: [48]u8 = undefined;
    const vis_s = std.fmt.bufPrint(&seg_buf, " {s} ", .{view.vis_mode.label()}) catch " VIS ";
    cx += term.putStr(cx, y, 18, vis_s, th.pill_secondary_fg, th.pill_secondary_bg, true);
    term.setCell(cx, y, term_mod.GLYPH_PL_RIGHT, th.pill_secondary_bg, th.title_bg, false);
    cx += 1;

    const eq_s = std.fmt.bufPrint(&seg_buf, " EQ:{s} ", .{if (eq.enabled) dsp.EQ_PRESETS[eq.preset_idx % dsp.EQ_PRESETS.len].name else "OFF"}) catch " EQ ";
    cx += term.putStr(cx, y, 22, eq_s, th.title_fg, th.title_bg, false);
    term.setCell(cx, y, term_mod.GLYPH_PL_RIGHT, th.title_bg, th.bg_outer, false);
    cx += 1;

    // Show toast or error message, or quick key hints
    var err_buf: [128]u8 = undefined;
    const err_s = engine.getLastError(&err_buf);
    if (view.toast_timer > 0.0 and view.toast_len > 0) {
        _ = term.putStr(cx + 1, y, w - cx - 2, view.toast_buf[0..view.toast_len], th.text_highlight, th.bg_outer, true);
    } else if (err_s.len > 0) {
        _ = term.putStr(cx + 1, y, w - cx - 2, err_s, th.vu_peak, th.bg_outer, true);
    } else {
        const hints = " [Space]Play [V]Vis [T]Theme [O]Open [Ctrl+P/F4]Settings [I]About [?]Help [Q]Quit";
        _ = term.putStr(cx, y, w - cx - 11, hints, th.text_muted, th.bg_outer, false);
    }

    // Right-aligned Powerline rounded version chip
    if (w >= 90) {
        _ = term.drawRoundedChip(x + w - 11, y, " v1.2.1 ", th.pill_secondary_fg, th.pill_secondary_bg, th.bg_outer, true);
    }
}

fn drawBrowserModal(term: *Terminal, view: *AppView, browser: *pl_mod.FileBrowser, th: *const Theme, w: i32, h: i32) void {
    const mw: i32 = @min(w - 4, 92);
    const mh: i32 = @min(h - 3, 26);
    const mx = @divTrunc(w - mw, 2);
    const my = @divTrunc(h - mh, 2);

    term.drawBevelBox(mx, my, mw, mh, th.chassis_bg, th.bevel_hi, th.bevel_lo);
    drawTitleBar(term, th, mx + 1, my, mw - 2, "FILE & FOLDER BROWSER (MULTI-DRIVE)", "[ESC] CLOSE", true);

    // Row my+1: Current path / Drives indicator + Quick Rounded Powerline Action Chips
    const path_display = if (browser.in_drives_view)
        (if (builtin.os.tag == .windows) "MY COMPUTER // WINDOWS DRIVES (Select a drive root)" else "SYSTEM ROOTS & MOUNTED VOLUMES (Select a mount)")
    else
        browser.cwd_path;
    const btns_w: i32 = 57;
    _ = term.putStr(mx + 2, my + 1, @max(10, mw - btns_w - 4), path_display, th.lcd_accent, th.chassis_bg, true);

    var bx = mx + mw - 2;
    bx -= 9; //  CLOSE
    _ = drawChipButton(term, bx, my + 1, " CLOSE", false, th, th.chassis_bg, &view.hits.br_btn_close);
    bx -= 12; //  REM ALL + gap
    _ = drawChipButton(term, bx, my + 1, " REM ALL", false, th, th.chassis_bg, &view.hits.br_btn_clr_all);
    bx -= 12; //  REM DIR + gap
    _ = drawChipButton(term, bx, my + 1, " REM DIR", false, th, th.chassis_bg, &view.hits.br_btn_rem_dir);
    bx -= 12; //  ADD DIR + gap
    _ = drawChipButton(term, bx, my + 1, " ADD DIR", false, th, th.chassis_bg, &view.hits.br_btn_add_dir);
    bx -= 11; //  DRIVES + gap
    _ = drawChipButton(term, bx, my + 1, " DRIVES", browser.in_drives_view, th, th.chassis_bg, &view.hits.br_btn_drives);

    const lx = mx + 2;
    const ly = my + 2;
    const lw = mw - 4;
    const lh = mh - 5;
    term.drawLcdBox(lx, ly, lw, lh, th.lcd_bg, th.bevel_hi, th.bevel_lo);

    const vis_rows: usize = @intCast(@max(1, lh - 2));
    view.hits.browser_list = .{ .x = lx + 1, .y = ly + 1, .w = lw - 2, .h = @intCast(vis_rows) };

    if (browser.selected < browser.scroll) {
        browser.scroll = browser.selected;
    } else if (browser.selected >= browser.scroll + vis_rows) {
        browser.scroll = browser.selected + 1 - vis_rows;
    }

    for (0..vis_rows) |r| {
        const idx = browser.scroll + r;
        if (idx >= browser.entries.items.len) break;
        const entry = browser.entries.items[idx];
        const is_sel = (idx == browser.selected);
        const bg = if (is_sel) th.sel_bg else th.lcd_bg;
        const fg = if (is_sel) th.sel_fg else switch (entry.kind) {
            .drive => th.lcd_accent,
            .dir, .parent => th.text_highlight,
            .file => th.lcd_fg,
        };
        const glyph: u21 = switch (entry.kind) {
            .drive => term_mod.GLYPH_DRIVE,
            .dir, .parent => term_mod.GLYPH_FOLDER,
            .file => term_mod.GLYPH_FILE_AUDIO,
        };
        const ry = ly + 1 + @as(i32, @intCast(r));
        term.fillRect(lx + 1, ry, lw - 2, 1, ' ', fg, bg);
        term.setCell(lx + 2, ry, glyph, fg, bg, is_sel or entry.kind == .drive);
        _ = term.putStr(lx + 4, ry, lw - 6, entry.name, fg, bg, is_sel or entry.isFolderLike());
    }

    const st = browser.statusSlice();
    if (st.len > 0) {
        _ = term.putStr(mx + 2, my + mh - 3, mw - 4, st, th.playing_fg, th.chassis_bg, true);
    }
    _ = term.putStr(mx + 2, my + mh - 2, mw - 4, " [Enter]Open  [Space]Queue  [A]+AddDir  [R]-RemDir  [X]RemAll  [G]Drives  [Bksp]Up", th.text_muted, th.chassis_bg, false);
}

fn drawRecursivePromptModal(term: *Terminal, view: *AppView, th: *const Theme, w: i32, h: i32) void {
    const mw: i32 = @min(w - 6, 70);
    const mh: i32 = 9;
    const mx = @divTrunc(w - mw, 2);
    const my = @divTrunc(h - mh, 2);

    term.drawBevelBox(mx, my, mw, mh, th.chassis_bg, th.bevel_hi, th.bevel_lo);
    drawTitleBar(term, th, mx + 1, my, mw - 2, "ADD FOLDER // SUBFOLDERS DETECTED", "[ESC] CANCEL", true);

    term.drawLcdBox(mx + 2, my + 1, mw - 4, 5, th.lcd_bg, th.bevel_hi, th.bevel_lo);

    var info_buf: [160]u8 = undefined;
    const path_s = view.pending_add_dir.slice();
    const path_line = std.fmt.bufPrint(&info_buf, " Folder: {s}", .{path_s}) catch " Folder";
    _ = term.putStr(mx + 3, my + 2, mw - 6, path_line, th.lcd_accent, th.lcd_bg, true);

    const sub_s = std.fmt.bufPrint(&info_buf, " Found {d} subfolder(s) inside. Add audio files recursively?", .{view.pending_add_dir.subdir_count}) catch " Subfolders detected. Add recursively?";
    _ = term.putStr(mx + 3, my + 3, mw - 6, sub_s, th.text_highlight, th.lcd_bg, true);
    _ = term.putStr(mx + 3, my + 4, mw - 6, " [R / Enter] Include Subfolders   [F] This Folder Only   [Esc] Cancel", th.text_muted, th.lcd_bg, false);

    // Centered Font Awesome + Rounded Powerline Chip Action Buttons
    const by = my + 7;
    var bx = mx + 3;
    bx += drawChipButton(term, bx, by, " RECURSIVE [R]", true, th, th.chassis_bg, &view.hits.confirm_btn_recursive) + 2;
    bx += drawChipButton(term, bx, by, " THIS FOLDER ONLY [F]", false, th, th.chassis_bg, &view.hits.confirm_btn_flat) + 2;
    _ = drawChipButton(term, bx, by, " CANCEL", false, th, th.chassis_bg, &view.hits.confirm_btn_cancel);
}

fn drawHelpModal(term: *Terminal, th: *const Theme, w: i32, h: i32) void {
    const mw: i32 = @min(w - 6, 76);
    const mh: i32 = @min(h - 4, 21);
    const mx = @divTrunc(w - mw, 2);
    const my = @divTrunc(h - mh, 2);

    term.drawBevelBox(mx, my, mw, mh, th.chassis_bg, th.bevel_hi, th.bevel_lo);
    drawTitleBar(term, th, mx + 1, my, mw - 2, "TUI-AMP // KEYBOARD & MOUSE GUIDE", "[ESC/?] CLOSE", true);

    const lines = [_][]const u8{
        "  PLAYBACK (Winamp Classic + Modern)",
        "    Space / X / C   Play / Pause          S           Stop",
        "    Z / B / < / >   Prev / Next Track     Left/Right  Seek -5s / +5s",
        "    ( / )           Prev / Next Subsong (NES/GB/PCE/MSX/Trackers/FSB)",
        "    + / - / Up/Dn   Volume (or navigate)  M           Mute",
        "    [ / ]           Stereo Balance L/R    R / F       Repeat / Shuffle",
        "",
        "  VISUALIZERS, TRACKER & THEMES",
        "    V or 1 / 2 / 3 / 4   Switch Vis (Winamp FFT, AdTracker, Scope, Waterfall)",
        "    T                    Cycle 6 Skins (Gunmetal, Winamp, AdTracker, RAD, Synth, P31)",
        "    Y / Shift+Y          Hot-Swap MIDI Synth (OPL3/OPL2/Genesis/NES/MT-32/SC-55/SF2)",
        "    E / P                Toggle 10-Band EQ / Cycle EQ Presets",
        "    Tab                  Switch focus between Playlist & 10-Band EQ Faders",
        "",
        "  FILES, FOLDERS & 12-TRACK FM COLLECTION",
        "    O / L                Open Multi-Drive File & Folder Browser (C:, D:, H:...)",
        "    In Browser: A / R    +Add Folder / -Remove Folder   G: All Windows Drives",
        "    In Playlist: Del     Remove Track    Shift+D: Remove Folder   Shift+C: Clear",
        "    D                    Load 12 Built-in RAD / AdLib OPL2 / FT2 Demo Tracks",
        "    I / F2               About TUI-AMP (Author, Credits, Tech Stack & GPLv3)",
        "    Ctrl+P / F4 / G      Preferences & Settings (Resume, Playlist, FPS, Seek)",
        "    Mouse                Click buttons, drag Seek/Vol/Balance/EQ, scroll PL!",
        "    Q / Esc              Quit TUI-AMP",
    };

    for (lines, 0..) |line, i| {
        const ry = my + 2 + @as(i32, @intCast(i));
        if (ry >= my + mh - 1) break;
        const is_hdr = line.len > 2 and line[2] != ' ';
        _ = term.putStr(mx + 2, ry, mw - 4, line, if (is_hdr) th.text_highlight else th.text_primary, th.chassis_bg, is_hdr);
    }
}

fn drawAboutModal(term: *Terminal, view: *const AppView, th: *const Theme, w: i32, h: i32) void {
    const mw: i32 = @min(w - 4, 78);
    const mh: i32 = @min(h - 2, 25);
    const mx = @divTrunc(w - mw, 2);
    const my = @divTrunc(h - mh, 2);

    term.drawBevelBox(mx, my, mw, mh, th.chassis_bg, th.bevel_hi, th.bevel_lo);
    drawTitleBar(term, th, mx + 1, my, mw - 2, "ABOUT TUI-AMP // WINAMP + ADTRACKER", "[ESC/I] CLOSE", true);

    // Glowing recessed LCD Header with animated retro block-art logo
    const banner_x = mx + 2;
    const banner_y = my + 1;
    const banner_w = mw - 4;
    const banner_h: i32 = 7;
    term.drawLcdBox(banner_x, banner_y, banner_w, banner_h, th.lcd_bg, th.bevel_hi, th.bevel_lo);

    const logo = [_][]const u8{
        "████████╗██╗   ██╗██╗       █████╗ ███╗   ███╗██████╗ ",
        "╚══██╔══╝██║   ██║██║      ██╔══██╗████╗ ████║██╔══██╗",
        "   ██║   ██║   ██║██║█████╗███████║██╔████╔██║██████╔╝",
        "   ██║   ╚██████╔╝██║╚════╝██╔══██║██║╚██╔╝██║██╔═══╝ ",
    };

    const logo_cols: i32 = 54;
    const logo_ox = banner_x + @max(1, @divTrunc(banner_w - logo_cols, 2));
    for (logo, 0..) |line, r| {
        const ry = banner_y + 1 + @as(i32, @intCast(r));
        var col: i32 = 0;
        var it = std.unicode.Utf8Iterator{ .bytes = line, .i = 0 };
        while (it.nextCodepoint()) |cp| {
            if (logo_ox + col >= banner_x + banner_w - 1) break;
            // Animated phosphor wave gradient across the logo
            const phase = @sin(view.anim_time * 3.0 - @as(f32, @floatFromInt(col)) * 0.14 - @as(f32, @floatFromInt(r)) * 0.45);
            const t = (phase + 1.0) * 0.5;
            const fg = if (cp == 0x2588) Rgb.lerp(th.lcd_fg, th.lcd_accent, t) else th.text_highlight.scale(0.85);
            term.setCell(logo_ox + col, ry, cp, fg, th.lcd_bg, cp == 0x2588);
            col += 1;
        }
    }

    // Animated mini VU pulse bar under the logo inside the LCD
    const sub_y = banner_y + 5;
    if (sub_y < my + mh - 2) {
        const sub_txt = " v1.2.1  •  Winamp 2.9x + AdTracker II / RAD Player in your Terminal ";
        const sub_ox = banner_x + @max(1, @divTrunc(banner_w - @as(i32, @intCast(sub_txt.len)), 2));
        _ = term.putStr(sub_ox, sub_y, banner_w - 2, sub_txt, th.text_highlight, th.lcd_bg, true);
    }

    // Rounded Powerline Chips Row: Author, Repo, License
    var ry = banner_y + banner_h + 1;
    if (ry < my + mh - 2) {
        var px = mx + 2;
        px += term.drawRoundedChip(px, ry, "  Marcelo Frau ", th.pill_primary_fg, th.pill_primary_bg, th.chassis_bg, true) + 1;
        if (px + 20 < mx + mw - 2) {
            px += term.drawRoundedChip(px, ry, "  @marcelofrau ", th.pill_secondary_fg, th.pill_secondary_bg, th.chassis_bg, true) + 1;
        }
        if (px + 13 < mx + mw - 2) {
            _ = term.drawRoundedChip(px, ry, "  GPL-3.0 ", th.btn_active_fg, th.btn_active_bg, th.chassis_bg, true);
        }
    }

    ry += 2;
    const info_x = mx + 2;
    const info_w = mw - 4;
    const info_h = (my + mh - 2) - ry;
    if (info_h >= 4) {
        term.drawLcdBox(info_x, ry, info_w, info_h, th.lcd_bg, th.bevel_hi, th.bevel_lo);

        const entries = [_]struct { key: []const u8, val: []const u8, accent: bool }{
            .{ .key = "AUTHOR     ", .val = "Marcelo Frau  <https://github.com/marcelofrau/tui-amp>", .accent = true },
            .{ .key = "LICENSE    ", .val = "GNU General Public License v3.0 (GPL-3.0) — Free & Open Source", .accent = false },
            .{ .key = "LANGUAGE   ", .val = "Zig 0.17.1 (Zero-flicker 60 FPS TrueColor TUI + Native DSP)", .accent = false },
            .{ .key = "AUDIO OUT  ", .val = switch (builtin.os.tag) {
                .windows => "Windows WinMM (waveOut low-latency quad-buffered PCM 44.1kHz)",
                .macos => "macOS CoreAudio (ffplay / SoX 44.1kHz stereo PCM stream)",
                else => "Linux PulseAudio / WSLg / PipeWire / ALSA (44.1kHz stereo PCM)",
            }, .accent = false },
            .{ .key = "DECODERS   ", .val = "Built-in GM MIDI FM Synth + FFmpeg/openmpt/gme + vgmstream + zxtune", .accent = false },
            .{ .key = "DSP & VIS  ", .val = "10-Band Biquad EQ, Radix-2 Cooley-Tukey FFT, Stereo VU & Phase", .accent = false },
            .{ .key = "FM SYNTH   ", .val = "6 MIDI Engines (OPL3/OPL2/YM2612/NES/MT-32/SC-55) + 12 OPL2 Tracks", .accent = false },
            .{ .key = "FONTS / UI ", .val = "Nerd Fonts + Powerline Chevrons + 2x4 Braille Sub-pixel Canvas", .accent = false },
            .{ .key = "INSPIRATION", .val = "Nullsoft Winamp 2.9x, AdTracker II (DOS OPL2), RAD & FastTracker II", .accent = true },
        };

        const max_lines: usize = @intCast(@max(0, info_h - 2));
        for (entries, 0..) |e, idx| {
            if (idx >= max_lines) break;
            const ly = ry + 1 + @as(i32, @intCast(idx));
            _ = term.putStr(info_x + 2, ly, 12, e.key, th.lcd_accent, th.lcd_bg, true);
            _ = term.putStr(info_x + 14, ly, info_w - 16, e.val, if (e.accent) th.text_highlight else th.text_primary, th.lcd_bg, e.accent);
        }
    }

    // Animated bottom footer line
    const foot_y = my + mh - 2;
    const pulse_bars = [_]u21{ 0x2581, 0x2582, 0x2583, 0x2584, 0x2585, 0x2586, 0x2587, 0x2588 };
    for (0..6) |k| {
        const v = (@sin(view.anim_time * 7.0 + @as(f32, @floatFromInt(k)) * 0.9) + 1.0) * 0.5;
        const bi: usize = @min(7, @as(usize, @intFromFloat(v * 7.9)));
        term.setCell(mx + 2 + @as(i32, @intCast(k)), foot_y, pulse_bars[bi], th.vuColor(v), th.chassis_bg, true);
        term.setCell(mx + mw - 8 + @as(i32, @intCast(k)), foot_y, pulse_bars[bi], th.vuColor(v), th.chassis_bg, true);
    }
    const fmsg = "  \"It really whips the terminal's llama!\"  [Esc / I / Click to Close]  ";
    const fox = mx + @max(9, @divTrunc(mw - @as(i32, @intCast(fmsg.len)), 2));
    _ = term.putStr(fox, foot_y, mw - 18, fmsg, th.lcd_fg, th.chassis_bg, true);
}

fn drawSettingsModal(
    term: *Terminal,
    view: *AppView,
    settings: *const config.Settings,
    eq: *const dsp.GraphicEq,
    config_path: []const u8,
    th: *const Theme,
    w: i32,
    h: i32,
) void {
    const mw: i32 = @min(w - 4, 82);
    const mh: i32 = @min(h - 2, 24);
    const mx = @divTrunc(w - mw, 2);
    const my = @divTrunc(h - mh, 2);

    term.drawBevelBox(mx, my, mw, mh, th.chassis_bg, th.bevel_hi, th.bevel_lo);
    drawTitleBar(term, th, mx + 1, my, mw - 2, "TUI-AMP // PREFERENCES & SETTINGS", "[ESC/F4] CLOSE", true);

    // Top action bar: SAVE NOW | RESET DEFAULTS | CLOSE (Font Awesome)
    var bx = mx + 2;
    bx += drawChipButton(term, bx, my + 1, " SAVE NOW", true, th, th.chassis_bg, &view.hits.cfg_btn_save) + 1;
    bx += drawChipButton(term, bx, my + 1, " RESET DEFAULTS", false, th, th.chassis_bg, &view.hits.cfg_btn_reset) + 1;
    _ = drawChipButton(term, mx + mw - 11, my + 1, " CLOSE", false, th, th.chassis_bg, &view.hits.cfg_btn_close);

    // Settings list recessed LCD
    const lx = mx + 2;
    const ly = my + 2;
    const lw = mw - 4;
    const lh = mh - 5;
    if (lh < 4) return;
    term.drawLcdBox(lx, ly, lw, lh, th.lcd_bg, th.bevel_hi, th.bevel_lo);

    const vis_rows: usize = @intCast(@max(1, lh - 2));
    view.hits.cfg_list = .{ .x = lx + 1, .y = ly + 1, .w = lw - 2, .h = @intCast(vis_rows) };

    if (view.settings_selected < view.settings_scroll) {
        view.settings_scroll = view.settings_selected;
    } else if (view.settings_selected >= view.settings_scroll + vis_rows) {
        view.settings_scroll = view.settings_selected + 1 - vis_rows;
    }

    const labels = [SETTINGS_COUNT][]const u8{
        "Theme / Retro Skin",
        "Visualizer Mode",
        "MIDI Synth Engine (Hot-Swap: Y)",
        "Auto-Resume Playback on Startup",
        "Remember Last Track Position",
        "Remember Last Playlist (M3U8)",
        "Auto-Load 12 Demo Tracks if Empty",
        "10-Band Graphic Equalizer",
        "Equalizer Preset",
        "Seek Step Duration (Left/Right)",
        "Marquee Title Scroll Speed",
        "VU Meter Floating Peak-Hold LEDs",
        "Target UI Frame Rate",
        "Show Equalizer Panel",
        "Show Playlist Panel",
        "LCD Time Display Mode",
    };

    var vbuf: [48]u8 = undefined;
    for (0..vis_rows) |r| {
        const idx = view.settings_scroll + r;
        if (idx >= SETTINGS_COUNT) break;
        const is_sel = (idx == view.settings_selected);
        const ry = ly + 1 + @as(i32, @intCast(r));
        const row_bg = if (is_sel) th.sel_bg else th.lcd_bg;
        const row_fg = if (is_sel) th.sel_fg else th.text_primary;

        term.fillRect(lx + 1, ry, lw - 2, 1, ' ', row_fg, row_bg);
        _ = term.putStr(lx + 2, ry, 2, if (is_sel) "" else " ", th.text_highlight, row_bg, true);
        _ = term.putStr(lx + 4, ry, lw - 32, labels[idx], row_fg, row_bg, is_sel);

        var is_bool_on: ?bool = null;
        const val_str: []const u8 = switch (idx) {
            0 => themes.themes[view.theme_idx % themes.themes.len].name,
            1 => view.vis_mode.label(),
            2 => midi.MidiEngine.fromInt(settings.midi_engine).name(),
            3 => blk: {
                is_bool_on = settings.auto_resume;
                break :blk if (settings.auto_resume) "ON" else "OFF";
            },
            4 => blk: {
                is_bool_on = settings.remember_position;
                break :blk if (settings.remember_position) "ON" else "OFF";
            },
            5 => blk: {
                is_bool_on = settings.remember_playlist;
                break :blk if (settings.remember_playlist) "ON" else "OFF";
            },
            6 => blk: {
                is_bool_on = settings.auto_load_demos;
                break :blk if (settings.auto_load_demos) "ON" else "OFF";
            },
            7 => blk: {
                is_bool_on = eq.enabled;
                break :blk if (eq.enabled) "ON" else "BYPASS";
            },
            8 => dsp.EQ_PRESETS[eq.preset_idx % dsp.EQ_PRESETS.len].name,
            9 => std.fmt.bufPrint(&vbuf, "{d} sec", .{settings.seek_step_sec}) catch "5 sec",
            10 => switch (settings.marquee_speed) {
                0 => "OFF (Static)",
                1...5 => "Slow",
                6...10 => "Classic",
                else => "Fast",
            },
            11 => blk: {
                is_bool_on = settings.vu_peak_hold;
                break :blk if (settings.vu_peak_hold) "ON" else "OFF";
            },
            12 => std.fmt.bufPrint(&vbuf, "{d} FPS", .{settings.fps_cap}) catch "60 FPS",
            13 => blk: {
                is_bool_on = view.show_eq;
                break :blk if (view.show_eq) "SHOWN" else "HIDDEN";
            },
            14 => blk: {
                is_bool_on = view.show_pl;
                break :blk if (view.show_pl) "SHOWN" else "HIDDEN";
            },
            15 => if (view.show_remaining) "Remaining (-MM:SS)" else "Elapsed (MM:SS)",
            else => "",
        };

        const chip_bg = if (is_bool_on) |on| (if (on) th.btn_active_bg else th.btn_bg) else th.pill_secondary_bg;
        const chip_fg = if (is_bool_on) |on| (if (on) th.btn_active_fg else th.text_muted) else th.pill_secondary_fg;
        const chip_w: i32 = @as(i32, @intCast(val_str.len)) + 2;
        const vx = lx + lw - 2 - chip_w;
        _ = term.drawRoundedChip(vx, ry, val_str, chip_fg, chip_bg, row_bg, is_sel or (is_bool_on orelse false));
    }

    // Bottom info: config file path + instructions
    var pbuf: [160]u8 = undefined;
    const path_lbl = std.fmt.bufPrint(&pbuf, " Config: {s}", .{config_path}) catch " Config: config.ini";
    _ = term.putStr(mx + 2, my + mh - 3, mw - 4, path_lbl, th.lcd_accent, th.chassis_bg, false);
    _ = term.putStr(mx + 2, my + mh - 2, mw - 4, " [Up/Down] Select   [Left/Right/Enter/Click] Change Value   [S] Save   [Esc] Close", th.text_muted, th.chassis_bg, false);
}

fn drawWelcomeModal(term: *Terminal, view: *AppView, th: *const Theme, w: i32, h: i32) void {
    const mw: i32 = @min(w - 4, 78);
    const mh: i32 = @min(h - 2, 16);
    const mx = @divTrunc(w - mw, 2);
    const my = @divTrunc(h - mh, 2);

    term.drawBevelBox(mx, my, mw, mh, th.chassis_bg, th.bevel_hi, th.bevel_lo);
    drawTitleBar(term, th, mx + 1, my, mw - 2, "WELCOME TO TUI-AMP // NERD FONTS PREREQUISITE", "FIRST RUN", true);

    const lx = mx + 2;
    const ly = my + 1;
    const lw = mw - 4;
    const lh = @max(5, mh - 4);
    term.drawLcdBox(lx, ly, lw, lh, th.lcd_bg, th.bevel_hi, th.bevel_lo);

    const lines = [_]struct { txt: []const u8, hi: bool, accent: bool }{
        .{ .txt = "  TUI-AMP requires a Nerd Font (Powerline + Font Awesome glyphs) for its", .hi = true, .accent = false },
        .{ .txt = "  rounded Winamp chips, transport buttons, playlist icons & VU meters.", .hi = true, .accent = false },
        .{ .txt = "", .hi = false, .accent = false },
        .{ .txt = "  Glyph Test:                 ", .hi = false, .accent = true },
        .{ .txt = "  If you see clean icons & rounded caps above, your terminal is all set!", .hi = false, .accent = false },
        .{ .txt = "", .hi = false, .accent = false },
        .{ .txt = "  Seeing boxes [?] or missing glyphs? Install a Nerd Font and select it:", .hi = true, .accent = false },
        .{ .txt = "    • Recommended: JetBrainsMono NF, CaskaydiaCove NF, Hack NF, FiraCode NF", .hi = false, .accent = false },
        .{ .txt = "    • Download:    https://www.nerdfonts.com/font-downloads", .hi = false, .accent = true },
        .{ .txt = "    • Quick Keys:  [O] Open   [Y] MIDI Synth   [T] Skins   [Ctrl+P/F4] Settings", .hi = false, .accent = false },
    };

    const max_rows: usize = @intCast(@max(0, lh - 2));
    for (lines, 0..) |line, i| {
        if (i >= max_rows) break;
        const ry = ly + 1 + @as(i32, @intCast(i));
        const col = if (line.accent) th.lcd_accent else if (line.hi) th.text_highlight else th.lcd_fg;
        _ = term.putStr(lx + 1, ry, lw - 2, line.txt, col, th.lcd_bg, line.hi or line.accent);
    }

    // Centered OK button (Font Awesome check icon U+F00C)
    const btn_lbl = " GOT IT — LET'S PLAY! [Enter / Click]";
    const btn_w: i32 = 40;
    const bx = mx + @max(2, @divTrunc(mw - btn_w, 2));
    const by = my + mh - 2;
    _ = drawChipButton(term, bx, by, btn_lbl, true, th, th.chassis_bg, &view.hits.welcome_btn_ok);
}
