"""
TUI-AMP Classic Winamp 2.x Skin (.wsz) Generator
Crafted in the exact brushed-gunmetal, phosphor-emerald, electric-cyan & amber
hardware-rack style of TUI-AMP's social-preview.png.

Generates 100% spec-compliant Winamp 2.x / WACUP / Webamp / Audacious bitmaps,
viscolor.txt, pledit.txt, TUI-AMP.wsz archive, and a full assembled preview.png.
"""

import math
import os
import zipfile
from PIL import Image, ImageDraw

OUT_DIR = os.path.dirname(os.path.abspath(__file__))
BMP_DIR = os.path.join(OUT_DIR, "src_bmps")
WSZ_PATH = os.path.join(OUT_DIR, "TUI-AMP.wsz")
PREVIEW_PATH = os.path.join(OUT_DIR, "preview.png")

# ===================== PALETTE (from social-preview.png) =====================
BG_OUTER = (13, 19, 26)
STEEL_TOP = (64, 77, 88)
STEEL_MID = (45, 55, 64)
STEEL_BOT = (32, 40, 47)
STEEL_DARK = (22, 28, 34)
BEVEL_HI = (98, 117, 132)
BEVEL_HI2 = (76, 92, 106)
BEVEL_LO = (16, 21, 27)
BEVEL_LO2 = (26, 33, 40)

LCD_BG = (8, 16, 20)
LCD_GRID = (16, 31, 38)
LCD_BORDER_LO = (10, 15, 19)
LCD_BORDER_HI = (68, 84, 96)

EMERALD = (46, 255, 122)
EMERALD_BRIGHT = (145, 255, 185)
EMERALD_DIM = (18, 56, 38)
EMERALD_MID = (26, 175, 88)

CYAN = (56, 232, 255)
CYAN_BRIGHT = (165, 248, 255)
CYAN_DIM = (20, 74, 90)

AMBER = (255, 186, 36)
ORANGE = (255, 128, 24)
CRIMSON = (255, 48, 68)
WHITE_GLOW = (236, 250, 255)
TEXT_MUTED = (128, 148, 162)

# ===================== PIXEL FONT TABLES =====================
# Crisp 3x5 micro uppercase font (for tiny hardware labels like kbps, kHz, 60, 1K, EQ, PL)
FONT_3X5 = {
    '0': ["111", "101", "101", "101", "111"],
    '1': ["010", "110", "010", "010", "111"],
    '2': ["111", "001", "111", "100", "111"],
    '3': ["111", "001", "111", "001", "111"],
    '4': ["101", "101", "111", "001", "001"],
    '5': ["111", "100", "111", "001", "111"],
    '6': ["111", "100", "111", "101", "111"],
    '7': ["111", "001", "010", "010", "010"],
    '8': ["111", "101", "111", "101", "111"],
    '9': ["111", "101", "111", "001", "111"],
    'A': ["010", "101", "111", "101", "101"],
    'B': ["110", "101", "110", "101", "110"],
    'C': ["111", "100", "100", "100", "111"],
    'D': ["110", "101", "101", "101", "110"],
    'E': ["111", "100", "110", "100", "111"],
    'F': ["111", "100", "110", "100", "100"],
    'G': ["111", "100", "101", "101", "111"],
    'H': ["101", "101", "111", "101", "101"],
    'I': ["111", "010", "010", "010", "111"],
    'J': ["001", "001", "001", "101", "111"],
    'K': ["101", "101", "110", "101", "101"],
    'L': ["100", "100", "100", "100", "111"],
    'M': ["101", "111", "111", "101", "101"],
    'N': ["111", "101", "101", "101", "101"],
    'O': ["111", "101", "101", "101", "111"],
    'P': ["111", "101", "111", "100", "100"],
    'Q': ["111", "101", "101", "111", "001"],
    'R': ["110", "101", "110", "101", "101"],
    'S': ["111", "100", "111", "001", "111"],
    'T': ["111", "010", "010", "010", "010"],
    'U': ["101", "101", "101", "101", "111"],
    'V': ["101", "101", "101", "101", "010"],
    'W': ["101", "101", "111", "111", "101"],
    'X': ["101", "101", "010", "101", "101"],
    'Y': ["101", "101", "010", "010", "010"],
    'Z': ["111", "001", "010", "100", "111"],
    '-': ["000", "000", "111", "000", "000"],
    '+': ["000", "010", "111", "010", "000"],
    '.': ["000", "000", "000", "000", "010"],
    ':': ["000", "010", "000", "010", "000"],
    '/': ["001", "001", "010", "100", "100"],
    ' ': ["000", "000", "000", "000", "000"],
}

# Crisp 4x5 pixel font for text.bmp (fits inside 5x6 cells with 1px spacing)
FONT_4X5 = {
    'A': ["0110", "1001", "1111", "1001", "1001"],
    'B': ["1110", "1001", "1110", "1001", "1110"],
    'C': ["0111", "1000", "1000", "1000", "0111"],
    'D': ["1110", "1001", "1001", "1001", "1110"],
    'E': ["1111", "1000", "1110", "1000", "1111"],
    'F': ["1111", "1000", "1110", "1000", "1000"],
    'G': ["0111", "1000", "1011", "1001", "0111"],
    'H': ["1001", "1001", "1111", "1001", "1001"],
    'I': ["1110", "0100", "0100", "0100", "1110"],
    'J': ["0011", "0001", "0001", "1001", "0110"],
    'K': ["1001", "1010", "1100", "1010", "1001"],
    'L': ["1000", "1000", "1000", "1000", "1111"],
    'M': ["1001", "1111", "1111", "1001", "1001"],
    'N': ["1001", "1101", "1011", "1001", "1001"],
    'O': ["0110", "1001", "1001", "1001", "0110"],
    'P': ["1110", "1001", "1110", "1000", "1000"],
    'Q': ["0110", "1001", "1001", "1011", "0111"],
    'R': ["1110", "1001", "1110", "1010", "1001"],
    'S': ["0111", "1000", "0110", "0001", "1110"],
    'T': ["1111", "0100", "0100", "0100", "0100"],
    'U': ["1001", "1001", "1001", "1001", "0110"],
    'V': ["1001", "1001", "1001", "0110", "0110"],
    'W': ["1001", "1001", "1111", "1111", "1001"],
    'X': ["1001", "0110", "0110", "0110", "1001"],
    'Y': ["1001", "1001", "0110", "0100", "0100"],
    'Z': ["1111", "0010", "0100", "1000", "1111"],
    '0': ["0110", "1011", "1101", "1001", "0110"],
    '1': ["0100", "1100", "0100", "0100", "1110"],
    '2': ["1110", "0001", "0110", "1000", "1111"],
    '3': ["1110", "0001", "0110", "0001", "1110"],
    '4': ["1001", "1001", "1111", "0001", "0001"],
    '5': ["1111", "1000", "1110", "0001", "1110"],
    '6': ["0111", "1000", "1110", "1001", "0110"],
    '7': ["1111", "0001", "0010", "0100", "0100"],
    '8': ["0110", "1001", "0110", "1001", "0110"],
    '9': ["0110", "1001", "0111", "0001", "1110"],
    '"': ["1010", "1010", "0000", "0000", "0000"],
    '@': ["0110", "1011", "1011", "1000", "0111"],
    ':': ["0000", "0100", "0000", "0100", "0000"],
    '(': ["0010", "0100", "0100", "0100", "0010"],
    ')': ["0100", "0010", "0010", "0010", "0100"],
    '-': ["0000", "0000", "1110", "0000", "0000"],
    "'": ["0100", "0100", "0000", "0000", "0000"],
    '!': ["0100", "0100", "0100", "0000", "0100"],
    '_': ["0000", "0000", "0000", "0000", "1111"],
    '+': ["0000", "0100", "1110", "0100", "0000"],
    '\\': ["1000", "0100", "0010", "0001", "0000"],
    '/': ["0001", "0010", "0100", "1000", "0000"],
    '[': ["0110", "0100", "0100", "0100", "0110"],
    ']': ["0110", "0010", "0010", "0010", "0110"],
    '^': ["0100", "1010", "0000", "0000", "0000"],
    '&': ["0110", "1001", "0110", "1010", "0101"],
    '%': ["1001", "0010", "0100", "1001", "0000"],
    '.': ["0000", "0000", "0000", "0000", "0100"],
    '=': ["0000", "1110", "0000", "1110", "0000"],
    '$': ["0111", "1100", "0110", "0011", "1110"],
    '#': ["1010", "1111", "1010", "1111", "1010"],
    '?': ["1110", "0001", "0110", "0000", "0100"],
    '*': ["1010", "0100", "1010", "0000", "0000"],
    ' ': ["0000", "0000", "0000", "0000", "0000"],
}


def lerp_col(c1, c2, t):
    t = max(0.0, min(1.0, t))
    return (
        int(c1[0] + (c2[0] - c1[0]) * t),
        int(c1[1] + (c2[1] - c1[1]) * t),
        int(c1[2] + (c2[2] - c1[2]) * t),
    )


def scale_col(c, f):
    return (
        max(0, min(255, int(c[0] * f))),
        max(0, min(255, int(c[1] * f))),
        max(0, min(255, int(c[2] * f))),
    )


def vu_color(norm):
    """Exact social-preview.png VU gradient: emerald -> lime -> amber -> crimson"""
    if norm < 0.58:
        return lerp_col((20, 215, 92), (56, 255, 118), norm / 0.58)
    elif norm < 0.80:
        return lerp_col((180, 235, 38), AMBER, (norm - 0.58) / 0.22)
    else:
        return lerp_col(ORANGE, CRIMSON, (norm - 0.80) / 0.20)


def fill_brushed_metal(img, x, y, w, h, top_col=STEEL_TOP, bot_col=STEEL_BOT):
    px = img.load()
    for yy in range(h):
        t = yy / max(1, h - 1)
        base = lerp_col(top_col, bot_col, t)
        # Subtle horizontal brushed steel micro-grain
        grain = ((yy * 17) % 5) - 2
        row_col = (
            max(0, min(255, base[0] + grain)),
            max(0, min(255, base[1] + grain)),
            max(0, min(255, base[2] + grain)),
        )
        for xx in range(w):
            if 0 <= x + xx < img.width and 0 <= y + yy < img.height:
                px[x + xx, y + yy] = row_col


def draw_bevel(draw, x, y, w, h, hi=BEVEL_HI, lo=BEVEL_LO, inset=False):
    if inset:
        hi, lo = lo, hi
    draw.line([(x, y), (x + w - 1, y)], fill=hi)
    draw.line([(x, y), (x, y + h - 1)], fill=hi)
    draw.line([(x, y + h - 1), (x + w - 1, y + h - 1)], fill=lo)
    draw.line([(x + w - 1, y), (x + w - 1, y + h - 1)], fill=lo)


def draw_rivet(draw, cx, cy):
    """Signature corner hex/screw rivet from social-preview.png"""
    draw.rectangle([cx - 2, cy - 2, cx + 2, cy + 2], fill=BEVEL_LO)
    draw.rectangle([cx - 1, cy - 1, cx + 1, cy + 1], fill=(64, 78, 90))
    draw.point((cx - 1, cy - 1), fill=(122, 142, 158))
    draw.point((cx, cy), fill=(36, 44, 52))


def draw_lcd_well(img, draw, x, y, w, h, grid=True):
    draw.rectangle([x, y, x + w - 1, y + h - 1], fill=LCD_BG)
    if grid:
        px = img.load()
        for yy in range(y + 1, y + h - 1):
            for xx in range(x + 1, x + w - 1):
                if (yy % 2 == 0) and (xx % 3 == 0):
                    px[xx, yy] = LCD_GRID
    draw_bevel(draw, x, y, w, h, hi=LCD_BORDER_HI, lo=LCD_BORDER_LO, inset=True)


def draw_text_3x5(draw, x, y, text, color, spacing=1):
    cx = x
    for ch in text.upper():
        g = FONT_3X5.get(ch, FONT_3X5[' '])
        for r, row in enumerate(g):
            for c, bit in enumerate(row):
                if bit == '1':
                    draw.point((cx + c, y + r), fill=color)
        cx += 3 + spacing


def draw_text_4x5(draw, x, y, text, color, spacing=1):
    cx = x
    for ch in text.upper():
        g = FONT_4X5.get(ch, FONT_4X5[' '])
        for r, row in enumerate(g):
            for c, bit in enumerate(row):
                if bit == '1':
                    draw.point((cx + c, y + r), fill=color)
        cx += 4 + spacing


def draw_machined_button(img, draw, x, y, w, h, pressed=False, led_color=None):
    if pressed:
        fill_brushed_metal(img, x, y, w, h, (26, 33, 40), (36, 45, 54))
        draw_bevel(draw, x, y, w, h, hi=BEVEL_HI2, lo=BEVEL_LO, inset=True)
    else:
        fill_brushed_metal(img, x, y, w, h, (66, 80, 92), (38, 47, 56))
        draw_bevel(draw, x, y, w, h, hi=BEVEL_HI, lo=BEVEL_LO, inset=False)
    if led_color is not None:
        # Subtle hardware LED bar along top edge of active button
        draw.line([(x + 2, y + 2), (x + w - 3, y + 2)], fill=led_color)


# ===================== 1. MAIN.BMP (275x116) =====================
def build_main_bmp():
    img = Image.new("RGB", (275, 116), STEEL_MID)
    draw = ImageDraw.Draw(img)

    # Outer brushed gunmetal rack panel
    fill_brushed_metal(img, 0, 0, 275, 116, STEEL_TOP, STEEL_BOT)
    draw_bevel(draw, 0, 0, 275, 116, hi=BEVEL_HI, lo=BEVEL_LO)
    draw_bevel(draw, 1, 1, 273, 114, hi=BEVEL_HI2, lo=BEVEL_LO2)

    # Top titlebar strip background (y=0..13)
    fill_brushed_metal(img, 2, 2, 271, 12, (58, 70, 82), (34, 42, 50))

    # Recessed dark chassis inset around LCD & controls
    draw_bevel(draw, 6, 17, 263, 68, hi=BEVEL_HI2, lo=BEVEL_LO, inset=True)
    fill_brushed_metal(img, 7, 18, 261, 66, (34, 42, 50), (24, 30, 36))

    # Left main CRT LCD (Clutter + Play/Pause + 7-seg Clock + 76x16 Spectrum/Scope)
    draw_lcd_well(img, draw, 10, 21, 96, 44, grid=True)
    # Subtle separator inside LCD between clock and spectrum
    draw.line([(12, 41), (104, 41)], fill=(18, 36, 44))
    # Faint colon dots for 7-segment clock at x=73
    draw.rectangle([72, 29, 73, 30], fill=EMERALD_DIM)
    draw.rectangle([72, 34, 73, 35], fill=EMERALD_DIM)

    # Track marquee scrolling LCD well
    draw_lcd_well(img, draw, 109, 21, 158, 17, grid=False)

    # Bitrate & Sample Rate recessed micro-LCDs
    draw_lcd_well(img, draw, 110, 41, 19, 12, grid=False)
    draw_text_3x5(draw, 132, 45, "KBPS", TEXT_MUTED)
    draw_lcd_well(img, draw, 154, 41, 16, 12, grid=False)
    draw_text_3x5(draw, 172, 45, "KHZ", TEXT_MUTED)

    # Mono / Stereo well
    draw_lcd_well(img, draw, 210, 40, 58, 14, grid=False)

    # Volume & Balance groove wells
    draw_lcd_well(img, draw, 106, 56, 70, 15, grid=False)
    draw_lcd_well(img, draw, 176, 56, 40, 15, grid=False)

    # EQ / PL recessed well
    draw.rectangle([218, 57, 266, 71], fill=STEEL_DARK)
    draw_bevel(draw, 218, 57, 49, 15, hi=BEVEL_HI2, lo=BEVEL_LO, inset=True)

    # Seek bar recessed groove
    draw_lcd_well(img, draw, 15, 71, 250, 12, grid=False)

    # Transport deck metallic bay
    draw.rectangle([14, 87, 156, 107], fill=STEEL_DARK)
    draw_bevel(draw, 14, 87, 143, 21, hi=BEVEL_HI2, lo=BEVEL_LO, inset=True)

    # Shuffle / Repeat recessed bay
    draw.rectangle([162, 88, 240, 105], fill=STEEL_DARK)
    draw_bevel(draw, 162, 88, 79, 18, hi=BEVEL_HI2, lo=BEVEL_LO, inset=True)

    # Bottom-right TUI-AMP mini hardware emblem + glowing LED dot
    draw.rectangle([244, 89, 268, 106], fill=LCD_BG)
    draw_bevel(draw, 244, 89, 25, 18, hi=BEVEL_HI2, lo=BEVEL_LO, inset=True)
    draw_text_3x5(draw, 248, 92, "TUI", EMERALD)
    draw_text_3x5(draw, 248, 99, "AMP", CYAN)

    # Signature corner rivets (matching social-preview.png!)
    draw_rivet(draw, 5, 110)
    draw_rivet(draw, 269, 110)
    draw_rivet(draw, 5, 92)
    draw_rivet(draw, 269, 21)

    img.save(os.path.join(BMP_DIR, "main.bmp"))
    return img


def draw_unified_titlebar_band(img, draw, x, y, w, title, active, left_pad=14, right_pad=14):
    """Unified 14px hardware titlebar shared identically by Main, Equalizer, and Playlist."""
    top = (68, 84, 98) if active else (46, 56, 66)
    bot = (36, 46, 54) if active else (28, 35, 42)
    fill_brushed_metal(img, x, y, w, 14, top, bot)
    draw_bevel(draw, x, y, w, 14, hi=BEVEL_HI if active else BEVEL_HI2, lo=BEVEL_LO)

    # Identical 88px centered recessed dark title badge
    pill_w = 88
    px0 = x + (w - pill_w) // 2
    px1 = px0 + pill_w - 1

    # Horizontal metallic grip stripes flanking the pill
    stripe_hi = CYAN_DIM if active else (36, 45, 54)
    stripe_lo = (16, 24, 30)
    for sx0, sx1 in [(x + left_pad, px0 - 5), (px1 + 5, x + w - right_pad)]:
        if sx1 > sx0 + 2:
            for sy in (y + 3, y + 6, y + 9):
                draw.line([(sx0, sy), (sx1, sy)], fill=stripe_hi)
                draw.line([(sx0, sy + 1), (sx1, sy + 1)], fill=stripe_lo)

    # Recessed dark pill with centered emerald title + flanking cyan LEDs
    draw.rectangle([px0, y + 2, px1, y + 11], fill=LCD_BG)
    draw_bevel(draw, px0, y + 2, pill_w, 10, hi=BEVEL_HI2, lo=BEVEL_LO, inset=True)
    text_w = len(title) * 5 - 1
    tx = px0 + (pill_w - text_w) // 2
    txt_col = EMERALD if active else TEXT_MUTED
    draw_text_4x5(draw, tx, y + 5, title, txt_col, spacing=1)
    led_col = CYAN if active else (30, 44, 52)
    draw.rectangle([px0 + 4, y + 6, px0 + 6, y + 7], fill=led_col)
    draw.rectangle([px1 - 6, y + 6, px1 - 4, y + 7], fill=led_col)


# ===================== 2. TITLEBAR.BMP (344x87) =====================
def build_titlebar_bmp():
    img = Image.new("RGB", (344, 87), STEEL_DARK)
    draw = ImageDraw.Draw(img)

    def draw_tb(y, active, shaded=False):
        draw_unified_titlebar_band(img, draw, 27, y, 275, "TUI-AMP", active, left_pad=17, right_pad=34)
        if shaded:
            draw_lcd_well(img, draw, 110, y + 2, 86, 10, grid=False)

    draw_tb(0, active=True, shaded=False)
    draw_tb(15, active=False, shaded=False)
    draw_tb(29, active=True, shaded=True)
    draw_tb(42, active=False, shaded=True)

    # Titlebar 9x9 buttons
    def mini_btn(x, y, kind, pressed):
        draw_machined_button(img, draw, x, y, 9, 9, pressed=pressed)
        fg = CYAN_BRIGHT if pressed else (EMERALD if kind == "menu" else WHITE_GLOW)
        if kind == "menu":
            draw.line([(x + 2, y + 3), (x + 6, y + 3)], fill=fg)
            draw.line([(x + 2, y + 5), (x + 6, y + 5)], fill=fg)
        elif kind == "min":
            draw.line([(x + 2, y + 6), (x + 6, y + 6)], fill=fg)
        elif kind == "close":
            c = CRIMSON if not pressed else WHITE_GLOW
            draw.line([(x + 2, y + 2), (x + 6, y + 6)], fill=c)
            draw.line([(x + 6, y + 2), (x + 2, y + 6)], fill=c)
        elif kind == "shade":
            draw.line([(x + 2, y + 3), (x + 6, y + 3)], fill=fg)
            draw.rectangle([x + 2, y + 5, x + 6, y + 6], outline=fg)
        elif kind == "unshade":
            draw.rectangle([x + 2, y + 2, x + 6, y + 6], outline=fg)

    mini_btn(0, 0, "menu", False)
    mini_btn(0, 9, "menu", True)
    mini_btn(9, 0, "min", False)
    mini_btn(9, 9, "min", True)
    mini_btn(18, 0, "close", False)
    mini_btn(18, 9, "close", True)
    mini_btn(0, 18, "shade", False)
    mini_btn(9, 18, "shade", True)
    mini_btn(0, 27, "unshade", False)
    mini_btn(9, 27, "unshade", True)

    # Windowshade seek thumbs at (0,36), (17,36)
    for sx, col in [(0, CYAN), (17, EMERALD)]:
        draw.rectangle([sx, 36, sx + 16, 42], fill=LCD_BG)
        draw.rectangle([sx + 5, 37, sx + 11, 41], fill=col)

    # Clutterbar O A I D V (8x43 strips at x=304 and x=312)
    letters = "OAIDV"
    for bx, enabled in [(304, True), (312, False)]:
        draw.rectangle([bx, 0, bx + 7, 42], fill=LCD_BG)
        for i, ch in enumerate(letters):
            col = CYAN if (enabled and i == 2) else (TEXT_MUTED if enabled else EMERALD_DIM)
            draw_text_3x5(draw, bx + 2, 3 + i * 8, ch, col)
    # Clutterbar pressed states at y=44
    for idx in range(5):
        bx = 304 + (idx * 8)
        if bx + 8 <= 344:
            draw.rectangle([bx, 44, bx + 7, 86], fill=LCD_BG)
            for i, ch in enumerate(letters):
                col = EMERALD_BRIGHT if i == idx else TEXT_MUTED
                draw_text_3x5(draw, bx + 2, 47 + i * 8, ch, col)

    img.save(os.path.join(BMP_DIR, "titlebar.bmp"))
    return img


# ===================== 3. CBUTTONS.BMP (136x36) =====================
def build_cbuttons_bmp():
    img = Image.new("RGB", (136, 36), STEEL_DARK)
    draw = ImageDraw.Draw(img)

    specs = [
        (0, 23, 18, "prev"),
        (23, 23, 18, "play"),
        (46, 23, 18, "pause"),
        (69, 23, 18, "stop"),
        (92, 22, 18, "next"),
        (114, 22, 16, "eject"),
    ]

    for row, pressed in [(0, False), (18, True)]:
        for x, w, h, kind in specs:
            led = EMERALD if (kind == "play" and pressed) else (CYAN if pressed else None)
            draw_machined_button(img, draw, x, row, w, h, pressed=pressed, led_color=led)
            ox = x + w // 2 + (1 if pressed else 0)
            oy = row + h // 2 + (1 if pressed else 0)
            fg = EMERALD_BRIGHT if (kind == "play") else (CYAN_BRIGHT if pressed else WHITE_GLOW)

            if kind == "prev":
                draw.rectangle([ox - 6, oy - 3, ox - 5, oy + 3], fill=fg)
                draw.polygon([(ox - 4, oy), (ox, oy - 3), (ox, oy + 3)], fill=fg)
                draw.polygon([(ox + 1, oy), (ox + 5, oy - 3), (ox + 5, oy + 3)], fill=fg)
            elif kind == "play":
                draw.polygon([(ox - 3, oy - 4), (ox + 4, oy), (ox - 3, oy + 4)], fill=fg)
            elif kind == "pause":
                draw.rectangle([ox - 4, oy - 3, ox - 2, oy + 3], fill=fg)
                draw.rectangle([ox + 1, oy - 3, ox + 3, oy + 3], fill=fg)
            elif kind == "stop":
                draw.rectangle([ox - 3, oy - 3, ox + 3, oy + 3], fill=fg)
            elif kind == "next":
                draw.polygon([(ox - 5, oy - 3), (ox - 1, oy), (ox - 5, oy + 3)], fill=fg)
                draw.polygon([(ox, oy - 3), (ox + 4, oy), (ox, oy + 3)], fill=fg)
                draw.rectangle([ox + 5, oy - 3, ox + 6, oy + 3], fill=fg)
            elif kind == "eject":
                draw.polygon([(ox, oy - 4), (ox - 4, oy), (ox + 4, oy)], fill=fg)
                draw.rectangle([ox - 4, oy + 2, ox + 4, oy + 3], fill=fg)

    img.save(os.path.join(BMP_DIR, "cbuttons.bmp"))
    return img


# ===================== 4. NUMBERS.BMP (99x13) & NUMS_EX.BMP (108x13) =====================
def draw_7seg_digit(draw, ox, oy, ch):
    # Classic glowing 7-segment phosphor digit (9x13) with subtle unlit segments!
    # Segments: a(top), b(tr), c(br), d(bot), e(bl), f(tl), g(mid)
    segs = {
        '0': "abcdef",
        '1': "bc",
        '2': "abged",
        '3': "abgcd",
        '4': "fgbc",
        '5': "afgcd",
        '6': "afgecd",
        '7': "abc",
        '8': "abcdefg",
        '9': "abfgcd",
        ' ': "",
        '-': "g",
    }.get(ch, "")

    def seg_rect(name, on):
        col = EMERALD if on else EMERALD_DIM
        hi = EMERALD_BRIGHT if on else EMERALD_DIM
        if name == 'a':
            draw.rectangle([ox + 2, oy + 1, ox + 6, oy + 2], fill=col)
            if on:
                draw.line([(ox + 3, oy + 1), (ox + 5, oy + 1)], fill=hi)
        elif name == 'd':
            draw.rectangle([ox + 2, oy + 10, ox + 6, oy + 11], fill=col)
        elif name == 'g':
            draw.rectangle([ox + 2, oy + 6, ox + 6, oy + 6], fill=hi)
            draw.rectangle([ox + 2, oy + 7, ox + 6, oy + 7], fill=col)
        elif name == 'f':
            draw.rectangle([ox + 1, oy + 2, ox + 2, oy + 6], fill=col)
        elif name == 'b':
            draw.rectangle([ox + 6, oy + 2, ox + 7, oy + 6], fill=col)
            if on:
                draw.line([(ox + 7, oy + 3), (ox + 7, oy + 5)], fill=hi)
        elif name == 'e':
            draw.rectangle([ox + 1, oy + 7, ox + 2, oy + 10], fill=col)
        elif name == 'c':
            draw.rectangle([ox + 6, oy + 7, ox + 7, oy + 10], fill=col)
            if on:
                draw.line([(ox + 7, oy + 8), (ox + 7, oy + 9)], fill=hi)

    for s in "abcdefg":
        seg_rect(s, s in segs)


def build_numbers_bmp():
    img = Image.new("RGB", (99, 13), LCD_BG)
    draw = ImageDraw.Draw(img)
    for i, ch in enumerate("0123456789 "):
        draw_7seg_digit(draw, i * 9, 0, ch)
    img.save(os.path.join(BMP_DIR, "numbers.bmp"))

    img_ex = Image.new("RGB", (108, 13), LCD_BG)
    draw_ex = ImageDraw.Draw(img_ex)
    for i, ch in enumerate("0123456789 -"):
        draw_7seg_digit(draw_ex, i * 9, 0, ch)
    img_ex.save(os.path.join(BMP_DIR, "nums_ex.bmp"))
    return img


# ===================== 5. TEXT.BMP (155x18) =====================
def build_text_bmp():
    img = Image.new("RGB", (155, 18), LCD_BG)
    draw = ImageDraw.Draw(img)

    row0 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ"@   '
    row1 = "0123456789 :()-'!_+\\/[]^&%.=$# "
    row2 = "AOA?*                          "

    for r_idx, row_chars in enumerate([row0, row1, row2]):
        for c_idx, ch in enumerate(row_chars[:31]):
            ox = c_idx * 5
            oy = r_idx * 6
            g = FONT_4X5.get(ch, FONT_4X5[' '])
            for rr, line in enumerate(g):
                for cc, bit in enumerate(line):
                    if bit == '1':
                        col = EMERALD_BRIGHT if rr == 0 else EMERALD
                        draw.point((ox + cc, oy + rr), fill=col)

    img.save(os.path.join(BMP_DIR, "text.bmp"))
    return img


# ===================== 6. MONOSTER.BMP (58x24) =====================
def build_monoster_bmp():
    img = Image.new("RGB", (58, 24), LCD_BG)
    draw = ImageDraw.Draw(img)
    # Stereo active (0,0), inactive (0,12)
    draw_text_3x5(draw, 3, 4, "STEREO", EMERALD_BRIGHT, spacing=1)
    draw_text_3x5(draw, 3, 16, "STEREO", EMERALD_DIM, spacing=1)
    # Mono active (29,0), inactive (29,12)
    draw_text_3x5(draw, 35, 4, "MONO", CYAN, spacing=1)
    draw_text_3x5(draw, 35, 16, "MONO", EMERALD_DIM, spacing=1)
    img.save(os.path.join(BMP_DIR, "monoster.bmp"))
    return img


# ===================== 7. PLAYPAUS.BMP (42x9) =====================
def build_playpaus_bmp():
    img = Image.new("RGB", (42, 9), LCD_BG)
    draw = ImageDraw.Draw(img)
    # Play (0..8)
    draw.polygon([(2, 1), (7, 4), (2, 7)], fill=EMERALD_BRIGHT)
    # Pause (9..17)
    draw.rectangle([11, 1, 12, 7], fill=AMBER)
    draw.rectangle([14, 1, 15, 7], fill=AMBER)
    # Stop (18..26)
    draw.rectangle([20, 2, 25, 6], fill=CRIMSON)
    # Start/End indicators (27..35)
    draw.rectangle([29, 3, 31, 5], fill=CYAN)
    # Work LED (36..41)
    draw.rectangle([37, 2, 38, 6], fill=EMERALD)
    img.save(os.path.join(BMP_DIR, "playpaus.bmp"))
    return img


# ===================== 8. POSBAR.BMP (307x10) =====================
def build_posbar_bmp():
    img = Image.new("RGB", (307, 10), LCD_BG)
    draw = ImageDraw.Draw(img)
    # Rail (0..247)
    draw.rectangle([0, 0, 247, 9], fill=LCD_BG)
    draw.line([(2, 4), (245, 4)], fill=(20, 38, 46))
    draw.line([(2, 5), (245, 5)], fill=(12, 24, 30))
    for tx in range(8, 244, 12):
        draw.point((tx, 2), fill=CYAN_DIM)
        draw.point((tx, 7), fill=CYAN_DIM)

    # Normal thumb (248..276, 29x10)
    draw_machined_button(img, draw, 248, 0, 29, 10, pressed=False)
    draw.rectangle([258, 3, 266, 6], fill=CYAN)
    draw.rectangle([260, 4, 264, 5], fill=WHITE_GLOW)

    # Pressed thumb (278..306, 29x10)
    draw_machined_button(img, draw, 278, 0, 29, 10, pressed=True)
    draw.rectangle([288, 3, 296, 6], fill=EMERALD)
    draw.rectangle([290, 4, 294, 5], fill=WHITE_GLOW)

    img.save(os.path.join(BMP_DIR, "posbar.bmp"))
    return img


# ===================== 9. VOLUME.BMP (68x433) & BALANCE.BMP (68x433) =====================
def build_volume_and_balance():
    # Volume: 28 LED frames (68x13 every 15px) + thumbs at y=422
    vol = Image.new("RGB", (68, 433), LCD_BG)
    vdraw = ImageDraw.Draw(vol)
    for frame in range(28):
        fy = frame * 15
        vdraw.rectangle([0, fy, 67, fy + 12], fill=LCD_BG)
        vdraw.line([(2, fy + 6), (65, fy + 6)], fill=(14, 28, 34))
        lit_segs = int(round((frame / 27.0) * 16))
        for s in range(16):
            sx = 2 + s * 4
            norm = s / 15.0
            col = vu_color(norm) if s < lit_segs else (18, 32, 38)
            vdraw.rectangle([sx, fy + 3, sx + 2, fy + 9], fill=col)

    # Slider thumbs at y=422 (14x11: pressed at x=0, normal at x=15)
    draw_machined_button(vol, vdraw, 0, 422, 14, 11, pressed=True)
    vdraw.rectangle([5, 425, 8, 429], fill=EMERALD_BRIGHT)
    draw_machined_button(vol, vdraw, 15, 422, 14, 11, pressed=False)
    vdraw.rectangle([20, 425, 23, 429], fill=CYAN)
    vol.save(os.path.join(BMP_DIR, "volume.bmp"))

    # Balance: 28 frames (38px wide starting at x=9)
    bal = Image.new("RGB", (68, 433), LCD_BG)
    bdraw = ImageDraw.Draw(bal)
    for frame in range(28):
        fy = frame * 15
        bdraw.rectangle([9, fy, 46, fy + 12], fill=LCD_BG)
        bdraw.line([(11, fy + 6), (44, fy + 6)], fill=(16, 32, 40))
        # Center detent
        bdraw.line([(27, fy + 2), (27, fy + 10)], fill=CYAN)
        # Level glow proportional to balance offset (frame 0 = center, frame 27 = hard pan)
        spread = int(round((frame / 27.0) * 15))
        if spread > 0:
            col = lerp_col(CYAN, AMBER, frame / 27.0)
            bdraw.rectangle([27 - spread, fy + 4, 27 + spread, fy + 8], fill=col)
            bdraw.line([(27, fy + 2), (27, fy + 10)], fill=WHITE_GLOW)
    draw_machined_button(bal, bdraw, 0, 422, 14, 11, pressed=True)
    bdraw.rectangle([5, 425, 8, 429], fill=EMERALD_BRIGHT)
    draw_machined_button(bal, bdraw, 15, 422, 14, 11, pressed=False)
    bdraw.rectangle([20, 425, 23, 429], fill=CYAN)
    bal.save(os.path.join(BMP_DIR, "balance.bmp"))
    return vol, bal


# ===================== 10. SHUFREP.BMP (92x85) =====================
def build_shufrep_bmp():
    img = Image.new("RGB", (92, 85), STEEL_DARK)
    draw = ImageDraw.Draw(img)

    # Repeat (28x15) at x=0: y=0 off, y=15 off-pressed, y=30 on, y=45 on-pressed
    for y, pressed, on in [(0, False, False), (15, True, False), (30, False, True), (45, True, True)]:
        draw_machined_button(img, draw, 0, y, 28, 15, pressed=pressed, led_color=EMERALD if on else None)
        draw_text_3x5(draw, 5, y + 6, "REP", EMERALD_BRIGHT if on else TEXT_MUTED)

    # Shuffle (47x15) at x=28
    for y, pressed, on in [(0, False, False), (15, True, False), (30, False, True), (45, True, True)]:
        draw_machined_button(img, draw, 28, y, 47, 15, pressed=pressed, led_color=CYAN if on else None)
        draw_text_3x5(draw, 35, y + 6, "SHUFFLE", CYAN_BRIGHT if on else TEXT_MUTED)

    # EQ (23x12) & PL (23x12) at y=61 (off) and y=73 (on), normal x=0/23, pressed x=46/69
    for y, on in [(61, False), (73, True)]:
        for x, pressed, lbl, lc in [
            (0, False, "EQ", EMERALD),
            (23, False, "PL", CYAN),
            (46, True, "EQ", EMERALD),
            (69, True, "PL", CYAN),
        ]:
            draw_machined_button(img, draw, x, y, 23, 12, pressed=pressed, led_color=lc if on else None)
            draw_text_3x5(draw, x + 7, y + 4, lbl, WHITE_GLOW if on else TEXT_MUTED)

    img.save(os.path.join(BMP_DIR, "shufrep.bmp"))
    return img


# ===================== 11. EQMAIN.BMP (275x315) & EQ_EX.BMP (275x82) =====================
def build_eqmain_bmp():
    img = Image.new("RGB", (275, 315), STEEL_DARK)
    draw = ImageDraw.Draw(img)

    # Main EQ chassis (0..274, 0..115)
    fill_brushed_metal(img, 0, 0, 275, 116, STEEL_TOP, STEEL_BOT)
    draw_bevel(draw, 0, 0, 275, 116, hi=BEVEL_HI, lo=BEVEL_LO)

    # Active & Inactive EQ titlebars stored at y=134 and y=149 (and top y=0) — IDENTICAL to Main!
    def draw_eq_tb(y, active):
        draw_unified_titlebar_band(img, draw, 0, y, 275, "EQUALIZER", active, left_pad=10, right_pad=16)
        # Matching top-right close button chrome
        draw_machined_button(img, draw, 264, y + 2, 9, 9, pressed=False)
        c = CRIMSON if active else TEXT_MUTED
        draw.line([(266, y + 4), (270, y + 8)], fill=c)
        draw.line([(270, y + 4), (266, y + 8)], fill=c)

    draw_eq_tb(0, True)
    draw_eq_tb(134, True)
    draw_eq_tb(149, False)

    # Recessed EQ Spline Curve CRT Graph Box (x=86..198, y=17..35)
    draw_lcd_well(img, draw, 86, 17, 113, 19, grid=True)
    draw.line([(87, 26), (197, 26)], fill=(24, 58, 70))  # 0dB center reticle

    # dB scale labels on left of faders
    draw_text_3x5(draw, 44, 40, "+12", TEXT_MUTED)
    draw_text_3x5(draw, 48, 67, "0", CYAN_DIM)
    draw_text_3x5(draw, 44, 95, "-12", TEXT_MUTED)

    # Frequency labels below the 10 bands + PREAMP
    draw_text_3x5(draw, 22, 104, "PRE", TEXT_MUTED)
    band_labels = ["60", "170", "310", "600", "1K", "3K", "6K", "12K", "14K", "16K"]
    for i, lbl in enumerate(band_labels):
        bx = 78 + i * 18
        lx = bx + max(0, (14 - len(lbl) * 4) // 2)
        draw_text_3x5(draw, lx, 104, lbl, TEXT_MUTED)

    # EQ Titlebar close button (normal at 0,116; pressed at 0,125) + draw on top-right of EQ bar
    draw_machined_button(img, draw, 264, 3, 9, 9, pressed=False)
    draw.line([(266, 5), (270, 9)], fill=CRIMSON)
    draw.line([(270, 5), (266, 9)], fill=CRIMSON)
    draw_machined_button(img, draw, 0, 116, 9, 9, pressed=False)
    draw.line([(2, 118), (6, 122)], fill=CRIMSON)
    draw.line([(6, 118), (2, 122)], fill=CRIMSON)
    draw_machined_button(img, draw, 0, 125, 9, 9, pressed=True)
    draw.line([(2, 127), (6, 131)], fill=WHITE_GLOW)
    draw.line([(6, 127), (2, 131)], fill=WHITE_GLOW)

    # Corner rivets
    draw_rivet(draw, 5, 110)
    draw_rivet(draw, 269, 110)

    # EQ Toggle buttons (y=119): ON (25x12), AUTO (33x12), PRESETS (44x12)
    # Off normal: ON(10,119), AUTO(35,119); On normal: ON(69,119), AUTO(94,119)
    # Off pressed: ON(128,119), AUTO(153,119); On pressed: ON(187,119), AUTO(212,119)
    for x, pressed, on in [(10, False, False), (69, False, True), (128, True, False), (187, True, True)]:
        draw_machined_button(img, draw, x, 119, 25, 12, pressed=pressed, led_color=EMERALD if on else None)
        draw_text_3x5(draw, x + 9, 123, "ON", EMERALD_BRIGHT if on else TEXT_MUTED)
    for x, pressed, on in [(35, False, False), (94, False, True), (153, True, False), (212, True, True)]:
        draw_machined_button(img, draw, x, 119, 33, 12, pressed=pressed, led_color=CYAN if on else None)
        draw_text_3x5(draw, x + 9, 123, "AUTO", CYAN_BRIGHT if on else TEXT_MUTED)

    # Presets button: normal (224,164, 44x12), pressed (224,176, 44x12)
    draw_machined_button(img, draw, 224, 164, 44, 12, pressed=False)
    draw_text_3x5(draw, 232, 168, "PRESETS", CYAN)
    draw_machined_button(img, draw, 224, 176, 44, 12, pressed=True)
    draw_text_3x5(draw, 233, 180, "PRESETS", WHITE_GLOW)

    # 28 Vertical EQ Slider Background Sprites (14x63): 14 at y=164 (x=13+i*15), 14 at y=229
    for idx in range(28):
        row = idx // 14
        col_i = idx % 14
        sx = 13 + col_i * 15
        sy = 164 + row * 65
        draw.rectangle([sx, sy, sx + 13, sy + 62], fill=LCD_BG)
        draw_bevel(draw, sx, sy, 14, 63, hi=LCD_BORDER_HI, lo=LCD_BORDER_LO, inset=True)
        # Center vertical rail
        draw.line([(sx + 6, sy + 4), (sx + 6, sy + 58)], fill=(22, 38, 46))
        draw.line([(sx + 7, sy + 4), (sx + 7, sy + 58)], fill=(14, 24, 30))
        # Glowing LED bar from center (y=31) toward slider level (properly offset by sy!)
        norm = idx / 27.0  # 0 = bottom (-12dB), 1 = top (+12dB)
        level_y = int(57 - norm * 52)
        y0, y1 = min(31, level_y), max(31, level_y)
        glow_col = lerp_col(EMERALD, CYAN, norm) if norm >= 0.45 else lerp_col(AMBER, EMERALD, norm / 0.45)
        draw.rectangle([sx + 5, sy + y0, sx + 8, sy + y1], fill=glow_col)

    # EQ Slider Knobs (11x11): normal (0,164), pressed (0,176)
    draw_machined_button(img, draw, 0, 164, 11, 11, pressed=False)
    draw.line([(2, 169), (8, 169)], fill=CYAN_BRIGHT)
    draw_machined_button(img, draw, 0, 176, 11, 11, pressed=True)
    draw.line([(2, 181), (8, 181)], fill=EMERALD_BRIGHT)

    # EQ Graph background (0,294, 113x19) + Spline color gradient strip (115,294, 1x19)
    draw_lcd_well(img, draw, 0, 294, 113, 19, grid=True)
    draw.line([(1, 303), (111, 303)], fill=(24, 58, 70))
    for gy in range(19):
        t = gy / 18.0
        # Top (+12dB) bright cyan -> mid emerald -> bottom amber
        col = lerp_col(CYAN_BRIGHT, EMERALD, t * 1.4) if t < 0.7 else lerp_col(EMERALD, AMBER, (t - 0.7) / 0.3)
        draw.point((115, 294 + gy), fill=col)

    img.save(os.path.join(BMP_DIR, "eqmain.bmp"))

    # eq_ex.bmp (275x82) — WindowShade EQ
    eqex = Image.new("RGB", (275, 82), STEEL_DARK)
    edraw = ImageDraw.Draw(eqex)
    for ey, active in [(0, True), (15, False)]:
        fill_brushed_metal(eqex, 0, ey, 275, 14, (64, 78, 90) if active else (44, 54, 64), (34, 42, 50))
        draw_bevel(edraw, 0, ey, 275, 14, hi=BEVEL_HI if active else BEVEL_HI2, lo=BEVEL_LO)
        draw_text_4x5(edraw, 12, ey + 5, "TUI-AMP EQ", CYAN if active else TEXT_MUTED)
    eqex.save(os.path.join(BMP_DIR, "eq_ex.bmp"))
    return img


# ===================== 12. PLEDIT.BMP (280x186) & PLEDIT.TXT =====================
def draw_seamless_vertical_rail(img, x, y, w, h, left_edge=True):
    """Horizontally-shaded steel rail that is 100% uniform vertically so it tiles with ZERO seams."""
    px = img.load()
    for xx in range(w):
        t = xx / max(1, w - 1)
        if left_edge:
            if xx == 0:
                col = BEVEL_HI
            elif xx == 1:
                col = BEVEL_HI2
            elif xx == w - 2:
                col = BEVEL_LO2
            elif xx == w - 1:
                col = LCD_BORDER_LO
            else:
                col = lerp_col((54, 66, 76), (36, 44, 52), t)
        else:
            if xx == 0:
                col = LCD_BORDER_HI
            elif xx == w - 2:
                col = BEVEL_LO2
            elif xx == w - 1:
                col = BEVEL_LO
            else:
                col = lerp_col((48, 59, 68), (34, 42, 50), t)
        for yy in range(h):
            px[x + xx, y + yy] = col


def build_pledit():
    img = Image.new("RGB", (280, 186), STEEL_DARK)
    draw = ImageDraw.Draw(img)

    # Row 0 (y=0..19 active) & Row 1 (y=21..40 inactive)
    # Exact Winamp pledit.bmp tile coordinates:
    #   Left corner:   x=0..24   (w=25)
    #   Center title:  x=26..125 (w=100)
    #   Stretch tile:  x=127..151 (w=25)
    #   Right corner:  x=153..177 (w=25)
    for y, active in [(0, True), (21, False)]:
        top = (68, 84, 98) if active else (46, 56, 66)
        bot = (36, 46, 54) if active else (28, 35, 42)
        stripe_hi = CYAN_DIM if active else (36, 45, 54)
        stripe_lo = (16, 24, 30)
        hi_col = BEVEL_HI if active else BEVEL_HI2

        # Draw each of the 4 exact horizontal title tiles (top 14px = identical unified titlebar, bottom 6px = steel transition)
        for tx, tw in [(0, 25), (26, 100), (127, 25), (153, 25)]:
            fill_brushed_metal(img, tx, y, tw, 14, top, bot)
            draw.line([(tx, y), (tx + tw - 1, y)], fill=hi_col)
            draw.line([(tx, y + 13), (tx + tw - 1, y + 13)], fill=BEVEL_LO)
            # Bottom 6px chassis lip directly matching the seamless vertical rails below!
            fill_brushed_metal(img, tx, y + 14, tw, 6, (44, 54, 62), (40, 49, 57))
            draw.line([(tx, y + 14), (tx + tw - 1, y + 14)], fill=BEVEL_HI2)
            draw.line([(tx, y + 19), (tx + tw - 1, y + 19)], fill=LCD_BORDER_LO)

        # Left corner tile (0..24): left outer bevel + start of grip stripes
        draw.line([(0, y), (0, y + 19)], fill=hi_col)
        draw.line([(1, y + 14), (1, y + 19)], fill=BEVEL_HI2)
        for sy in (y + 3, y + 6, y + 9):
            draw.line([(8, sy), (24, sy)], fill=stripe_hi)
            draw.line([(8, sy + 1), (24, sy + 1)], fill=stripe_lo)

        # Stretch tile (127..151): seamless continuous 3-line grip stripes across entire 25px width
        for sy in (y + 3, y + 6, y + 9):
            draw.line([(127, sy), (151, sy)], fill=stripe_hi)
            draw.line([(127, sy + 1), (151, sy + 1)], fill=stripe_lo)

        # Center title tile (26..125, w=100): exact same 88px centered pill as Main & Equalizer!
        pill_w = 88
        px0 = 26 + (100 - pill_w) // 2  # = 32
        px1 = px0 + pill_w - 1          # = 119
        # Connect stripes right up to the pill
        for sx0, sx1 in [(26, px0 - 2), (px1 + 2, 125)]:
            for sy in (y + 3, y + 6, y + 9):
                draw.line([(sx0, sy), (sx1, sy)], fill=stripe_hi)
                draw.line([(sx0, sy + 1), (sx1, sy + 1)], fill=stripe_lo)
        draw.rectangle([px0, y + 2, px1, y + 11], fill=LCD_BG)
        draw_bevel(draw, px0, y + 2, pill_w, 10, hi=BEVEL_HI2, lo=BEVEL_LO, inset=True)
        title = "PLAYLIST"
        text_w = len(title) * 5 - 1
        draw_text_4x5(draw, px0 + (pill_w - text_w) // 2, y + 5, title, EMERALD if active else TEXT_MUTED, spacing=1)
        led_col = CYAN if active else (30, 44, 52)
        draw.rectangle([px0 + 4, y + 6, px0 + 6, y + 7], fill=led_col)
        draw.rectangle([px1 - 6, y + 6, px1 - 4, y + 7], fill=led_col)

        # Right corner tile (153..177): shade & close buttons at exact Winamp coords + right outer bevel
        draw.line([(177, y), (177, y + 19)], fill=BEVEL_LO)
        draw_machined_button(img, draw, 155, y + 2, 9, 9, pressed=False)
        draw.line([(157, y + 5), (161, y + 5)], fill=WHITE_GLOW if active else TEXT_MUTED)
        draw.rectangle([157, y + 7, 161, y + 8], outline=WHITE_GLOW if active else TEXT_MUTED)
        draw_machined_button(img, draw, 166, y + 2, 9, 9, pressed=False)
        c = CRIMSON if active else TEXT_MUTED
        draw.line([(168, y + 4), (172, y + 8)], fill=c)
        draw.line([(172, y + 4), (168, y + 8)], fill=c)

    # Bottom stretch tile (x=179..203, y=0..37, 25x38) for horizontal playlist resize
    fill_brushed_metal(img, 179, 0, 25, 38, STEEL_MID, STEEL_BOT)
    draw.line([(179, 0), (203, 0)], fill=BEVEL_HI2)
    draw.line([(179, 37), (203, 37)], fill=BEVEL_LO)

    # SEAMLESS Left border tile (0,42, 12x29) & Right border + scrollbar groove (31,42, 20x29)
    # Zero vertical gradient -> zero repeating banding at ANY playlist height!
    draw_seamless_vertical_rail(img, 0, 42, 12, 29, left_edge=True)
    draw_seamless_vertical_rail(img, 31, 42, 20, 29, left_edge=False)
    # Recessed scrollbar track inside right rail (x=36..43, y=42..70)
    draw.rectangle([36, 42, 43, 70], fill=LCD_BG)
    draw.line([(35, 42), (35, 70)], fill=BEVEL_LO)
    draw.line([(44, 42), (44, 70)], fill=BEVEL_HI2)
    draw.line([(39, 42), (39, 70)], fill=(14, 28, 34))
    draw.line([(40, 42), (40, 70)], fill=(14, 28, 34))

    # Pressed close (52,42) & shade (62,42) buttons
    draw_machined_button(img, draw, 52, 42, 9, 9, pressed=True)
    draw.line([(54, 44), (58, 48)], fill=WHITE_GLOW)
    draw.line([(58, 44), (54, 48)], fill=WHITE_GLOW)
    draw_machined_button(img, draw, 62, 42, 9, 9, pressed=True)
    draw.rectangle([64, 45, 68, 48], outline=CYAN_BRIGHT)

    # Scrollbar thumbs: normal (52,53, 8x18), pressed (61,53, 8x18)
    draw_machined_button(img, draw, 52, 53, 8, 18, pressed=False)
    draw.line([(54, 60), (57, 60)], fill=CYAN)
    draw.line([(54, 63), (57, 63)], fill=CYAN)
    draw_machined_button(img, draw, 61, 53, 8, 18, pressed=True)
    draw.line([(63, 60), (66, 60)], fill=EMERALD_BRIGHT)
    draw.line([(63, 63), (66, 63)], fill=EMERALD_BRIGHT)

    # Bottom bar left (0,72, 125x38) with ADD / REM / SEL / MISC buttons
    fill_brushed_metal(img, 0, 72, 125, 38, STEEL_MID, STEEL_BOT)
    draw_bevel(draw, 0, 72, 125, 38, hi=BEVEL_HI2, lo=BEVEL_LO)
    for i, lbl in enumerate(["ADD", "REM", "SEL", "MSC"]):
        bx = 12 + i * 28
        draw_machined_button(img, draw, bx, 82, 24, 16, pressed=False)
        draw_text_3x5(draw, bx + 6, 88, lbl, CYAN)
    draw_rivet(draw, 5, 104)

    # Bottom bar right (126,72, 150x38) with properly positioned time LCD & LIST OPTS + resize grip
    fill_brushed_metal(img, 126, 72, 150, 38, STEEL_MID, STEEL_BOT)
    draw_bevel(draw, 126, 72, 150, 38, hi=BEVEL_HI2, lo=BEVEL_LO)
    # Winamp renders playlist time at y_win = bottom + 10..17 -> y_bmp = 79..94, x_bmp = 130..212
    draw_lcd_well(img, draw, 130, 79, 82, 16, grid=False)
    draw_machined_button(img, draw, 223, 82, 34, 16, pressed=False)
    draw_text_3x5(draw, 231, 88, "LIST", EMERALD)
    # Crisp diagonal hardware resize grip in bottom-right corner
    for d in range(3):
        off = d * 3
        draw.line([(263 + off, 107), (272, 98 + off)], fill=BEVEL_HI)
        draw.line([(264 + off, 107), (272, 99 + off)], fill=BEVEL_LO)

    # Popup button strips (y=111..185) so ADD/REM/SEL/MISC menus match palette
    fill_brushed_metal(img, 0, 111, 250, 75, STEEL_MID, STEEL_DARK)

    img.save(os.path.join(BMP_DIR, "pledit.bmp"))

    pledit_txt = (
        "[Text]\r\n"
        "Normal=#2EFF7A\r\n"
        "Current=#94F5FF\r\n"
        "NormalBG=#081014\r\n"
        "SelectedBG=#183E52\r\n"
        "Font=Consolas\r\n"
    )
    with open(os.path.join(BMP_DIR, "pledit.txt"), "w", encoding="ascii", newline="") as f:
        f.write(pledit_txt)
    return img


# ===================== 13. VISCOLOR.TXT =====================
def build_viscolor_txt():
    # 24 Winamp analyzer & oscilloscope RGB entries matching social-preview.png!
    lines = [
        "8,16,20     // 0  Background (CRT Obsidian)",
        "18,36,44    // 1  Background grid dots",
        "255,48,68   // 2  Spectrum top (crimson peak)",
        "255,112,32  // 3  Spectrum high (hot orange)",
        "255,186,36  // 4  Spectrum upper-mid (amber gold)",
        "212,230,48  // 5  Spectrum lime-amber",
        "120,242,110 // 6  Spectrum bright emerald",
        "68,240,180  // 7  Spectrum aqua-emerald",
        "56,232,255  // 8  Spectrum electric cyan",
        "44,218,245  // 9  Spectrum cyan",
        "34,204,225  // 10 Spectrum deep cyan",
        "26,194,195  // 11 Spectrum teal-cyan",
        "24,186,162  // 12 Spectrum bright teal",
        "24,180,132  // 13 Spectrum sea-emerald",
        "26,178,108  // 14 Spectrum emerald",
        "24,165,94   // 15 Spectrum mid emerald",
        "20,148,84   // 16 Spectrum lower emerald",
        "16,125,72   // 17 Spectrum base emerald",
        "165,248,255 // 18 Oscilloscope brightest (ice cyan)",
        "56,232,255  // 19 Oscilloscope bright cyan",
        "46,255,122  // 20 Oscilloscope phosphor emerald",
        "26,185,96   // 21 Oscilloscope mid emerald",
        "16,110,64   // 22 Oscilloscope dim phosphor",
        "236,250,255 // 23 Spectrum floating peak caps (glowing white-cyan)",
    ]
    with open(os.path.join(BMP_DIR, "viscolor.txt"), "w", encoding="ascii", newline="\r\n") as f:
        f.write("\n".join(lines) + "\n")


# ===================== 14. ASSEMBLED VISUAL PREVIEW (2x CRISP PIXEL SCALE) =====================
def build_preview(main_img, tb_img, cb_img, num_img, txt_img, ms_img, pp_img, pos_img, vol_img, bal_img, sr_img, eq_img, pl_img):
    # --- PLAYLIST WINDOW (y=232..405, tall stretched to prove seamless tiling!) ---
    canvas = Image.new("RGB", (275, 406), BG_OUTER)
    draw = ImageDraw.Draw(canvas)

    # --- MAIN WINDOW (y=0..115) ---
    canvas.paste(main_img, (0, 0))
    canvas.paste(tb_img.crop((27, 0, 302, 14)), (0, 0))
    canvas.paste(tb_img.crop((0, 0, 9, 9)), (6, 3))
    canvas.paste(tb_img.crop((9, 0, 18, 9)), (244, 3))
    canvas.paste(tb_img.crop((0, 18, 9, 27)), (254, 3))
    canvas.paste(tb_img.crop((18, 0, 27, 9)), (264, 3))
    canvas.paste(tb_img.crop((304, 0, 312, 43)), (10, 22))
    canvas.paste(pp_img.crop((0, 0, 9, 9)), (24, 28))

    # Render "02:47" using numbers.bmp
    for dx, digit in [(48, 0), (60, 2), (78, 4), (90, 7)]:
        canvas.paste(num_img.crop((digit * 9, 0, digit * 9 + 9, 13)), (dx, 26))
    draw.rectangle([72, 29, 73, 30], fill=EMERALD)
    draw.rectangle([72, 34, 73, 35], fill=EMERALD)

    # Render live mock 19-bar FFT spectrum inside 76x16 LCD window (x=24..99, y=43..58)
    heights = [6, 9, 12, 14, 11, 13, 9, 7, 10, 12, 8, 6, 9, 11, 13, 10, 8, 5, 3]
    for i, bh in enumerate(heights):
        bx = 24 + i * 4
        for yy in range(bh):
            norm = yy / 15.0
            c = lerp_col((20, 165, 92), CYAN, norm * 1.1) if norm < 0.72 else lerp_col(AMBER, CRIMSON, (norm - 0.72) / 0.28)
            draw.rectangle([bx, 58 - yy, bx + 2, 58 - yy], fill=c)
        # Floating white peak cap
        py = max(43, 58 - bh - 2)
        draw.rectangle([bx, py, bx + 2, py], fill=WHITE_GLOW)

    # Marquee text, bitrate, khz, stereo
    draw_text_4x5(draw, 113, 27, "01. NEON HIGHWAY (RAD FM)", EMERALD_BRIGHT)
    draw_text_3x5(draw, 113, 45, "320", EMERALD)
    draw_text_3x5(draw, 158, 45, "44", EMERALD)
    canvas.paste(ms_img.crop((0, 0, 29, 12)), (239, 41))
    canvas.paste(ms_img.crop((29, 12, 58, 24)), (212, 41))

    # Volume (82%), Balance (center), EQ+PL active, Seekbar, Transport, Shuf/Rep
    canvas.paste(vol_img.crop((0, 22 * 15, 68, 22 * 15 + 13)), (107, 57))
    canvas.paste(vol_img.crop((15, 422, 29, 433)), (154, 58))
    canvas.paste(bal_img.crop((9, 0, 47, 13)), (177, 57))
    canvas.paste(bal_img.crop((15, 422, 29, 433)), (189, 58))
    canvas.paste(sr_img.crop((0, 73, 46, 85)), (219, 58))
    canvas.paste(pos_img.crop((0, 0, 248, 10)), (16, 72))
    canvas.paste(pos_img.crop((248, 0, 277, 10)), (96, 72))
    canvas.paste(cb_img.crop((0, 0, 114, 18)), (16, 88))
    canvas.paste(cb_img.crop((114, 0, 136, 16)), (136, 89))
    canvas.paste(sr_img.crop((28, 30, 75, 45)), (164, 89))
    canvas.paste(sr_img.crop((0, 30, 28, 45)), (211, 89))

    # --- EQUALIZER WINDOW (y=116..231) ---
    canvas.paste(eq_img.crop((0, 0, 275, 116)), (0, 116))
    canvas.paste(eq_img.crop((69, 119, 127, 131)), (14, 134))
    canvas.paste(eq_img.crop((224, 164, 268, 176)), (217, 134))

    eq_vals = [15, 22, 19, 14, 11, 13, 18, 23, 25, 22, 19]
    eq_xs = [21] + [78 + i * 18 for i in range(10)]
    for x_pos, v in zip(eq_xs, eq_vals):
        r, c = v // 14, v % 14
        sx, sy = 13 + c * 15, 164 + r * 65
        canvas.paste(eq_img.crop((sx, sy, sx + 14, sy + 63)), (x_pos, 154))
        ky = 154 + int((1.0 - v / 27.0) * 50)
        canvas.paste(eq_img.crop((0, 164, 11, 175)), (x_pos + 1, ky))

    # Draw glowing cyan EQ curve inside spline graph (x=86..198, y=133..151)
    pts = []
    for i in range(10):
        gx = 90 + i * 11
        gy = 142 - int((eq_vals[i + 1] - 14) * 0.65)
        pts.append((gx, gy))
    draw.line(pts, fill=CYAN_BRIGHT, width=2)

    # --- PLAYLIST WINDOW (y=232..405, tall 4-tile vertical stretch) ---
    canvas.paste(pl_img.crop((0, 0, 25, 20)), (0, 232))
    canvas.paste(pl_img.crop((26, 0, 126, 20)), (87, 232))
    for tx in [25, 50, 62, 187, 212, 237]:
        canvas.paste(pl_img.crop((127, 0, 152, 20)), (tx, 232))
    canvas.paste(pl_img.crop((153, 0, 178, 20)), (250, 232))
    for ty in [252, 281, 310, 339]:
        canvas.paste(pl_img.crop((0, 42, 12, 71)), (0, ty))
        canvas.paste(pl_img.crop((31, 42, 51, 71)), (255, ty))
    draw.rectangle([12, 252, 254, 367], fill=LCD_BG)
    canvas.paste(pl_img.crop((52, 53, 60, 71)), (260, 256))
    canvas.paste(pl_img.crop((0, 72, 125, 110)), (0, 368))
    canvas.paste(pl_img.crop((126, 72, 276, 110)), (125, 368))

    # Playlist tracks preview
    tracks = [
        ("1. NEON HIGHWAY (RAD FM)", "1:45", True),
        ("2. OUTRUN SUNSET (RAD FM)", "1:52", False),
        ("3. ADLIB MIDNIGHT (OPL2)", "1:55", False),
        ("4. KEYGEN CASCADE (FT2)", "1:34", False),
        ("5. 8-BIT BOSS RUSH (MOD)", "1:30", False),
        ("6. AMIGA RAINDROPS (MOD)", "1:56", False),
        ("7. CRACKTRO STARLIGHT (XM)", "1:32", False),
        ("8. DUNGEON OF OPL2 (A2M)", "1:50", False),
    ]
    for idx, (name, dur, cur) in enumerate(tracks):
        ty = 256 + idx * 10
        if cur:
            draw.rectangle([13, ty - 2, 253, ty + 6], fill=(24, 62, 82))
        col = CYAN_BRIGHT if cur else EMERALD
        draw_text_4x5(draw, 16, ty, name, col)
        draw_text_3x5(draw, 234, ty, dur, col)
    draw_text_3x5(draw, 141, 381, "01:45 / 20:52", EMERALD)

    # Upscale 2x with crisp nearest-neighbor pixel art + dark gallery frame
    scaled = canvas.resize((canvas.width * 2, canvas.height * 2), Image.Resampling.NEAREST)
    framed = Image.new("RGB", (scaled.width + 40, scaled.height + 40), BG_OUTER)
    framed.paste(scaled, (20, 20))
    framed.save(PREVIEW_PATH)


def main():
    os.makedirs(BMP_DIR, exist_ok=True)
    main_img = build_main_bmp()
    tb_img = build_titlebar_bmp()
    cb_img = build_cbuttons_bmp()
    num_img = build_numbers_bmp()
    txt_img = build_text_bmp()
    ms_img = build_monoster_bmp()
    pp_img = build_playpaus_bmp()
    pos_img = build_posbar_bmp()
    vol_img, bal_img = build_volume_and_balance()
    sr_img = build_shufrep_bmp()
    eq_img = build_eqmain_bmp()
    pl_img = build_pledit()
    build_viscolor_txt()

    readme_skin = (
        "TUI-AMP Classic Winamp 2.x Skin (TUI-AMP.wsz)\r\n"
        "Author: Marcelo Frau (@marcelofrau)\r\n"
        "License: GNU GPL v3.0\r\n"
        "Repo: https://github.com/marcelofrau/tui-amp\r\n"
        "\r\n"
        "Compatible with Winamp 2.x/5.x, WACUP, Webamp (webamp.org), Audacious, and QMMP.\r\n"
        "Drop TUI-AMP.wsz into your Winamp Skins folder or drag it onto Webamp!\r\n"
    )
    with open(os.path.join(BMP_DIR, "readme.txt"), "w", encoding="ascii", newline="") as f:
        f.write(readme_skin)

    # Package standard .wsz (ZIP archive with flat root)
    with zipfile.ZipFile(WSZ_PATH, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for fname in sorted(os.listdir(BMP_DIR)):
            zf.write(os.path.join(BMP_DIR, fname), arcname=fname)

    build_preview(main_img, tb_img, cb_img, num_img, txt_img, ms_img, pp_img, pos_img, vol_img, bal_img, sr_img, eq_img, pl_img)
    print(f"Generated {WSZ_PATH} ({os.path.getsize(WSZ_PATH)} bytes)")
    print(f"Generated {PREVIEW_PATH} ({os.path.getsize(PREVIEW_PATH)} bytes)")


if __name__ == "__main__":
    main()
