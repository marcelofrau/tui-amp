const std = @import("std");

pub const Rgb = struct {
    r: u8,
    g: u8,
    b: u8,

    pub fn eql(a: Rgb, b: Rgb) bool {
        return a.r == b.r and a.g == b.g and a.b == b.b;
    }

    pub fn lerp(a: Rgb, b: Rgb, t_in: f32) Rgb {
        const t = std.math.clamp(t_in, 0.0, 1.0);
        const ar: f32 = @floatFromInt(a.r);
        const ag: f32 = @floatFromInt(a.g);
        const ab: f32 = @floatFromInt(a.b);
        const br: f32 = @floatFromInt(b.r);
        const bg: f32 = @floatFromInt(b.g);
        const bb: f32 = @floatFromInt(b.b);
        return .{
            .r = @intFromFloat(std.math.clamp(ar + (br - ar) * t, 0.0, 255.0)),
            .g = @intFromFloat(std.math.clamp(ag + (bg - ag) * t, 0.0, 255.0)),
            .b = @intFromFloat(std.math.clamp(ab + (bb - ab) * t, 0.0, 255.0)),
        };
    }

    pub fn scale(c: Rgb, factor: f32) Rgb {
        return .{
            .r = @intFromFloat(std.math.clamp(@as(f32, @floatFromInt(c.r)) * factor, 0.0, 255.0)),
            .g = @intFromFloat(std.math.clamp(@as(f32, @floatFromInt(c.g)) * factor, 0.0, 255.0)),
            .b = @intFromFloat(std.math.clamp(@as(f32, @floatFromInt(c.b)) * factor, 0.0, 255.0)),
        };
    }

    pub fn hex(comptime value: u24) Rgb {
        return .{
            .r = @intCast((value >> 16) & 0xFF),
            .g = @intCast((value >> 8) & 0xFF),
            .b = @intCast(value & 0xFF),
        };
    }
};

pub const Theme = struct {
    name: []const u8,
    short_tag: []const u8,

    // Chassis / metallic deck surfaces
    bg_outer: Rgb,
    chassis_bg: Rgb,
    chassis_alt: Rgb,
    bevel_hi: Rgb,
    bevel_lo: Rgb,

    // Title bar & Powerline badges
    title_bg: Rgb,
    title_fg: Rgb,
    title_stripe: Rgb,
    pill_primary_bg: Rgb,
    pill_primary_fg: Rgb,
    pill_secondary_bg: Rgb,
    pill_secondary_fg: Rgb,

    // Sunken LCD / CRT screen
    lcd_bg: Rgb,
    lcd_grid: Rgb,
    lcd_fg: Rgb,
    lcd_fg_dim: Rgb,
    lcd_accent: Rgb,

    // Buttons / tactile controls
    btn_bg: Rgb,
    btn_fg: Rgb,
    btn_active_bg: Rgb,
    btn_active_fg: Rgb,

    // Text
    text_primary: Rgb,
    text_muted: Rgb,
    text_highlight: Rgb,

    // VU / FFT / Peak gradient ramp
    vu_low: Rgb,
    vu_mid: Rgb,
    vu_high: Rgb,
    vu_peak: Rgb,
    vu_off: Rgb,

    // Oscilloscope / Tracker colors
    scope_l: Rgb,
    scope_r: Rgb,
    tracker_note: Rgb,
    tracker_inst: Rgb,
    tracker_vol: Rgb,
    tracker_row_hi: Rgb,

    // Selection / Playing row in playlist
    sel_bg: Rgb,
    sel_fg: Rgb,
    playing_fg: Rgb,

    /// Continuous gradient color for VU meters and spectrum bars (0.0 .. 1.0)
    pub fn vuColor(self: *const Theme, norm: f32) Rgb {
        const v = std.math.clamp(norm, 0.0, 1.0);
        if (v < 0.60) {
            return Rgb.lerp(self.vu_low, self.vu_mid, v / 0.60);
        } else if (v < 0.88) {
            return Rgb.lerp(self.vu_mid, self.vu_high, (v - 0.60) / 0.28);
        } else {
            return Rgb.lerp(self.vu_high, self.vu_peak, (v - 0.88) / 0.12);
        }
    }
};

pub const themes = [_]Theme{
    // 0: TUI-AMP Gunmetal (Exact social-preview.png brushed steel + emerald + ice-cyan palette)
    .{
        .name = "TUI-AMP Gunmetal (Preview)",
        .short_tag = "GUNMTL",
        .bg_outer = Rgb.hex(0x0D131A),
        .chassis_bg = Rgb.hex(0x2D3740),
        .chassis_alt = Rgb.hex(0x222B33),
        .bevel_hi = Rgb.hex(0x627584),
        .bevel_lo = Rgb.hex(0x10151B),
        .title_bg = Rgb.hex(0x242F38),
        .title_fg = Rgb.hex(0xECFAFF),
        .title_stripe = Rgb.hex(0x1E5A6E),
        .pill_primary_bg = Rgb.hex(0x1B6D80),
        .pill_primary_fg = Rgb.hex(0xECFAFF),
        .pill_secondary_bg = Rgb.hex(0x384652),
        .pill_secondary_fg = Rgb.hex(0xA5F8FF),
        .lcd_bg = Rgb.hex(0x081014),
        .lcd_grid = Rgb.hex(0x122630),
        .lcd_fg = Rgb.hex(0x2EFF7A),
        .lcd_fg_dim = Rgb.hex(0x123826),
        .lcd_accent = Rgb.hex(0x38E8FF),
        .btn_bg = Rgb.hex(0x37434E),
        .btn_fg = Rgb.hex(0xDCEAF2),
        .btn_active_bg = Rgb.hex(0x24C866),
        .btn_active_fg = Rgb.hex(0x05140B),
        .text_primary = Rgb.hex(0xD8E8F0),
        .text_muted = Rgb.hex(0x8094A2),
        .text_highlight = Rgb.hex(0xECFAFF),
        .vu_low = Rgb.hex(0x1AE066),
        .vu_mid = Rgb.hex(0x38E8FF),
        .vu_high = Rgb.hex(0xFFBA24),
        .vu_peak = Rgb.hex(0xFF3044),
        .vu_off = Rgb.hex(0x14242C),
        .scope_l = Rgb.hex(0x2EFF7A),
        .scope_r = Rgb.hex(0x38E8FF),
        .tracker_note = Rgb.hex(0x91FFB9),
        .tracker_inst = Rgb.hex(0x38E8FF),
        .tracker_vol = Rgb.hex(0xFFBA24),
        .tracker_row_hi = Rgb.hex(0x142A36),
        .sel_bg = Rgb.hex(0x183E52),
        .sel_fg = Rgb.hex(0xECFAFF),
        .playing_fg = Rgb.hex(0x94F5FF),
    },
    // 1: Classic Winamp 2.9x Metallic Slate + Phosphor Green LCD
    .{
        .name = "Winamp Classic 2.9x",
        .short_tag = "WINAMP",
        .bg_outer = Rgb.hex(0x10131C),
        .chassis_bg = Rgb.hex(0x232837),
        .chassis_alt = Rgb.hex(0x1B1F2C),
        .bevel_hi = Rgb.hex(0x4E5A78),
        .bevel_lo = Rgb.hex(0x0D1018),
        .title_bg = Rgb.hex(0x1C2540),
        .title_fg = Rgb.hex(0xE8F0FF),
        .title_stripe = Rgb.hex(0x3B5387),
        .pill_primary_bg = Rgb.hex(0x2D6CDF),
        .pill_primary_fg = Rgb.hex(0xFFFFFF),
        .pill_secondary_bg = Rgb.hex(0x36415C),
        .pill_secondary_fg = Rgb.hex(0xD8E2F8),
        .lcd_bg = Rgb.hex(0x070B0E),
        .lcd_grid = Rgb.hex(0x142224),
        .lcd_fg = Rgb.hex(0x00F060),
        .lcd_fg_dim = Rgb.hex(0x194D2F),
        .lcd_accent = Rgb.hex(0x52C4FF),
        .btn_bg = Rgb.hex(0x31394F),
        .btn_fg = Rgb.hex(0xDCE6FF),
        .btn_active_bg = Rgb.hex(0x00A848),
        .btn_active_fg = Rgb.hex(0x04120A),
        .text_primary = Rgb.hex(0xD8E0F0),
        .text_muted = Rgb.hex(0x7C88A8),
        .text_highlight = Rgb.hex(0xFFE066),
        .vu_low = Rgb.hex(0x00D856),
        .vu_mid = Rgb.hex(0xB8F020),
        .vu_high = Rgb.hex(0xFF9E1B),
        .vu_peak = Rgb.hex(0xFF2E4D),
        .vu_off = Rgb.hex(0x19232E),
        .scope_l = Rgb.hex(0x00FF77),
        .scope_r = Rgb.hex(0x38C6FF),
        .tracker_note = Rgb.hex(0x5CFF9D),
        .tracker_inst = Rgb.hex(0xFFD166),
        .tracker_vol = Rgb.hex(0x52C4FF),
        .tracker_row_hi = Rgb.hex(0x162538),
        .sel_bg = Rgb.hex(0x1D488F),
        .sel_fg = Rgb.hex(0xFFFFFF),
        .playing_fg = Rgb.hex(0x3BFF7A),
    },
    // 1: AdTracker II / DOS VGA Cobalt Tracker
    .{
        .name = "AdTracker II (DOS OPL2)",
        .short_tag = "ADTRK2",
        .bg_outer = Rgb.hex(0x030818),
        .chassis_bg = Rgb.hex(0x0A1845),
        .chassis_alt = Rgb.hex(0x071236),
        .bevel_hi = Rgb.hex(0x3874D4),
        .bevel_lo = Rgb.hex(0x030718),
        .title_bg = Rgb.hex(0x123278),
        .title_fg = Rgb.hex(0xFFFFFF),
        .title_stripe = Rgb.hex(0x2864B8),
        .pill_primary_bg = Rgb.hex(0x00B8D4),
        .pill_primary_fg = Rgb.hex(0x031018),
        .pill_secondary_bg = Rgb.hex(0x18346E),
        .pill_secondary_fg = Rgb.hex(0xA6E8FF),
        .lcd_bg = Rgb.hex(0x030A1E),
        .lcd_grid = Rgb.hex(0x0D224E),
        .lcd_fg = Rgb.hex(0x40F8FF),
        .lcd_fg_dim = Rgb.hex(0x144564),
        .lcd_accent = Rgb.hex(0xFFE64D),
        .btn_bg = Rgb.hex(0x152B62),
        .btn_fg = Rgb.hex(0xC2E6FF),
        .btn_active_bg = Rgb.hex(0x00D4E8),
        .btn_active_fg = Rgb.hex(0x031020),
        .text_primary = Rgb.hex(0xC8E4FF),
        .text_muted = Rgb.hex(0x5E82BA),
        .text_highlight = Rgb.hex(0xFFF055),
        .vu_low = Rgb.hex(0x00E5FF),
        .vu_mid = Rgb.hex(0x55FF66),
        .vu_high = Rgb.hex(0xFFE640),
        .vu_peak = Rgb.hex(0xFF4265),
        .vu_off = Rgb.hex(0x0B1E44),
        .scope_l = Rgb.hex(0x40F8FF),
        .scope_r = Rgb.hex(0xFFE64D),
        .tracker_note = Rgb.hex(0xFFFFFF),
        .tracker_inst = Rgb.hex(0x40F8FF),
        .tracker_vol = Rgb.hex(0x55FF88),
        .tracker_row_hi = Rgb.hex(0x14336E),
        .sel_bg = Rgb.hex(0x007A9E),
        .sel_fg = Rgb.hex(0xFFFFFF),
        .playing_fg = Rgb.hex(0xFFF055),
    },
    // 2: RAD Player Amber CRT Hardware Monitor
    .{
        .name = "RAD Player Amber CRT",
        .short_tag = "RAD-CRT",
        .bg_outer = Rgb.hex(0x0B0704),
        .chassis_bg = Rgb.hex(0x1B140C),
        .chassis_alt = Rgb.hex(0x140E08),
        .bevel_hi = Rgb.hex(0x6E4C24),
        .bevel_lo = Rgb.hex(0x080502),
        .title_bg = Rgb.hex(0x2D1E0E),
        .title_fg = Rgb.hex(0xFFE0A3),
        .title_stripe = Rgb.hex(0x784E1A),
        .pill_primary_bg = Rgb.hex(0xE88A14),
        .pill_primary_fg = Rgb.hex(0x120A02),
        .pill_secondary_bg = Rgb.hex(0x3D2A14),
        .pill_secondary_fg = Rgb.hex(0xFFD280),
        .lcd_bg = Rgb.hex(0x090602),
        .lcd_grid = Rgb.hex(0x241708),
        .lcd_fg = Rgb.hex(0xFFB31A),
        .lcd_fg_dim = Rgb.hex(0x52350A),
        .lcd_accent = Rgb.hex(0xFFE49E),
        .btn_bg = Rgb.hex(0x2F2112),
        .btn_fg = Rgb.hex(0xFFCF78),
        .btn_active_bg = Rgb.hex(0xFF9F1C),
        .btn_active_fg = Rgb.hex(0x140A02),
        .text_primary = Rgb.hex(0xF5D59C),
        .text_muted = Rgb.hex(0x947244),
        .text_highlight = Rgb.hex(0xFFF0C2),
        .vu_low = Rgb.hex(0xC97A10),
        .vu_mid = Rgb.hex(0xFFB81C),
        .vu_high = Rgb.hex(0xFFE066),
        .vu_peak = Rgb.hex(0xFF3D2E),
        .vu_off = Rgb.hex(0x22160A),
        .scope_l = Rgb.hex(0xFFBA26),
        .scope_r = Rgb.hex(0xFF6B2B),
        .tracker_note = Rgb.hex(0xFFE49E),
        .tracker_inst = Rgb.hex(0xFFA822),
        .tracker_vol = Rgb.hex(0xE67E22),
        .tracker_row_hi = Rgb.hex(0x2A1C0B),
        .sel_bg = Rgb.hex(0x7A480D),
        .sel_fg = Rgb.hex(0xFFF5D6),
        .playing_fg = Rgb.hex(0xFFD15C),
    },
    // 3: Neon Synthwave / Outrun Hardware Rack
    .{
        .name = "Neon Synthwave Rack",
        .short_tag = "SYNTH",
        .bg_outer = Rgb.hex(0x090512),
        .chassis_bg = Rgb.hex(0x170E2B),
        .chassis_alt = Rgb.hex(0x110A22),
        .bevel_hi = Rgb.hex(0x5B3699),
        .bevel_lo = Rgb.hex(0x07030F),
        .title_bg = Rgb.hex(0x27134A),
        .title_fg = Rgb.hex(0xFFE6FA),
        .title_stripe = Rgb.hex(0x7C2EA8),
        .pill_primary_bg = Rgb.hex(0xFF2A85),
        .pill_primary_fg = Rgb.hex(0xFFFFFF),
        .pill_secondary_bg = Rgb.hex(0x2D1B54),
        .pill_secondary_fg = Rgb.hex(0x80F4FF),
        .lcd_bg = Rgb.hex(0x070410),
        .lcd_grid = Rgb.hex(0x1E1138),
        .lcd_fg = Rgb.hex(0x00F5FF),
        .lcd_fg_dim = Rgb.hex(0x18485C),
        .lcd_accent = Rgb.hex(0xFF3DA6),
        .btn_bg = Rgb.hex(0x251742),
        .btn_fg = Rgb.hex(0xE8D8FF),
        .btn_active_bg = Rgb.hex(0xFF2A85),
        .btn_active_fg = Rgb.hex(0xFFFFFF),
        .text_primary = Rgb.hex(0xE8DCFF),
        .text_muted = Rgb.hex(0x886FB3),
        .text_highlight = Rgb.hex(0x00F5FF),
        .vu_low = Rgb.hex(0x00F0FF),
        .vu_mid = Rgb.hex(0x9D4EDD),
        .vu_high = Rgb.hex(0xFF2A85),
        .vu_peak = Rgb.hex(0xFFE600),
        .vu_off = Rgb.hex(0x1C1133),
        .scope_l = Rgb.hex(0x00F5FF),
        .scope_r = Rgb.hex(0xFF2A85),
        .tracker_note = Rgb.hex(0x00F5FF),
        .tracker_inst = Rgb.hex(0xFF52B8),
        .tracker_vol = Rgb.hex(0xA6FF4D),
        .tracker_row_hi = Rgb.hex(0x241345),
        .sel_bg = Rgb.hex(0x6D1B6E),
        .sel_fg = Rgb.hex(0xFFFFFF),
        .playing_fg = Rgb.hex(0x00F5FF),
    },
    // 4: P31 Green Phosphor Oscilloscope
    .{
        .name = "P31 Phosphor Scope",
        .short_tag = "P31-CRT",
        .bg_outer = Rgb.hex(0x030905),
        .chassis_bg = Rgb.hex(0x0A1A0E),
        .chassis_alt = Rgb.hex(0x07130A),
        .bevel_hi = Rgb.hex(0x266335),
        .bevel_lo = Rgb.hex(0x020703),
        .title_bg = Rgb.hex(0x102E18),
        .title_fg = Rgb.hex(0xC8FFD6),
        .title_stripe = Rgb.hex(0x1F5E30),
        .pill_primary_bg = Rgb.hex(0x1ED760),
        .pill_primary_fg = Rgb.hex(0x031207),
        .pill_secondary_bg = Rgb.hex(0x153B20),
        .pill_secondary_fg = Rgb.hex(0x98F5B5),
        .lcd_bg = Rgb.hex(0x020A04),
        .lcd_grid = Rgb.hex(0x0B2612),
        .lcd_fg = Rgb.hex(0x38FF7A),
        .lcd_fg_dim = Rgb.hex(0x124A24),
        .lcd_accent = Rgb.hex(0xB8FFD0),
        .btn_bg = Rgb.hex(0x112B18),
        .btn_fg = Rgb.hex(0x9EFFBC),
        .btn_active_bg = Rgb.hex(0x38FF7A),
        .btn_active_fg = Rgb.hex(0x021207),
        .text_primary = Rgb.hex(0xAEFFC7),
        .text_muted = Rgb.hex(0x46855A),
        .text_highlight = Rgb.hex(0xE0FFEA),
        .vu_low = Rgb.hex(0x168A3E),
        .vu_mid = Rgb.hex(0x30E068),
        .vu_high = Rgb.hex(0x88FFAA),
        .vu_peak = Rgb.hex(0xE6FFEE),
        .vu_off = Rgb.hex(0x0B1E10),
        .scope_l = Rgb.hex(0x38FF7A),
        .scope_r = Rgb.hex(0xA8FFC4),
        .tracker_note = Rgb.hex(0xC8FFDA),
        .tracker_inst = Rgb.hex(0x4DFF88),
        .tracker_vol = Rgb.hex(0x28BD5A),
        .tracker_row_hi = Rgb.hex(0x12301B),
        .sel_bg = Rgb.hex(0x1B5E30),
        .sel_fg = Rgb.hex(0xE8FFF0),
        .playing_fg = Rgb.hex(0x52FF8C),
    },
};
