const std = @import("std");

pub const FormatCategory = enum(u8) {
    modern_lossless,
    modern_lossy,
    vintage_audio,
    tracker,
    console_gme, // NES, SNES, GB, Mega Drive/Genesis, SMS, PCE, MSX, ZX, Atari (FFmpeg libgme)
    console_stream, // PS1, PS2, PS3, PSP, N64, GC, Wii, 3DS, Switch, DC, Xbox, Wwise, FMOD (vgmstream / FFmpeg)
    console_emu, // PSF (PS1), PSF2 (PS2), USF (N64), GSF (GBA), 2SF (NDS), SSF (Saturn), DSF (DC) (zxtune123)
    retro_adlib, // AdLib / OPL2 / OPL3 DOS music (adplay / zxtune123 / FFmpeg)
    retro_c64, // Commodore 64 SID (sidplayfp / zxtune123)
    midi, // MIDI (fluidsynth / timidity / FFmpeg)
};

pub const FormatInfo = struct {
    ext: []const u8,
    badge: []const u8, // Crisp short platform/codec badge (max 6 chars)
    category: FormatCategory,
    supports_subsong: bool = false,
};

/// Comprehensive registry of 155+ modern, legacy, tracker, retro computer, and video game console audio formats
pub const ALL_FORMATS = [_]FormatInfo{
    // ===================== MODERN & HI-RES LOSSLESS =====================
    .{ .ext = ".flac", .badge = "FLAC", .category = .modern_lossless },
    .{ .ext = ".wav", .badge = "WAV", .category = .modern_lossless },
    .{ .ext = ".wave", .badge = "WAV", .category = .modern_lossless },
    .{ .ext = ".w64", .badge = "W64", .category = .modern_lossless },
    .{ .ext = ".aiff", .badge = "AIFF", .category = .modern_lossless },
    .{ .ext = ".aif", .badge = "AIFF", .category = .modern_lossless },
    .{ .ext = ".aifc", .badge = "AIFC", .category = .modern_lossless },
    .{ .ext = ".alac", .badge = "ALAC", .category = .modern_lossless },
    .{ .ext = ".wv", .badge = "WV", .category = .modern_lossless },
    .{ .ext = ".ape", .badge = "APE", .category = .modern_lossless },
    .{ .ext = ".tta", .badge = "TTA", .category = .modern_lossless },
    .{ .ext = ".tak", .badge = "TAK", .category = .modern_lossless },
    .{ .ext = ".shn", .badge = "SHN", .category = .modern_lossless },
    .{ .ext = ".dsf", .badge = "DSD", .category = .modern_lossless },
    .{ .ext = ".dff", .badge = "DSD", .category = .modern_lossless },
    .{ .ext = ".caf", .badge = "CAF", .category = .modern_lossless },
    .{ .ext = ".rka", .badge = "RKA", .category = .modern_lossless },
    .{ .ext = ".qoa", .badge = "QOA", .category = .modern_lossless },
    .{ .ext = ".ofr", .badge = "OFR", .category = .modern_lossless },
    .{ .ext = ".ofs", .badge = "OFS", .category = .modern_lossless },
    .{ .ext = ".wavarc", .badge = "WVARC", .category = .modern_lossless },

    // ===================== MODERN & CLASSIC LOSSY =====================
    .{ .ext = ".mp3", .badge = "MP3", .category = .modern_lossy },
    .{ .ext = ".mp2", .badge = "MP2", .category = .modern_lossy },
    .{ .ext = ".mp1", .badge = "MP1", .category = .modern_lossy },
    .{ .ext = ".ogg", .badge = "OGG", .category = .modern_lossy },
    .{ .ext = ".oga", .badge = "OGG", .category = .modern_lossy },
    .{ .ext = ".opus", .badge = "OPUS", .category = .modern_lossy },
    .{ .ext = ".m4a", .badge = "M4A", .category = .modern_lossy },
    .{ .ext = ".m4b", .badge = "M4B", .category = .modern_lossy },
    .{ .ext = ".m4p", .badge = "M4P", .category = .modern_lossy },
    .{ .ext = ".aac", .badge = "AAC", .category = .modern_lossy },
    .{ .ext = ".adts", .badge = "AAC", .category = .modern_lossy },
    .{ .ext = ".wma", .badge = "WMA", .category = .modern_lossy },
    .{ .ext = ".mpc", .badge = "MPC", .category = .modern_lossy },
    .{ .ext = ".mp+", .badge = "MPC", .category = .modern_lossy },
    .{ .ext = ".mpp", .badge = "MPC", .category = .modern_lossy },
    .{ .ext = ".ac3", .badge = "AC3", .category = .modern_lossy },
    .{ .ext = ".eac3", .badge = "EAC3", .category = .modern_lossy },
    .{ .ext = ".dts", .badge = "DTS", .category = .modern_lossy },
    .{ .ext = ".thd", .badge = "THD", .category = .modern_lossy },
    .{ .ext = ".mlp", .badge = "MLP", .category = .modern_lossy },
    .{ .ext = ".amr", .badge = "AMR", .category = .modern_lossy },
    .{ .ext = ".awb", .badge = "AWB", .category = .modern_lossy },
    .{ .ext = ".spx", .badge = "SPX", .category = .modern_lossy },
    .{ .ext = ".lc3", .badge = "LC3", .category = .modern_lossy },
    .{ .ext = ".ra", .badge = "RA", .category = .modern_lossy },
    .{ .ext = ".rm", .badge = "RM", .category = .modern_lossy },
    .{ .ext = ".oma", .badge = "ATRAC", .category = .modern_lossy },
    .{ .ext = ".aa", .badge = "AA", .category = .modern_lossy },
    .{ .ext = ".gsm", .badge = "GSM", .category = .modern_lossy },
    .{ .ext = ".mka", .badge = "MKA", .category = .modern_lossy },
    .{ .ext = ".webm", .badge = "WEBM", .category = .modern_lossy },
    .{ .ext = ".mp4", .badge = "MP4", .category = .modern_lossy },
    .{ .ext = ".mkv", .badge = "MKV", .category = .modern_lossy },
    .{ .ext = ".asf", .badge = "ASF", .category = .modern_lossy },
    .{ .ext = ".3gp", .badge = "3GP", .category = .modern_lossy },

    // ===================== VINTAGE / LEGACY AUDIO =====================
    .{ .ext = ".au", .badge = "AU", .category = .vintage_audio },
    .{ .ext = ".snd", .badge = "SND", .category = .vintage_audio },
    .{ .ext = ".voc", .badge = "VOC", .category = .vintage_audio },
    .{ .ext = ".8svx", .badge = "8SVX", .category = .vintage_audio },
    .{ .ext = ".svx", .badge = "8SVX", .category = .vintage_audio },
    .{ .ext = ".iff", .badge = "IFF", .category = .vintage_audio },
    .{ .ext = ".avr", .badge = "AVR", .category = .vintage_audio },
    .{ .ext = ".paf", .badge = "PAF", .category = .vintage_audio },
    .{ .ext = ".sds", .badge = "SDS", .category = .vintage_audio },
    .{ .ext = ".sbg", .badge = "SBG", .category = .vintage_audio },

    // ===================== CLASSIC TRACKERS (AMIGA / DOS / PC — libopenmpt) =====================
    .{ .ext = ".mod", .badge = "MOD", .category = .tracker, .supports_subsong = true },
    .{ .ext = ".xm", .badge = "XM", .category = .tracker, .supports_subsong = true },
    .{ .ext = ".s3m", .badge = "S3M", .category = .tracker, .supports_subsong = true },
    .{ .ext = ".it", .badge = "IT", .category = .tracker, .supports_subsong = true },
    .{ .ext = ".mptm", .badge = "MPTM", .category = .tracker, .supports_subsong = true },
    .{ .ext = ".stm", .badge = "STM", .category = .tracker, .supports_subsong = true },
    .{ .ext = ".mtm", .badge = "MTM", .category = .tracker, .supports_subsong = true },
    .{ .ext = ".669", .badge = "669", .category = .tracker },
    .{ .ext = ".med", .badge = "MED", .category = .tracker, .supports_subsong = true },
    .{ .ext = ".mmd0", .badge = "MED", .category = .tracker, .supports_subsong = true },
    .{ .ext = ".mmd1", .badge = "MED", .category = .tracker, .supports_subsong = true },
    .{ .ext = ".mmd2", .badge = "MED", .category = .tracker, .supports_subsong = true },
    .{ .ext = ".mmd3", .badge = "MED", .category = .tracker, .supports_subsong = true },
    .{ .ext = ".okt", .badge = "OKT", .category = .tracker },
    .{ .ext = ".far", .badge = "FAR", .category = .tracker },
    .{ .ext = ".ult", .badge = "ULT", .category = .tracker },
    .{ .ext = ".amf", .badge = "AMF", .category = .tracker },
    .{ .ext = ".ams", .badge = "AMS", .category = .tracker },
    .{ .ext = ".dsm", .badge = "DSM", .category = .tracker },
    .{ .ext = ".gdm", .badge = "GDM", .category = .tracker },
    .{ .ext = ".umx", .badge = "UMX", .category = .tracker, .supports_subsong = true },
    .{ .ext = ".ptm", .badge = "PTM", .category = .tracker },
    .{ .ext = ".psm", .badge = "PSM", .category = .tracker, .supports_subsong = true },
    .{ .ext = ".j2b", .badge = "J2B", .category = .tracker, .supports_subsong = true },
    .{ .ext = ".dbm", .badge = "DBM", .category = .tracker },
    .{ .ext = ".digi", .badge = "DIGI", .category = .tracker },
    .{ .ext = ".dtm", .badge = "DTM", .category = .tracker },
    .{ .ext = ".dmf", .badge = "DMF", .category = .tracker },
    .{ .ext = ".mdl", .badge = "MDL", .category = .tracker },
    .{ .ext = ".mo3", .badge = "MO3", .category = .tracker, .supports_subsong = true },
    .{ .ext = ".mt2", .badge = "MT2", .category = .tracker },
    .{ .ext = ".plm", .badge = "PLM", .category = .tracker },
    .{ .ext = ".ppm", .badge = "PPM", .category = .tracker },
    .{ .ext = ".pt36", .badge = "PT36", .category = .tracker },
    .{ .ext = ".sfx", .badge = "SFX", .category = .tracker },
    .{ .ext = ".sfx2", .badge = "SFX2", .category = .tracker },
    .{ .ext = ".st26", .badge = "ST26", .category = .tracker },
    .{ .ext = ".stk", .badge = "STK", .category = .tracker },
    .{ .ext = ".stp", .badge = "STP", .category = .tracker },
    .{ .ext = ".wow", .badge = "WOW", .category = .tracker },
    .{ .ext = ".ice", .badge = "ICE", .category = .tracker },
    .{ .ext = ".nst", .badge = "NST", .category = .tracker },
    .{ .ext = ".m15", .badge = "M15", .category = .tracker },
    .{ .ext = ".imf", .badge = "IMF", .category = .tracker },
    .{ .ext = ".s3z", .badge = "S3Z", .category = .tracker },
    .{ .ext = ".xmz", .badge = "XMZ", .category = .tracker },
    .{ .ext = ".itz", .badge = "ITZ", .category = .tracker },
    .{ .ext = ".mdz", .badge = "MDZ", .category = .tracker },

    // ===================== CONSOLE CHIPTUNES (NES / SNES / GB / MEGA DRIVE / PCE / MSX / ZX / ATARI — libgme) =====================
    .{ .ext = ".nsf", .badge = "NES", .category = .console_gme, .supports_subsong = true },
    .{ .ext = ".nsfe", .badge = "NES", .category = .console_gme, .supports_subsong = true },
    .{ .ext = ".spc", .badge = "SNES", .category = .console_gme },
    .{ .ext = ".gbs", .badge = "GB", .category = .console_gme, .supports_subsong = true },
    .{ .ext = ".vgm", .badge = "VGM", .category = .console_gme },
    .{ .ext = ".vgz", .badge = "VGZ", .category = .console_gme },
    .{ .ext = ".gym", .badge = "MD", .category = .console_gme },
    .{ .ext = ".hes", .badge = "PCE", .category = .console_gme, .supports_subsong = true },
    .{ .ext = ".kss", .badge = "MSX", .category = .console_gme, .supports_subsong = true },
    .{ .ext = ".ay", .badge = "ZX", .category = .console_gme, .supports_subsong = true },
    .{ .ext = ".sap", .badge = "ATARI", .category = .console_gme, .supports_subsong = true },

    // ===================== CONSOLE STREAMED AUDIO (PS1 / PS2 / PS3 / PSP / N64 / GC / WII / 3DS / SWITCH / DC / XBOX) =====================
    // PlayStation 1 / 2 / 3 / PSP
    .{ .ext = ".xa", .badge = "PS1", .category = .console_stream, .supports_subsong = true },
    .{ .ext = ".str", .badge = "PS1", .category = .console_stream, .supports_subsong = true },
    .{ .ext = ".vag", .badge = "PSX", .category = .console_stream },
    .{ .ext = ".vb", .badge = "PS1", .category = .console_stream },
    .{ .ext = ".spu", .badge = "PS1", .category = .console_stream },
    .{ .ext = ".svag", .badge = "PS2", .category = .console_stream },
    .{ .ext = ".ads", .badge = "PS2", .category = .console_stream },
    .{ .ext = ".ss2", .badge = "PS2", .category = .console_stream },
    .{ .ext = ".vpk", .badge = "PS2", .category = .console_stream },
    .{ .ext = ".mtaf", .badge = "PS2", .category = .console_stream },
    .{ .ext = ".msf", .badge = "PS3", .category = .console_stream },
    .{ .ext = ".xvag", .badge = "PS3", .category = .console_stream },
    .{ .ext = ".at3", .badge = "PSP", .category = .console_stream },
    .{ .ext = ".at9", .badge = "VITA", .category = .console_stream },
    // Nintendo GameCube / Wii / Wii U / 3DS / Switch / N64
    .{ .ext = ".brstm", .badge = "WII", .category = .console_stream },
    .{ .ext = ".bfstm", .badge = "WIIU", .category = .console_stream },
    .{ .ext = ".bcstm", .badge = "3DS", .category = .console_stream },
    .{ .ext = ".bwstm", .badge = "NSW", .category = .console_stream },
    .{ .ext = ".bwav", .badge = "NSW", .category = .console_stream },
    .{ .ext = ".dsp", .badge = "GCN", .category = .console_stream },
    .{ .ext = ".hps", .badge = "GCN", .category = .console_stream },
    .{ .ext = ".ast", .badge = "GCN", .category = .console_stream },
    .{ .ext = ".rsd", .badge = "GCN", .category = .console_stream },
    .{ .ext = ".idsp", .badge = "GCN", .category = .console_stream },
    .{ .ext = ".rwav", .badge = "WII", .category = .console_stream },
    .{ .ext = ".cwav", .badge = "3DS", .category = .console_stream },
    .{ .ext = ".fwav", .badge = "WIIU", .category = .console_stream },
    .{ .ext = ".mca", .badge = "3DS", .category = .console_stream },
    // Sega Dreamcast / Saturn / CRI / Multi-platform Game Banks
    .{ .ext = ".adx", .badge = "ADX", .category = .console_stream },
    .{ .ext = ".ahx", .badge = "AHX", .category = .console_stream },
    .{ .ext = ".aix", .badge = "CRI", .category = .console_stream, .supports_subsong = true },
    .{ .ext = ".dcstr", .badge = "DC", .category = .console_stream },
    .{ .ext = ".fsb", .badge = "FSB", .category = .console_stream, .supports_subsong = true },
    .{ .ext = ".bank", .badge = "FMOD", .category = .console_stream, .supports_subsong = true },
    .{ .ext = ".wem", .badge = "WWISE", .category = .console_stream },
    .{ .ext = ".acb", .badge = "CRI", .category = .console_stream, .supports_subsong = true },
    .{ .ext = ".xwb", .badge = "XBOX", .category = .console_stream, .supports_subsong = true },
    .{ .ext = ".xwma", .badge = "XBOX", .category = .console_stream },
    .{ .ext = ".binka", .badge = "BINK", .category = .console_stream },
    .{ .ext = ".genh", .badge = "GENH", .category = .console_stream },
    .{ .ext = ".ace", .badge = "GAME", .category = .console_stream },

    // ===================== CONSOLE CPU-EMULATED RIPS (PS1 PSF / PS2 PSF2 / N64 USF / GBA GSF / NDS 2SF / SATURN SSF) =====================
    .{ .ext = ".psf", .badge = "PS1", .category = .console_emu },
    .{ .ext = ".minipsf", .badge = "PS1", .category = .console_emu },
    .{ .ext = ".psf1", .badge = "PS1", .category = .console_emu },
    .{ .ext = ".psf2", .badge = "PS2", .category = .console_emu },
    .{ .ext = ".minipsf2", .badge = "PS2", .category = .console_emu },
    .{ .ext = ".usf", .badge = "N64", .category = .console_emu },
    .{ .ext = ".miniusf", .badge = "N64", .category = .console_emu },
    .{ .ext = ".gsf", .badge = "GBA", .category = .console_emu },
    .{ .ext = ".minigsf", .badge = "GBA", .category = .console_emu },
    .{ .ext = ".2sf", .badge = "NDS", .category = .console_emu },
    .{ .ext = ".mini2sf", .badge = "NDS", .category = .console_emu },
    .{ .ext = ".ssf", .badge = "SAT", .category = .console_emu },
    .{ .ext = ".minissf", .badge = "SAT", .category = .console_emu },
    .{ .ext = ".minidsf", .badge = "DC", .category = .console_emu },
    .{ .ext = ".qsf", .badge = "CPS", .category = .console_emu },
    .{ .ext = ".miniqsf", .badge = "CPS", .category = .console_emu },
    .{ .ext = ".rsn", .badge = "SNES", .category = .console_emu, .supports_subsong = true },
    .{ .ext = ".gbr", .badge = "GB", .category = .console_emu, .supports_subsong = true },
    .{ .ext = ".sgc", .badge = "SMS", .category = .console_emu, .supports_subsong = true },

    // ===================== RETRO COMPUTERS (C64 SID, ADLIB OPL2/OPL3, AMIGA/ATARI ST/ZX) =====================
    .{ .ext = ".sid", .badge = "C64", .category = .retro_c64, .supports_subsong = true },
    .{ .ext = ".psid", .badge = "C64", .category = .retro_c64, .supports_subsong = true },
    .{ .ext = ".rsid", .badge = "C64", .category = .retro_c64, .supports_subsong = true },
    .{ .ext = ".rad", .badge = "RAD", .category = .retro_adlib },
    .{ .ext = ".a2m", .badge = "A2M", .category = .retro_adlib },
    .{ .ext = ".dro", .badge = "OPL", .category = .retro_adlib },
    .{ .ext = ".hsc", .badge = "OPL", .category = .retro_adlib },
    .{ .ext = ".d00", .badge = "OPL", .category = .retro_adlib },
    .{ .ext = ".cmf", .badge = "CMF", .category = .retro_adlib },
    .{ .ext = ".rol", .badge = "ROL", .category = .retro_adlib },
    .{ .ext = ".laa", .badge = "OPL", .category = .retro_adlib },
    .{ .ext = ".amd", .badge = "AMD", .category = .retro_adlib },
    .{ .ext = ".cff", .badge = "CFF", .category = .retro_adlib },
    .{ .ext = ".sat", .badge = "OPL", .category = .retro_adlib },
    .{ .ext = ".sa2", .badge = "SA2", .category = .retro_adlib },
    .{ .ext = ".lds", .badge = "LDS", .category = .retro_adlib },
    .{ .ext = ".rix", .badge = "RIX", .category = .retro_adlib },
    .{ .ext = ".hvl", .badge = "AMIGA", .category = .console_emu },
    .{ .ext = ".tfmx", .badge = "AMIGA", .category = .console_emu },
    .{ .ext = ".ym", .badge = "ST", .category = .console_emu },
    .{ .ext = ".sndh", .badge = "ST", .category = .console_emu, .supports_subsong = true },
    .{ .ext = ".pt3", .badge = "ZX", .category = .console_emu },
    .{ .ext = ".vtx", .badge = "ZX", .category = .console_emu },
    .{ .ext = ".stc", .badge = "ZX", .category = .console_emu },

    // ===================== MIDI =====================
    .{ .ext = ".mid", .badge = "MIDI", .category = .midi },
    .{ .ext = ".midi", .badge = "MIDI", .category = .midi },
    .{ .ext = ".rmi", .badge = "MIDI", .category = .midi },
    .{ .ext = ".kar", .badge = "MIDI", .category = .midi },
};

pub fn lookup(path_or_name: []const u8) ?FormatInfo {
    const ext = std.fs.path.extension(path_or_name);
    if (ext.len == 0) return null;
    for (ALL_FORMATS) |info| {
        if (std.ascii.eqlIgnoreCase(ext, info.ext)) return info;
    }
    return null;
}

pub fn isSupported(path_or_name: []const u8) bool {
    return lookup(path_or_name) != null;
}

pub fn badgeFor(path_or_name: []const u8) []const u8 {
    if (lookup(path_or_name)) |info| return info.badge;
    const ext = std.fs.path.extension(path_or_name);
    if (ext.len > 1) return ext[1..@min(ext.len, 6)];
    return "AUD";
}
