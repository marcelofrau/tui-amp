const std = @import("std");
const builtin = @import("builtin");
const themes = @import("themes.zig");
const Rgb = themes.Rgb;

// Windows Console API declarations
const BOOL = i32;
const DWORD = u32;
const WORD = u16;
const WCHAR = u16;
const SHORT = i16;
const UINT = u32;
const HANDLE = ?*anyopaque;
const LPVOID = ?*anyopaque;
const LPCVOID = ?*const anyopaque;

const STD_INPUT_HANDLE: DWORD = @bitCast(@as(i32, -10));
const STD_OUTPUT_HANDLE: DWORD = @bitCast(@as(i32, -11));

const ENABLE_PROCESSED_INPUT: DWORD = 0x0001;
const ENABLE_LINE_INPUT: DWORD = 0x0002;
const ENABLE_ECHO_INPUT: DWORD = 0x0004;
const ENABLE_WINDOW_INPUT: DWORD = 0x0008;
const ENABLE_MOUSE_INPUT: DWORD = 0x0010;
const ENABLE_QUICK_EDIT_MODE: DWORD = 0x0040;
const ENABLE_EXTENDED_FLAGS: DWORD = 0x0080;

const ENABLE_PROCESSED_OUTPUT: DWORD = 0x0001;
const ENABLE_VIRTUAL_TERMINAL_PROCESSING: DWORD = 0x0004;
const DISABLE_NEWLINE_AUTO_WRAP: DWORD = 0x0008;

const KEY_EVENT_TYPE: WORD = 0x0001;
const MOUSE_EVENT_TYPE: WORD = 0x0002;
const WINDOW_BUFFER_SIZE_EVENT_TYPE: WORD = 0x0004;

const MOUSE_MOVED: DWORD = 0x0001;
const DOUBLE_CLICK: DWORD = 0x0002;
const MOUSE_WHEELED: DWORD = 0x0004;

const COORD = extern struct {
    X: SHORT,
    Y: SHORT,
};

const SMALL_RECT = extern struct {
    Left: SHORT,
    Top: SHORT,
    Right: SHORT,
    Bottom: SHORT,
};

const CONSOLE_SCREEN_BUFFER_INFO = extern struct {
    dwSize: COORD,
    dwCursorPosition: COORD,
    wAttributes: WORD,
    srWindow: SMALL_RECT,
    dwMaximumWindowSize: COORD,
};

const KEY_EVENT_RECORD = extern struct {
    bKeyDown: BOOL,
    wRepeatCount: WORD,
    wVirtualKeyCode: WORD,
    wVirtualScanCode: WORD,
    uChar: extern union {
        UnicodeChar: WCHAR,
        AsciiChar: u8,
    },
    dwControlKeyState: DWORD,
};

const MOUSE_EVENT_RECORD = extern struct {
    dwMousePosition: COORD,
    dwButtonState: DWORD,
    dwControlKeyState: DWORD,
    dwEventFlags: DWORD,
};

const WINDOW_BUFFER_SIZE_RECORD = extern struct {
    dwSize: COORD,
};

const MENU_EVENT_RECORD = extern struct {
    dwCommandId: UINT,
};

const FOCUS_EVENT_RECORD = extern struct {
    bSetFocus: BOOL,
};

const INPUT_RECORD = extern struct {
    EventType: WORD,
    Event: extern union {
        KeyEvent: KEY_EVENT_RECORD,
        MouseEvent: MOUSE_EVENT_RECORD,
        WindowBufferSizeEvent: WINDOW_BUFFER_SIZE_RECORD,
        MenuEvent: MENU_EVENT_RECORD,
        FocusEvent: FOCUS_EVENT_RECORD,
    },
};

extern "kernel32" fn GetStdHandle(nStdHandle: DWORD) callconv(.winapi) HANDLE;
extern "kernel32" fn GetConsoleMode(hConsoleHandle: HANDLE, lpMode: *DWORD) callconv(.winapi) BOOL;
extern "kernel32" fn SetConsoleMode(hConsoleHandle: HANDLE, dwMode: DWORD) callconv(.winapi) BOOL;
extern "kernel32" fn GetConsoleScreenBufferInfo(hConsoleOutput: HANDLE, lpConsoleScreenBufferInfo: *CONSOLE_SCREEN_BUFFER_INFO) callconv(.winapi) BOOL;
extern "kernel32" fn SetConsoleOutputCP(wCodePageID: UINT) callconv(.winapi) BOOL;
extern "kernel32" fn SetConsoleCP(wCodePageID: UINT) callconv(.winapi) BOOL;
extern "kernel32" fn GetNumberOfConsoleInputEvents(hConsoleInput: HANDLE, lpcNumberOfEvents: *DWORD) callconv(.winapi) BOOL;
extern "kernel32" fn ReadConsoleInputW(hConsoleInput: HANDLE, lpBuffer: [*]INPUT_RECORD, nLength: DWORD, lpNumberOfEventsRead: *DWORD) callconv(.winapi) BOOL;
extern "kernel32" fn WriteFile(hFile: HANDLE, lpBuffer: LPCVOID, nNumberOfBytesToWrite: DWORD, lpNumberOfBytesWritten: ?*DWORD, lpOverlapped: LPVOID) callconv(.winapi) BOOL;
pub extern "kernel32" fn Sleep(dwMilliseconds: DWORD) callconv(.winapi) void;

pub const KeyCode = enum {
    char,
    enter,
    escape,
    backspace,
    tab,
    up,
    down,
    left,
    right,
    home,
    end,
    page_up,
    page_down,
    delete,
    f1,
    f2,
    f3,
    f4,
    f5,
    unknown,
};

pub const KeyEvent = struct {
    code: KeyCode,
    ch: u21 = 0,
    ctrl: bool = false,
    alt: bool = false,
    shift: bool = false,
};

pub const MouseKind = enum {
    left_down,
    left_drag,
    left_up,
    right_down,
    double_click,
    wheel_up,
    wheel_down,
    move,
};

pub const MouseEvent = struct {
    kind: MouseKind,
    x: u16,
    y: u16,
};

pub const InputEvent = union(enum) {
    none,
    key: KeyEvent,
    mouse: MouseEvent,
    resize: struct { w: u16, h: u16 },
};

pub const Cell = struct {
    cp: u21 = ' ',
    fg: Rgb = .{ .r = 220, .g = 220, .b = 220 },
    bg: Rgb = .{ .r = 0, .g = 0, .b = 0 },
    bold: bool = false,
    dim: bool = false,

    pub fn eql(a: Cell, b: Cell) bool {
        return a.cp == b.cp and a.fg.eql(b.fg) and a.bg.eql(b.bg) and a.bold == b.bold and a.dim == b.dim;
    }
};

// Powerline & Nerd Font glyph constants (single-cell glyphs)
pub const GLYPH_PL_RIGHT: u21 = 0xE0B0; // 
pub const GLYPH_PL_LEFT: u21 = 0xE0B2; // 
pub const GLYPH_PL_THIN_R: u21 = 0xE0B1; // 
pub const GLYPH_PL_THIN_L: u21 = 0xE0B3; // 
pub const GLYPH_ROUND_R: u21 = 0xE0B4; // 
pub const GLYPH_ROUND_L: u21 = 0xE0B6; // 
pub const GLYPH_SLANT_L: u21 = 0xE0BA; // 
pub const GLYPH_SLANT_R: u21 = 0xE0BC; // 
pub const GLYPH_MUSIC: u21 = 0xF0388; // 󰎈 (fallback friendly if NF v3)
pub const GLYPH_PLAY: u21 = 0x25B6; // ▶
pub const GLYPH_PAUSE: u21 = 0x23F8; // ⏸ (wait: 23F8 can be wide on some terminals, let's use crisp ASCII/NF or 2-bar)
pub const GLYPH_STOP: u21 = 0x25A0; // ■
pub const GLYPH_PREV: u21 = 0xF04AE; // 󰒮
pub const GLYPH_NEXT: u21 = 0xF04AD; // 󰒭
pub const GLYPH_EJECT: u21 = 0xF01E6; // 󰇦
pub const GLYPH_VOL: u21 = 0xF057E; // 󰕾
pub const GLYPH_MUTE: u21 = 0xF0581; // 󰖁
pub const GLYPH_SHUFFLE: u21 = 0xF049D; // 󰒝
pub const GLYPH_REPEAT: u21 = 0xF0456; // 󰑖
pub const GLYPH_FOLDER: u21 = 0xF07B; // 
pub const GLYPH_DRIVE: u21 = 0xF02CA; // 󰋊
pub const GLYPH_FILE_AUDIO: u21 = 0xF001; // 
pub const GLYPH_EQ: u21 = 0xF0E6E; // 󰹮
pub const GLYPH_WAVE: u21 = 0xF147A; // 󱑺
pub const GLYPH_DISC: u21 = 0xF05EE; // 󰗮

// 1/8th horizontal & vertical smooth bars
pub const HBARS = [_]u21{ ' ', 0x258F, 0x258E, 0x258D, 0x258C, 0x258B, 0x258A, 0x2589, 0x2588 }; // ▏▎▍▌▋▊▉█
pub const VBARS = [_]u21{ ' ', 0x2581, 0x2582, 0x2583, 0x2584, 0x2585, 0x2586, 0x2587, 0x2588 }; // ▁▂▃▄▅▆▇█

pub const Terminal = struct {
    allocator: std.mem.Allocator,
    stdin_handle: HANDLE,
    stdout_handle: HANDLE,
    orig_in_mode: DWORD = 0,
    orig_out_mode: DWORD = 0,
    is_tty: bool = false,
    left_mouse_down: bool = false,

    width: u16 = 80,
    height: u16 = 24,
    front: []Cell = &.{},
    back: []Cell = &.{},
    out_buf: std.ArrayList(u8) = .empty,
    force_full_redraw: bool = true,

    pub fn init(allocator: std.mem.Allocator) !Terminal {
        const stdin_h = GetStdHandle(STD_INPUT_HANDLE);
        const stdout_h = GetStdHandle(STD_OUTPUT_HANDLE);

        var t = Terminal{
            .allocator = allocator,
            .stdin_handle = stdin_h,
            .stdout_handle = stdout_h,
        };

        _ = SetConsoleOutputCP(65001);
        _ = SetConsoleCP(65001);

        var in_mode: DWORD = 0;
        var out_mode: DWORD = 0;
        const got_in = GetConsoleMode(stdin_h, &in_mode) != 0;
        const got_out = GetConsoleMode(stdout_h, &out_mode) != 0;
        t.orig_in_mode = in_mode;
        t.orig_out_mode = out_mode;
        t.is_tty = got_in and got_out;

        if (t.is_tty) {
            const new_in = (in_mode & ~(ENABLE_ECHO_INPUT | ENABLE_LINE_INPUT | ENABLE_PROCESSED_INPUT | ENABLE_QUICK_EDIT_MODE)) |
                ENABLE_WINDOW_INPUT | ENABLE_MOUSE_INPUT | ENABLE_EXTENDED_FLAGS;
            _ = SetConsoleMode(stdin_h, new_in);

            const new_out = out_mode | ENABLE_PROCESSED_OUTPUT | ENABLE_VIRTUAL_TERMINAL_PROCESSING | DISABLE_NEWLINE_AUTO_WRAP;
            _ = SetConsoleMode(stdout_h, new_out);
        }

        const sz = t.querySize();
        try t.resizeBuffers(sz.w, sz.h);

        if (t.is_tty) {
            // Alternate screen + hide cursor + clear
            t.writeRaw("\x1b[?1049h\x1b[?25l\x1b[2J\x1b[H");
        }

        return t;
    }

    pub fn deinit(self: *Terminal) void {
        if (self.is_tty) {
            self.writeRaw("\x1b[0m\x1b[?25h\x1b[?1049l");
            _ = SetConsoleMode(self.stdin_handle, self.orig_in_mode);
            _ = SetConsoleMode(self.stdout_handle, self.orig_out_mode);
        }
        if (self.front.len > 0) self.allocator.free(self.front);
        if (self.back.len > 0) self.allocator.free(self.back);
        self.out_buf.deinit(self.allocator);
    }

    pub fn querySize(self: *Terminal) struct { w: u16, h: u16 } {
        var csbi: CONSOLE_SCREEN_BUFFER_INFO = undefined;
        if (GetConsoleScreenBufferInfo(self.stdout_handle, &csbi) != 0) {
            const w_i = @as(i32, csbi.srWindow.Right) - @as(i32, csbi.srWindow.Left) + 1;
            const h_i = @as(i32, csbi.srWindow.Bottom) - @as(i32, csbi.srWindow.Top) + 1;
            const w: u16 = @intCast(std.math.clamp(w_i, 40, 320));
            const h: u16 = @intCast(std.math.clamp(h_i, 16, 120));
            return .{ .w = w, .h = h };
        }
        return .{ .w = 120, .h = 36 };
    }

    pub fn resizeBuffers(self: *Terminal, w: u16, h: u16) !void {
        if (self.front.len > 0) self.allocator.free(self.front);
        if (self.back.len > 0) self.allocator.free(self.back);
        const total = @as(usize, w) * @as(usize, h);
        self.front = try self.allocator.alloc(Cell, total);
        self.back = try self.allocator.alloc(Cell, total);
        @memset(self.front, Cell{ .cp = 0 }); // Force diff on first flush
        @memset(self.back, Cell{});
        self.width = w;
        self.height = h;
        self.force_full_redraw = true;
    }

    pub fn checkResize(self: *Terminal) !bool {
        const sz = self.querySize();
        if (sz.w != self.width or sz.h != self.height) {
            try self.resizeBuffers(sz.w, sz.h);
            return true;
        }
        return false;
    }

    pub fn pollEvent(self: *Terminal) InputEvent {
        if (!self.is_tty) return .none;
        var count: DWORD = 0;
        if (GetNumberOfConsoleInputEvents(self.stdin_handle, &count) == 0 or count == 0) {
            return .none;
        }

        var rec: [1]INPUT_RECORD = undefined;
        var read_n: DWORD = 0;
        while (count > 0) {
            if (ReadConsoleInputW(self.stdin_handle, &rec, 1, &read_n) == 0 or read_n == 0) {
                return .none;
            }
            count -= 1;

            switch (rec[0].EventType) {
                KEY_EVENT_TYPE => {
                    const ke = rec[0].Event.KeyEvent;
                    if (ke.bKeyDown == 0) continue;
                    const ctrl = (ke.dwControlKeyState & (0x0004 | 0x0008)) != 0;
                    const alt = (ke.dwControlKeyState & (0x0001 | 0x0002)) != 0;
                    const shift = (ke.dwControlKeyState & 0x0010) != 0;
                    const code: KeyCode = switch (ke.wVirtualKeyCode) {
                        0x0D => .enter,
                        0x1B => .escape,
                        0x08 => .backspace,
                        0x09 => .tab,
                        0x26 => .up,
                        0x28 => .down,
                        0x25 => .left,
                        0x27 => .right,
                        0x24 => .home,
                        0x23 => .end,
                        0x21 => .page_up,
                        0x22 => .page_down,
                        0x2E => .delete,
                        0x70 => .f1,
                        0x71 => .f2,
                        0x72 => .f3,
                        0x73 => .f4,
                        0x74 => .f5,
                        else => if (ke.uChar.UnicodeChar != 0) .char else .unknown,
                    };
                    if (code == .unknown) continue;
                    return .{ .key = .{
                        .code = code,
                        .ch = @as(u21, ke.uChar.UnicodeChar),
                        .ctrl = ctrl,
                        .alt = alt,
                        .shift = shift,
                    } };
                },
                MOUSE_EVENT_TYPE => {
                    const me = rec[0].Event.MouseEvent;
                    const mx: u16 = if (me.dwMousePosition.X >= 0) @intCast(me.dwMousePosition.X) else 0;
                    const my: u16 = if (me.dwMousePosition.Y >= 0) @intCast(me.dwMousePosition.Y) else 0;

                    if ((me.dwEventFlags & MOUSE_WHEELED) != 0) {
                        const delta: i16 = @bitCast(@as(u16, @truncate(me.dwButtonState >> 16)));
                        return .{ .mouse = .{
                            .kind = if (delta > 0) .wheel_up else .wheel_down,
                            .x = mx,
                            .y = my,
                        } };
                    }
                    if ((me.dwEventFlags & DOUBLE_CLICK) != 0 and (me.dwButtonState & 0x01) != 0) {
                        self.left_mouse_down = true;
                        return .{ .mouse = .{ .kind = .double_click, .x = mx, .y = my } };
                    }
                    const left_now = (me.dwButtonState & 0x01) != 0;
                    const right_now = (me.dwButtonState & 0x02) != 0;
                    if (right_now and (me.dwEventFlags & MOUSE_MOVED) == 0) {
                        return .{ .mouse = .{ .kind = .right_down, .x = mx, .y = my } };
                    }
                    if (left_now and !self.left_mouse_down) {
                        self.left_mouse_down = true;
                        return .{ .mouse = .{ .kind = .left_down, .x = mx, .y = my } };
                    } else if (left_now and self.left_mouse_down and (me.dwEventFlags & MOUSE_MOVED) != 0) {
                        return .{ .mouse = .{ .kind = .left_drag, .x = mx, .y = my } };
                    } else if (!left_now and self.left_mouse_down) {
                        self.left_mouse_down = false;
                        return .{ .mouse = .{ .kind = .left_up, .x = mx, .y = my } };
                    }
                    continue;
                },
                WINDOW_BUFFER_SIZE_EVENT_TYPE => {
                    const sz = self.querySize();
                    return .{ .resize = .{ .w = sz.w, .h = sz.h } };
                },
                else => continue,
            }
        }
        return .none;
    }

    pub fn writeRaw(self: *Terminal, bytes: []const u8) void {
        if (bytes.len == 0) return;
        var written: DWORD = 0;
        var offset: usize = 0;
        while (offset < bytes.len) {
            const chunk = @min(bytes.len - offset, 65536);
            if (WriteFile(self.stdout_handle, bytes.ptr + offset, @intCast(chunk), &written, null) == 0) break;
            if (written == 0) break;
            offset += written;
        }
    }

    pub fn clear(self: *Terminal, bg: Rgb) void {
        @memset(self.back, Cell{ .cp = ' ', .fg = .{ .r = 200, .g = 200, .b = 200 }, .bg = bg });
    }

    pub inline fn setCell(self: *Terminal, x: i32, y: i32, cp: u21, fg: Rgb, bg: Rgb, bold: bool) void {
        if (x < 0 or y < 0 or x >= self.width or y >= self.height) return;
        const idx = @as(usize, @intCast(y)) * @as(usize, self.width) + @as(usize, @intCast(x));
        self.back[idx] = .{ .cp = cp, .fg = fg, .bg = bg, .bold = bold };
    }

    pub inline fn setCellDim(self: *Terminal, x: i32, y: i32, cp: u21, fg: Rgb, bg: Rgb, dim: bool) void {
        if (x < 0 or y < 0 or x >= self.width or y >= self.height) return;
        const idx = @as(usize, @intCast(y)) * @as(usize, self.width) + @as(usize, @intCast(x));
        self.back[idx] = .{ .cp = cp, .fg = fg, .bg = bg, .dim = dim };
    }

    pub fn fillRect(self: *Terminal, x: i32, y: i32, w: i32, h: i32, cp: u21, fg: Rgb, bg: Rgb) void {
        if (w <= 0 or h <= 0) return;
        var row: i32 = y;
        while (row < y + h) : (row += 1) {
            var col: i32 = x;
            while (col < x + w) : (col += 1) {
                self.setCell(col, row, cp, fg, bg, false);
            }
        }
    }

    pub fn putStr(self: *Terminal, x: i32, y: i32, max_w: i32, text: []const u8, fg: Rgb, bg: Rgb, bold: bool) i32 {
        if (y < 0 or y >= self.height or max_w <= 0) return 0;
        var col: i32 = 0;
        var it = std.unicode.Utf8Iterator{ .bytes = text, .i = 0 };
        while (it.nextCodepoint()) |cp| {
            if (col >= max_w) break;
            if (cp < 0x20) continue;
            self.setCell(x + col, y, cp, fg, bg, bold);
            col += 1;
        }
        return col;
    }

    /// Winamp 3D beveled chassis panel (bright top-left, dark bottom-right)
    pub fn drawBevelBox(self: *Terminal, x: i32, y: i32, w: i32, h: i32, fill_bg: Rgb, hi: Rgb, lo: Rgb) void {
        if (w < 2 or h < 2) return;
        self.fillRect(x, y, w, h, ' ', hi, fill_bg);
        // Top border
        self.setCell(x, y, 0x250C, hi, fill_bg, false); // ┌
        var col: i32 = x + 1;
        while (col < x + w - 1) : (col += 1) {
            self.setCell(col, y, 0x2500, hi, fill_bg, false); // ─
            self.setCell(col, y + h - 1, 0x2500, lo, fill_bg, false); // ─
        }
        self.setCell(x + w - 1, y, 0x2510, lo, fill_bg, false); // ┐
        // Sides
        var row: i32 = y + 1;
        while (row < y + h - 1) : (row += 1) {
            self.setCell(x, row, 0x2502, hi, fill_bg, false); // │
            self.setCell(x + w - 1, row, 0x2502, lo, fill_bg, false); // │
        }
        // Bottom corners
        self.setCell(x, y + h - 1, 0x2514, hi, fill_bg, false); // └
        self.setCell(x + w - 1, y + h - 1, 0x2518, lo, fill_bg, false); // ┘
    }

    /// Sunken LCD recessed screen (dark top-left, lighter bottom-right)
    pub fn drawLcdBox(self: *Terminal, x: i32, y: i32, w: i32, h: i32, lcd_bg: Rgb, hi: Rgb, lo: Rgb) void {
        if (w < 2 or h < 2) return;
        self.fillRect(x, y, w, h, ' ', hi, lcd_bg);
        self.setCell(x, y, 0x250C, lo, lcd_bg, false);
        var col: i32 = x + 1;
        while (col < x + w - 1) : (col += 1) {
            self.setCell(col, y, 0x2500, lo, lcd_bg, false);
            self.setCell(col, y + h - 1, 0x2500, hi, lcd_bg, false);
        }
        self.setCell(x + w - 1, y, 0x2510, hi, lcd_bg, false);
        var row: i32 = y + 1;
        while (row < y + h - 1) : (row += 1) {
            self.setCell(x, row, 0x2502, lo, lcd_bg, false);
            self.setCell(x + w - 1, row, 0x2502, hi, lcd_bg, false);
        }
        self.setCell(x, y + h - 1, 0x2514, lo, lcd_bg, false);
        self.setCell(x + w - 1, y + h - 1, 0x2518, hi, lcd_bg, false);
    }

    /// Powerline chevron badge:  text 
    pub fn drawPowerlinePill(self: *Terminal, x: i32, y: i32, text: []const u8, fg: Rgb, bg: Rgb, outer_bg: Rgb, bold: bool) i32 {
        var cx = x;
        self.setCell(cx, y, GLYPH_PL_LEFT, bg, outer_bg, false);
        cx += 1;
        self.setCell(cx, y, ' ', fg, bg, bold);
        cx += 1;
        cx += self.putStr(cx, y, 64, text, fg, bg, bold);
        self.setCell(cx, y, ' ', fg, bg, bold);
        cx += 1;
        self.setCell(cx, y, GLYPH_PL_RIGHT, bg, outer_bg, false);
        cx += 1;
        return cx - x;
    }

    /// Powerline rounded-cap pill chip: text
    pub fn drawRoundedChip(self: *Terminal, x: i32, y: i32, text: []const u8, fg: Rgb, bg: Rgb, outer_bg: Rgb, bold: bool) i32 {
        var cx = x;
        self.setCell(cx, y, GLYPH_ROUND_L, bg, outer_bg, false);
        cx += 1;
        cx += self.putStr(cx, y, 64, text, fg, bg, bold);
        self.setCell(cx, y, GLYPH_ROUND_R, bg, outer_bg, false);
        cx += 1;
        return cx - x;
    }

    /// Smooth 1/8th-block horizontal gradient meter with optional floating peak LED
    pub fn drawSmoothHBar(
        self: *Terminal,
        x: i32,
        y: i32,
        width: i32,
        level: f32,
        peak: f32,
        theme: *const themes.Theme,
        bg: Rgb,
    ) void {
        if (width <= 0) return;
        const clamped = std.math.clamp(level, 0.0, 1.0);
        const total_eighths: i32 = @intFromFloat(clamped * @as(f32, @floatFromInt(width * 8)));
        const peak_col: i32 = if (peak > 0.01)
            @min(width - 1, @as(i32, @intFromFloat(std.math.clamp(peak, 0.0, 1.0) * @as(f32, @floatFromInt(width - 1)))))
        else
            -1;

        var i: i32 = 0;
        while (i < width) : (i += 1) {
            const norm = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(@max(1, width - 1)));
            const col_color = theme.vuColor(norm);
            const cell_eighths = std.math.clamp(total_eighths - i * 8, 0, 8);
            if (i == peak_col) {
                self.setCell(x + i, y, 0x2503, theme.vu_peak, bg, true); // ┃ glowing peak needle
            } else if (cell_eighths > 0) {
                self.setCell(x + i, y, HBARS[@intCast(cell_eighths)], col_color, bg, false);
            } else {
                self.setCell(x + i, y, 0x2591, theme.vu_off, bg, false); // ░ dim LED segment
            }
        }
    }

    /// 3-row retro Winamp LCD block digits (each digit is 3 cols wide)
    pub fn drawBigDigit(self: *Terminal, x: i32, y: i32, ch: u8, fg: Rgb, dim_fg: Rgb, bg: Rgb) void {
        const glyphs = switch (ch) {
            '0' => [3][3]u21{
                .{ 0x2588, 0x2580, 0x2588 }, // █▀█
                .{ 0x2588, ' ', 0x2588 }, // █ █
                .{ 0x2588, 0x2584, 0x2588 }, // █▄█
            },
            '1' => [3][3]u21{
                .{ ' ', 0x2580, 0x2588 }, //  ▀█
                .{ ' ', ' ', 0x2588 }, //   █
                .{ ' ', ' ', 0x2588 }, //   █
            },
            '2' => [3][3]u21{
                .{ 0x2580, 0x2580, 0x2588 }, // ▀▀█
                .{ 0x2588, 0x2580, 0x2580 }, // █▀▀
                .{ 0x2588, 0x2584, 0x2584 }, // █▄▄
            },
            '3' => [3][3]u21{
                .{ 0x2580, 0x2580, 0x2588 }, // ▀▀█
                .{ ' ', 0x2580, 0x2588 }, //  ▀█
                .{ 0x2584, 0x2584, 0x2588 }, // ▄▄█
            },
            '4' => [3][3]u21{
                .{ 0x2588, ' ', 0x2588 }, // █ █
                .{ 0x2580, 0x2580, 0x2588 }, // ▀▀█
                .{ ' ', ' ', 0x2588 }, //   █
            },
            '5' => [3][3]u21{
                .{ 0x2588, 0x2580, 0x2580 }, // █▀▀
                .{ 0x2580, 0x2580, 0x2588 }, // ▀▀█
                .{ 0x2584, 0x2584, 0x2588 }, // ▄▄█
            },
            '6' => [3][3]u21{
                .{ 0x2588, 0x2580, 0x2580 }, // █▀▀
                .{ 0x2588, 0x2580, 0x2588 }, // █▀█
                .{ 0x2588, 0x2584, 0x2588 }, // █▄█
            },
            '7' => [3][3]u21{
                .{ 0x2580, 0x2580, 0x2588 }, // ▀▀█
                .{ ' ', ' ', 0x2588 }, //   █
                .{ ' ', ' ', 0x2588 }, //   █
            },
            '8' => [3][3]u21{
                .{ 0x2588, 0x2580, 0x2588 }, // █▀█
                .{ 0x2588, 0x2580, 0x2588 }, // █▀█
                .{ 0x2588, 0x2584, 0x2588 }, // █▄█
            },
            '9' => [3][3]u21{
                .{ 0x2588, 0x2580, 0x2588 }, // █▀█
                .{ 0x2580, 0x2580, 0x2588 }, // ▀▀█
                .{ 0x2584, 0x2584, 0x2588 }, // ▄▄█
            },
            '-' => [3][3]u21{
                .{ ' ', ' ', ' ' },
                .{ 0x2584, 0x2584, ' ' },
                .{ ' ', ' ', ' ' },
            },
            else => [3][3]u21{
                .{ 0x2588, 0x2580, 0x2588 },
                .{ 0x2588, ' ', 0x2588 },
                .{ 0x2588, 0x2584, 0x2588 },
            },
        };
        const use_fg = if (ch == ' ') dim_fg else fg;
        for (0..3) |r| {
            for (0..3) |c| {
                const g = glyphs[r][c];
                if (g == ' ') {
                    self.setCell(x + @as(i32, @intCast(c)), y + @as(i32, @intCast(r)), ' ', dim_fg, bg, false);
                } else {
                    self.setCell(x + @as(i32, @intCast(c)), y + @as(i32, @intCast(r)), g, use_fg, bg, true);
                }
            }
        }
    }

    pub fn flush(self: *Terminal) !void {
        if (!self.is_tty) return;
        self.out_buf.clearRetainingCapacity();
        const a = self.allocator;

        // Begin Synchronized Output (prevents tearing/flicker on Windows Terminal, WezTerm, Alacritty, Kitty)
        try self.out_buf.appendSlice(a, "\x1b[?2026h");

        var last_fg: ?Rgb = null;
        var last_bg: ?Rgb = null;
        var last_bold: ?bool = null;
        var last_dim: ?bool = null;
        var cur_x: i32 = -1;
        var cur_y: i32 = -1;

        var utf8_tmp: [4]u8 = undefined;
        var num_tmp: [48]u8 = undefined;

        var y: u16 = 0;
        while (y < self.height) : (y += 1) {
            var x: u16 = 0;
            while (x < self.width) : (x += 1) {
                const idx = @as(usize, y) * @as(usize, self.width) + @as(usize, x);
                const cell = self.back[idx];
                if (!self.force_full_redraw and cell.eql(self.front[idx])) continue;
                self.front[idx] = cell;

                if (cur_y != y or cur_x != x) {
                    const mv = std.fmt.bufPrint(&num_tmp, "\x1b[{d};{d}H", .{ y + 1, x + 1 }) catch unreachable;
                    try self.out_buf.appendSlice(a, mv);
                    cur_x = x;
                    cur_y = y;
                }

                const need_attr = (last_bold == null or last_bold.? != cell.bold or last_dim == null or last_dim.? != cell.dim);
                if (need_attr) {
                    try self.out_buf.appendSlice(a, "\x1b[0");
                    if (cell.bold) try self.out_buf.appendSlice(a, ";1");
                    if (cell.dim) try self.out_buf.appendSlice(a, ";2");
                    try self.out_buf.appendSlice(a, "m");
                    last_bold = cell.bold;
                    last_dim = cell.dim;
                    last_fg = null;
                    last_bg = null;
                }

                if (last_fg == null or !last_fg.?.eql(cell.fg)) {
                    const s = std.fmt.bufPrint(&num_tmp, "\x1b[38;2;{d};{d};{d}m", .{ cell.fg.r, cell.fg.g, cell.fg.b }) catch unreachable;
                    try self.out_buf.appendSlice(a, s);
                    last_fg = cell.fg;
                }
                if (last_bg == null or !last_bg.?.eql(cell.bg)) {
                    const s = std.fmt.bufPrint(&num_tmp, "\x1b[48;2;{d};{d};{d}m", .{ cell.bg.r, cell.bg.g, cell.bg.b }) catch unreachable;
                    try self.out_buf.appendSlice(a, s);
                    last_bg = cell.bg;
                }

                const cp: u21 = if (cell.cp == 0) ' ' else cell.cp;
                const ulen = std.unicode.utf8Encode(cp, &utf8_tmp) catch 1;
                try self.out_buf.appendSlice(a, utf8_tmp[0..ulen]);
                cur_x += 1;
            }
        }

        try self.out_buf.appendSlice(a, "\x1b[?2026l");
        self.force_full_redraw = false;
        self.writeRaw(self.out_buf.items);
    }
};

/// 2x4 sub-pixel Unicode Braille Canvas for high-res scopes, EQ curves, and Lissajous vectorscopes
pub const BrailleCanvas = struct {
    pub const max_cells = 220 * 40;
    cell_w: usize,
    cell_h: usize,
    bits: [max_cells]u8 = @splat(0),
    colors: [max_cells]Rgb = @splat(.{ .r = 0, .g = 255, .b = 128 }),

    pub fn init(cell_w: usize, cell_h: usize) BrailleCanvas {
        const w: usize = @min(cell_w, 220);
        const h: usize = @min(cell_h, 40);
        var c = BrailleCanvas{ .cell_w = w, .cell_h = h };
        const n = @min(w * h, max_cells);
        @memset(c.bits[0..n], 0);
        return c;
    }

    pub fn pixW(self: *const BrailleCanvas) i32 {
        return @intCast(self.cell_w * 2);
    }

    pub fn pixH(self: *const BrailleCanvas) i32 {
        return @intCast(self.cell_h * 4);
    }

    pub fn setPixel(self: *BrailleCanvas, px: i32, py: i32, color: Rgb) void {
        if (px < 0 or py < 0) return;
        const cx: usize = @intCast(@divTrunc(px, 2));
        const cy: usize = @intCast(@divTrunc(py, 4));
        if (cx >= self.cell_w or cy >= self.cell_h) return;
        const idx = cy * self.cell_w + cx;
        if (idx >= max_cells) return;
        const sx: u2 = @intCast(@mod(px, 2));
        const sy: u3 = @intCast(@mod(py, 4));
        const bit: u8 = switch (sx) {
            0 => switch (sy) {
                0 => 0x01,
                1 => 0x02,
                2 => 0x04,
                3 => 0x40,
                else => 0,
            },
            1 => switch (sy) {
                0 => 0x08,
                1 => 0x10,
                2 => 0x20,
                3 => 0x80,
                else => 0,
            },
            else => 0,
        };
        self.bits[idx] |= bit;
        self.colors[idx] = color;
    }

    pub fn drawLine(self: *BrailleCanvas, x0_in: i32, y0_in: i32, x1_in: i32, y1_in: i32, color: Rgb) void {
        var x0 = x0_in;
        var y0 = y0_in;
        const dx: i32 = @intCast(@abs(x1_in - x0));
        const sx: i32 = if (x0 < x1_in) 1 else -1;
        const dy: i32 = -@as(i32, @intCast(@abs(y1_in - y0)));
        const sy: i32 = if (y0 < y1_in) 1 else -1;
        var err = dx + dy;
        var guard: i32 = 0;
        while (guard < 2000) : (guard += 1) {
            self.setPixel(x0, y0, color);
            if (x0 == x1_in and y0 == y1_in) break;
            const e2 = 2 * err;
            if (e2 >= dy) {
                err += dy;
                x0 += sx;
            }
            if (e2 <= dx) {
                err += dx;
                y0 += sy;
            }
        }
    }

    pub fn blit(self: *const BrailleCanvas, term: *Terminal, ox: i32, oy: i32, bg: Rgb, grid_color: ?Rgb) void {
        for (0..self.cell_h) |cy| {
            for (0..self.cell_w) |cx| {
                const idx = cy * self.cell_w + cx;
                if (idx >= max_cells) continue;
                const b = self.bits[idx];
                if (b != 0) {
                    term.setCell(ox + @as(i32, @intCast(cx)), oy + @as(i32, @intCast(cy)), 0x2800 + @as(u21, b), self.colors[idx], bg, false);
                } else if (grid_color) |gc| {
                    if (cy == self.cell_h / 2 and (cx % 2 == 0)) {
                        term.setCell(ox + @as(i32, @intCast(cx)), oy + @as(i32, @intCast(cy)), 0x00B7, gc, bg, false); // · subtle CRT reticle
                    }
                }
            }
        }
    }
};
