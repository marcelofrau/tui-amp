<div align="center">

<img src="social-preview.png" alt="TUI-AMP — Winamp + AdTracker II / RAD Terminal Music Player in Zig" width="100%" />

# TUI-AMP

### *Winamp 2.9x meets AdTracker II / RAD Player — right inside your terminal.*

[![Language: Zig](https://img.shields.io/badge/Zig-0.17.1-F7A41D?style=for-the-badge&logo=zig&logoColor=white)](https://ziglang.org/)
[![Decoder: FFmpeg](https://img.shields.io/badge/FFmpeg-Universal_Audio_%2B_Trackers-007808?style=for-the-badge&logo=ffmpeg&logoColor=white)](https://ffmpeg.org/)
[![Platforms](https://img.shields.io/badge/Platforms-Windows_%7C_Linux_%7C_macOS-0078D6?style=for-the-badge)](#requirements)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue?style=for-the-badge&logo=gnu&logoColor=white)](LICENSE)
[![FPS: 60](https://img.shields.io/badge/Render-60_FPS_TrueColor-00E5FF?style=for-the-badge)](#visualizers--vu-bridge)

*"It really whips the terminal's llama!"*

</div>

---

**TUI-AMP** is a high-craft, 60 FPS TrueColor terminal music player written from scratch in **Zig**, fusing the iconic metallic hardware rack of **Winamp 2.9x Classic** with the unmistakable DOS phosphor aesthetics of **AdTracker II**, **RAD Player**, and **FastTracker II**.

Designed for modern terminals with **Nerd Fonts**, **Powerline** glyphs, 24-bit RGB, and **2×4 Unicode Braille** sub-pixel graphics — complete with real-time DSP (10-band graphic EQ + Radix-2 FFT), native low-latency Windows audio, universal FFmpeg decoding (including `.mod`/`.xm`/`.s3m`/`.it`/`.vgm`/`.nsf`/`.spc` trackers), full mouse support, and a **built-in 12-track 8-channel OPL2 / RAD / Chiptune FM synthesizer** so it plays music straight out of the box.

---

## Highlights

### Winamp 2.9x Classic Main Deck
- 3D beveled metallic chassis with Powerline chevron pills (` `), titlebar grip stripes, and classic `O A I D V` clutter bar
- **Giant 3-row glowing 7-segment LCD timer** (click the LCD to toggle elapsed / remaining time)
- Smooth-scrolling Winamp track marquee, `kbps` / `kHz` / codec badges, and illuminated `MONO` / `STEREO` LEDs
- Draggable tactile **Volume**, **Stereo Balance (L/R)**, and **Seek** rails + full beveled transport buttons

### Visualizers & VU Bridge
- **Studio Dual Stereo VU Meters (L & R)** with 1/8th-block sub-character precision (`▏▎▍▌▋▊▉█`), dB ruler (`-48 .. 0 dB`), floating **Peak-Hold LEDs**, and a real-time **Stereo Phase Correlation Meter (`-1 .. +1`)**
- **4 Live Visualizer Modes** (switch with `V` or `1`–`4`):
  1. **`[1]` Winamp FFT** — 32-band logarithmic Radix-2 Cooley-Tukey FFT spectrum with classic green→lime→amber→red gradient and gravity-falling peak caps
  2. **`[2]` AdTracker II / RAD Matrix** — 8-channel live tracker view with per-channel LEDs, horizontal channel VU meters, musical pitch detection (`C-4`, `F#3`, `A-5`), hex volume levels, and a scrolling live pattern grid
  3. **`[3]` CRT Scope + X/Y Vectorscope** — Zero-crossing triggered dual-trace stereo oscilloscope + stereo Lissajous vectorscope drawn in 2×4 Braille dots (`⣿`)
  4. **`[4]` Phosphor Waterfall** — Scrolling 2D TrueColor frequency-time spectrogram

### Real-Time 10-Band Graphic Equalizer (Pure Zig DSP)
- Stereo RBJ peaking biquad filters (`60Hz`, `170Hz`, `310Hz`, `600Hz`, `1K`, `3K`, `6K`, `12K`, `14K`, `16K`) + `Preamp` (`-12dB .. +12dB`)
- Live mathematical frequency-response curve rendered in Braille dots
- **10 Built-in Presets**: `Flat`, `Winamp Rock`, `Bass Boost`, `Techno / FM`, `Chiptune`, `Club`, `Classical`, `Jazz`, `Vocal`, `Full Bass & Treble`

### Persistent State, M3U8 Playlist & Preferences (`Ctrl+P` / `F4`)
- **True Winamp Session Resume**: automatically saves your theme, visualizer, volume, balance, 10-band EQ curve/preset, shuffle/repeat, last browsed folder, last track & playback position (`%APPDATA%\tui-amp\config.ini`), and playlist (`%APPDATA%\tui-amp\playlist.m3u8`). Launch `tui-amp.exe` with no arguments to pick up right where you left off!
- **Interactive Preferences Window (`Ctrl+P` / `F4` / `G` / ` CFG`)**: live-edit 15 settings (auto-resume, remember position/playlist, seek step, marquee speed, VU peak-hold, 30/60/120 FPS cap, theme, visualizer, EQ, panels) with instant save & reset defaults.

### Multi-Drive File Browser & Winamp Playlist
- **Full Multi-Drive / Mount Support**: detects every mounted Windows drive (`C:\`, `D:\`, `H:\`, network shares, removable drives) via `GetLogicalDrives` / `GetVolumeInformationW`, and Linux/macOS roots & volumes (`/`, `/mnt`, `/media`, `/Volumes`)
- **Winamp-style Folder Management**: **Add Folder (`A`)** automatically detects subfolders and prompts whether to add **Recursively** or **This Folder Only**; **Remove Folder (`R` in browser / `Shift+D` or `-DIR` in playlist)**; **Remove All (`REM ALL` button, `Shift+Del`, `Shift+C`, or `X` in browser)**; queue items with `Space`; and manage tracks with `+ADD`, `-REM`, `-DIR`, `REM ALL`, and `+12 DEMO`

### Universal 165+ Format Support (Modern, Vintage, MIDI, Trackers & Console VGM)
TUI-AMP includes a **built-in 48-voice General MIDI FM/OPL2 synthesizer** (zero SoundFonts or `timidity` required!) and automatically routes external files to the best available decoder (**FFmpeg** with `libopenmpt`/`libgme`, **vgmstream-cli**, **zxtune123**, **sidplayfp**), displaying platform badges (`MIDI`, `NES`, `SNES`, `GB`, `MD`, `PS1`, `N64`, `WII`, `GCN`, `C64`, `RAD`, `XM`, `FLAC`, `OPUS`...) plus **multi-subsong switching** (`(` / `)` or `Shift+←/→`) for ROM rips and multi-stream banks:

| Category | Formats & Platforms | Decoder Engine |
|---|---|---|
| **Modern & Hi-Res Lossless** | `FLAC`, `WAV`, `W64`, `AIFF`, `ALAC`, `WavPack (.wv)`, `Monkey's Audio (.ape)`, `TTA`, `TAK`, `Shorten (.shn)`, `DSD (.dsf/.dff)`, `CAF`, `QOA`, `RKA`, `OptimFROG` | `FFmpeg` |
| **Modern & Classic Lossy** | `MP3/MP2/MP1`, `OGG`, `OPUS`, `M4A/AAC`, `WMA`, `Musepack (.mpc)`, `AC3/EAC3`, `DTS`, `TrueHD/MLP`, `LC3`, `Speex`, `AMR`, `RealAudio (.ra/.rm)`, `ATRAC (.oma)` | `FFmpeg` |
| **Vintage Computer Audio** | `Sun AU (.au/.snd)`, `Sound Blaster VOC (.voc)`, `Amiga IFF/8SVX`, `AVR`, `PAF`, `SDS` | `FFmpeg` |
| **Classic Trackers (45+)** | `MOD`, `XM`, `S3M`, `IT`, `MPTM`, `MED/MMD0-3`, `STM`, `MTM`, `669`, `OKT`, `FAR`, `ULT`, `AMF`, `AMS`, `DSM`, `GDM`, `UMX`, `PTM`, `PSM`, `J2B`, `DBM`, `DIGI`, `DTM`, `DM`, `MDL`, `MO3`, `MT2`, `PLM`, `SFX`, `STK`, `WOW`, `IMF` | `FFmpeg (libopenmpt)` |
| **8-bit / 16-bit Consoles** | **NES** (`.nsf/.nsfe`), **SNES** (`.spc`), **Game Boy** (`.gbs`), **Mega Drive / Genesis / SMS** (`.vgm/.vgz/.gym`), **PC Engine** (`.hes`), **MSX** (`.kss`), **ZX Spectrum** (`.ay`), **Atari 8-bit** (`.sap`) | `FFmpeg (libgme)` |
| **32-bit / 64-bit / Modern Consoles** | **PS1** (`.xa/.str/.vag/.vb/.spu`), **PS2/PS3/PSP/Vita** (`.svag/.ads/.ss2/.vpk/.msf/.xvag/.at3/.at9`), **GameCube/Wii/Wii U/3DS/Switch** (`.brstm/.bfstm/.bcstm/.bwstm/.bwav/.dsp/.hps/.ast/.rsd/.idsp/.mca`), **Dreamcast/CRI** (`.adx/.ahx/.aix/.dcstr`), **Xbox** (`.xwb/.xwma`), **Wwise/FMOD** (`.wem/.fsb/.bank`) | `vgmstream-cli` / `FFmpeg` |
| **Native Built-in MIDI (6 Live Engines)** | **Standard MIDI** (`.mid`, `.midi`, `.kar`) & **RIFF MIDI** (`.rmi`) — Live hot-swappable (`Y`) across **OPL3 SB16**, **OPL2 AdLib**, **Sega Genesis YM2612**, **NES 8-Bit Chip**, **Roland MT-32 LA**, **SC-55 Hi-Fi + Reverb**, or **External TiMidity/SF2** | **Built-in (`MIDI:*`)** |
| **Emulated CPU Console Rips & Retro** | **PS1** (`.psf/.minipsf`), **PS2** (`.psf2`), **N64** (`.usf/.miniusf`), **GBA** (`.gsf`), **NDS** (`.2sf`), **Saturn** (`.ssf`), **Dreamcast** (`.minidsf`), **C64** (`.sid`), **AdLib OPL2** (`.rad/.a2m/.dro/.hsc/.d00/.cmf/.rol`), **Amiga/ST/ZX** (`.hvl/.tfmx/.ym/.sndh/.pt3/.vtx`) | `zxtune123` / `sidplayfp` |

### 6 Curated Retro Themes (`T`)
| # | Theme | Aesthetic |
|---|---|---|
| 1 | **TUI-AMP Gunmetal (Preview)** | Brushed gunmetal steel, CRT obsidian, phosphor emerald & electric cyan (matches `social-preview.png` & `TUI-AMP.wsz`) |
| 2 | **Winamp Classic 2.9x** | Metallic blue-slate chassis, jet-black LCD, phosphor green LEDs |
| 3 | **AdTracker II (DOS OPL2)** | Classic IBM VGA deep cobalt blue, electric cyan & DOS yellow |
| 4 | **RAD Player Amber CRT** | Warm vintage obsidian & glowing amber phosphor monitor |
| 5 | **Neon Synthwave Rack** | Deep indigo, hot magenta & laser cyan outrun deck |
| 6 | **P31 Phosphor Scope** | Monochrome emerald Tektronix CRT oscilloscope |

### Bonus: Official Winamp 2.x Classic Skin (`TUI-AMP.wsz`)
Want the exact brushed-gunmetal **TUI-AMP** hardware aesthetic on desktop **Winamp 2.x/5.x**, **WACUP**, **Webamp** (`webamp.org`), **Audacious**, or **QMMP**? Download [`winamp-skin/TUI-AMP.wsz`](winamp-skin/TUI-AMP.wsz) (also attached to GitHub Releases) and drop it into your Winamp Skins folder!

<div align="center">
  <img src="winamp-skin/preview.png" alt="TUI-AMP.wsz Classic Winamp 2.x Skin Preview" width="420" />
</div>

### Built-in 12-Track FM / OPL2 / Chiptune Collection
Launch `tui-amp` with zero arguments (or press `D`) to play **12 original multi-section tracks** synthesized live at 44.1kHz stereo by the built-in 8-channel FM/Chiptune engine:

| RAD / Synthwave FM | AdLib / OPL2 DOS Tracker | FastTracker II / MOD Chiptune |
|---|---|---|
| `Neon Highway (RAD FM)` — 128 BPM | `AdLib Midnight (OPL2)` — 114 BPM | `Keygen Cascade (FT2)` — 142 BPM |
| `Outrun Sunset (RAD FM)` — 118 BPM | `SoundBlaster Lounge (A2M)` — 104 BPM | `Cracktro Starlight (XM)` — 148 BPM |
| `Laser Grid 1989 (RAD FM)` — 132 BPM | `Dungeon of OPL2 (A2M)` — 122 BPM | `8-Bit Boss Rush (MOD)` — 154 BPM |
| `Turbo Drift (RAD FM)` — 136 BPM | `CyberDOS 6.22 (A2M)` — 126 BPM | `Amiga Raindrops (MOD)` — 112 BPM |

---

## Requirements

- **Platforms**: **Windows 10/11**, **Linux** (`x86_64` & `aarch64`), and **macOS** (Intel & Apple Silicon)
  - **Windows**: Native `winmm` (`waveOut`) low-latency audio + `kernel32` Console API (mouse + keyboard + multi-drive browser)
  - **Linux & WSL**: Native VT100 + SGR 1006 mouse + automatic failover across `PulseAudio / WSLg` (`paplay`) → `PipeWire` (`pw-cat`) → `ALSA` (`aplay`) → `ffplay` with real-time clock pacing
  - **macOS**: Native VT100 + SGR 1006 mouse + `CoreAudio` via `ffplay` (`brew install ffmpeg`) or `SoX` (`play`)
- **Terminal**: Any TrueColor VT terminal with a **Nerd Font** (Windows Terminal, WezTerm, Alacritty, Kitty, Ghostty, iTerm2, GNOME Terminal, Konsole)
- **Build**: [Zig 0.17.0+](https://ziglang.org/download/)
- **Runtime (optional for external files)**:
  - `ffmpeg` and `ffprobe` in `PATH` (full build with `libopenmpt` + `libgme` unlocks modern/legacy audio, 45+ trackers, and NES/SNES/GB/Mega Drive/PCE/MSX/ZX/Atari)
  - Optional: `vgmstream-cli` (`scoop install vgmstream` on Windows, or from [vgmstream releases](https://github.com/vgmstream/vgmstream/releases)) for 500+ PlayStation/Nintendo/Sega/Xbox/Wwise/FMOD console streams
  - Optional: `zxtune123`, `sidplayfp`, or `timidity` in `PATH` for emulated CPU console rips (`.psf`/`.usf`/`.gsf`/`.2sf`/`.ssf`), C64 `.sid`, AdLib OPL2 `.rad`/`.a2m`, and `.mid`

---

## Build & Run

```bash
# Clone the repository
git clone https://github.com/marcelofrau/tui-amp.git
cd tui-amp

# Build optimized native executable for your OS (Windows / Linux / macOS)
zig build -Doptimize=ReleaseFast

# Cross-compile for any platform from any OS!
zig build -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseFast
zig build -Dtarget=x86_64-linux-musl  -Doptimize=ReleaseFast
zig build -Dtarget=aarch64-linux-musl -Doptimize=ReleaseFast
zig build -Dtarget=x86_64-macos       -Doptimize=ReleaseFast
zig build -Dtarget=aarch64-macos      -Doptimize=ReleaseFast

# Run (resumes last Winamp session & playlist, or plays 12 built-in FM/Tracker tracks on first launch)
./zig-out/bin/tui-amp

# Or pass music files / folders directly
./zig-out/bin/tui-amp ~/Music
./zig-out/bin/tui-amp track.flac chiptune.xm game.spc

# Run unit & integration tests
zig build test
```

---

## Controls (Keyboard & Mouse)

| Key / Input | Action |
|---|---|
| `Space` / `X` / `C` | Play / Pause |
| `S` | Stop |
| `Z` / `B` or `<` / `>` | Previous / Next Track |
| `←` / `→` | Seek `-5s` / `+5s` (or select EQ band when EQ focused) |
| `(` / `)` or `Shift+←` / `Shift+→` | Previous / Next Subsong (NES/GB/PCE/MSX/Trackers/FSB) |
| `↑` / `↓` (or `J` / `K`) | Navigate Playlist (or adjust EQ dB when EQ focused) |
| `+` / `-` / `M` | Volume Up / Down / Mute |
| `[` / `]` | Stereo Balance Left / Right |
| `V` or `1` `2` `3` `4` | Switch Visualizer (`Winamp FFT`, `AdTracker II`, `CRT Scope`, `Waterfall`) |
| `T` | Cycle 6 Retro Themes |
| `Y` / `Shift+Y` | **Hot-Swap MIDI Synth Engine live** (`OPL3 SB16` / `OPL2 AdLib` / `Genesis YM2612` / `NES 8-Bit` / `MT-32 LA` / `SC-55 Hi-Fi` / `External SF2`) |
| `E` / `P` | Toggle 10-Band EQ / Cycle EQ Presets |
| `Tab` | Switch Focus between Playlist & 10-Band EQ Faders |
| `R` / `F` | Cycle Repeat (`OFF` / `ALL` / `ONE`) / Toggle Shuffle |
| `O` / `L` | Open Multi-Drive File Browser (`G`: Drives, `A`: +Add Dir w/ Subfolder Prompt, `R`: -Rem Dir, `X`: Rem All, `Space`: Queue) |
| `Del` / `Shift+D` / `Shift+Del` | Remove Track / Remove Entire Folder (`-DIR`) / Remove All (`REM ALL` / `Shift+C`) |
| `D` | Load 12 Built-in FM/OPL2/Chiptune Demo Tracks |
| `Ctrl+P` / `F4` / `G` | Open **Preferences & Settings** (auto-resume, playlist, seek, FPS, marquee, EQ) |
| `I` / `F2` | Open **About TUI-AMP** window |
| `?` / `F1` | Toggle Keyboard & Mouse Help Overlay |
| `Q` / `Esc` | Quit |
| **Mouse** | Click any button, drag Volume / Balance / Seek / EQ faders, scroll & double-click Playlist/Browser |

---

## Project Architecture

```text
tui-amp/
├── build.zig           # Zig 0.17 build graph (links winmm + kernel32)
├── build.zig.zon       # Package manifest
├── LICENSE             # GNU General Public License v3.0
├── social-preview.png  # GitHub social preview & README banner
├── winamp-skin/
│   ├── TUI-AMP.wsz     # Pixel-accurate Winamp 2.x / WACUP / Webamp classic skin
│   ├── preview.png     # Assembled skin preview (Main + EQ + Playlist)
│   └── build_wsz.py    # Procedural pixel-art generator for TUI-AMP.wsz
└── src/
    ├── main.zig        # Entry point, CLI args, 60 FPS event loop, mouse & key routing
    ├── term.zig        # Cross-platform VT100 + Win32/POSIX SGR Mouse + Diff Screen + Braille 2x4
    ├── themes.zig      # 6 retro TrueColor palettes & continuous VU gradients
    ├── dsp.zig         # 10-band stereo biquad EQ, Radix-2 FFT, VU/Peak-Hold, Phase & Tracker analyzer
    ├── synth.zig       # Pure-Zig 8-channel OPL2 / RAD / FT2 FM synthesizer (12 tracks)
    ├── midi.zig        # Pure-Zig SMF/RIFF MIDI parser & 6-engine synth (OPL3/OPL2/YM2612/NES/MT-32/SC-55)
    ├── audio.zig       # Cross-platform audio (WinMM / PulseAudio / WSLg / PipeWire / ALSA / macOS) + Decoders
    ├── config.zig      # Persistent Winamp-style config.ini & playlist.m3u8 (%APPDATA% / XDG / macOS App Support)
    ├── formats.zig     # Universal 165+ format registry & platform badges (Modern/Trackers/Consoles)
    ├── playlist.zig    # Playlist manager, recursive folder scanner, multi-drive / mount browser
    └── ui.zig          # Winamp + AdTracker II layout renderer, hit-testing, Browser, Help & About modals
```

---

## Author & License

Created by **Marcelo Frau** ([@marcelofrau](https://github.com/marcelofrau)).

Licensed under the **GNU General Public License v3.0** — see [LICENSE](LICENSE) for full details.
