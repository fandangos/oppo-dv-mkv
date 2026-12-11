# Technical notes

This document is for people who want to understand, verify or extend the patches. All addresses are for the Oppo
UDP-203 on Oppo's v65 firmware (developed and tested on the **RU 65-0131** jailbreak):
- `liblp.so` md5 `e39b358c5b0948933f49fd3099f81114` (identical in all regional v65 firmwares)
- `bdpdrv1` kernel module loaded at `0x7e8d3000`, verified by fingerprint (see below)
- the region-specific player program (`bdpprog.1`, md5 `49b649bdcffe8b611f1b7bbc0d9fa0b1` on RU 65-0131) is not
  patched by the Dolby Vision fix; the subtitle improvements and the factory menu shortcut patch it in RAM

The hardware is a MediaTek MT8581 (4× Cortex-A9) running Linux 3.10.

## Overview

| Part | Target | Patcher | Blob source |
|---|---|---|---|
| MKV Dolby Vision signalling | `liblp.so` inside the running `bdpprog.1` (via `/proc/<pid>/mem`) | `dvhook.sh` | `src/liblp/` |
| MP4: Dolby Vision profile 8, languages, text subtitles, chapters, language list, subtitles in "bad interleave" mode (v1.8.0) | `liblp.so` (same as above) | `dvhook.sh` | `src/liblp/`, `src/liblp/mp4/` |
| Subtitle formats: VobSub colours and position (v1.8.1), PGS together with other formats, PGS clock (v1.9.0) | `liblp.so` (same as above) | `dvhook.sh` | `src/liblp/mp4/` (`mp4.c`, `shims.S`), sites in `src/liblp/mkinstall.py` |
| Text subtitles (v2.2.0, Part 1e); MKV language list, Chinese language codes, forced subtitles with Auto (v2.2.0, Part 1f) | `liblp.so` (same as above) | `dvhook.sh` | `src/liblp/mp4/` |
| Profile 7 decoder fixes | `bdpdrv1` kernel module (via `/dev/mem`) | `p7kel.sh` | `src/kernel/` |
| Black letterbox bars in Dolby Vision (v1.6.0) | `bdpdrv1` kernel module (via `/dev/mem`), one instruction | `src/kernel/bgfix.sh` | none |
| Non-square pixels stretched to 16:9 (v1.7.0) | `bdpdrv1` kernel module (via `/dev/mem`), two branches + a 30-word stub | `src/kernel/sarfix.sh` | `src/kernel/sar.S` |
| 4:3 / 16:9 flag of SD files in Source Direct (v1.9.0) | `bdpdrv1` kernel module (via `/dev/mem`), one call + a 17-word stub | `src/kernel/arflag.sh` | `src/kernel/arflag.S` |
| Dolby Vision left on after playback (v2.0.0) | `bdpdrv1` kernel module (via `/dev/mem`), one instruction + an 18-word stub | `src/kernel/dvexit.sh` | `src/kernel/dvexit.S` |
| MKVs without parameter sets in the hvcC (v1.7.0) | `splitter.ko` kernel module (via `/dev/mem`), one branch + a 16-instruction stub | `src/kernel/hvccfix.sh` | `src/kernel/hvcc.S` |
| Next file hangs after a stopped MP4 with audio (v2.0.1) | `splitter.ko` kernel module (via `/dev/mem`), two instructions | `src/kernel/ftrfix.sh` | none |
| Profile 7 MP4 that stops after a second (v2.0.1) | `splitter.ko` kernel module (via `/dev/mem`), one branch + an 8-instruction stub | `src/kernel/mp4elfix.sh` | `src/kernel/mp4el.S` |
| ALAC decoder of firmware 56/60 (v1.7.0) | `/res/bdpaudec.db` (symlink swapped by the boot wrapper) | `install.sh` builds it | `src/audio/alacdec.bin` |
| Better subtitles | running `bdpprog.1` + `liblp.so` (RU 65-0131 program) | `subs.sh` | `src/subtitles/` |
| Factory menu shortcut | running `bdpprog.1` (RU 65-0131 or jb_overlay V3 program) | `fpage.sh` | `src/factory-menu/` |
| ISO files under Music (v2.2.0, Part 1g) | running `bdpprog.1` (RU 65-0131 program family with the ISO player) | `isomusic.sh` | `src/isomusic/` |
| Setup > Extras page (v2.1.2) | running `bdpprog.1` (RU 65-0131 program family), 64 KiB mapped at `0x01b80000` + 4 code halfwords | `xtmenu.sh` | `src/setupmenu/` |

The patchers are idempotent (`on` when already on does nothing) and reversible (`off`). They verify every patch
site before writing, and they write the code blob before redirecting any call into it.

## Part 1: liblp.so (MKV signalling)

liblp file offset = runtime offset from the library's load base. (In Ghidra, with the default image base, add
0x10000.)

- **Code cave:** the zero padding at the end of the RX segment, `0x6cdc00..0x6ce000`. The blob is 914 bytes of Thumb
  C plus ARM entry shims.
- **State:** 68 bytes of bss slack at `0x757e00`: parser pointer, have/active flags, profile, level, the 24-byte
  `dvcC` record, the 0x1c-byte `MPC_DOVI_INFO_T`, a hit counter and (v1.7.0) the `hvcc` flag at `+0x40`.

| Hook (patched `bl`) | Site | Original target | Purpose |
|---|---|---|---|
| H0 | `0x3c57ec`, `0x3c2ff0` | `CLpMkvParser::mrParseTracks` | forget the previous record at the start of Tracks |
| H1 | `0x3c00d4` | `CLpMkvParser::mrSkip` (element id in r5) | for `BlockAdditionMapping` (0x41E4): read 0x41E7 (type `dvcC`/`dvvC`) and 0x41ED (record), then restore the reader position and skip as usual |
| H2 | `0x3d252c` | `CLpMovieMpcWrapper::mrSetMediaInfo` | pass a filled `MPC_DOVI_INFO_T` instead of NULL (dovi, single, BL, EL, RPU) |
| H3 | `0x3c99a4` | `CLpMovieMpcWrapper::mrSetStreamInfo` | set the video info DV bytes `+0x124..0x129` and profile/level at `+0x12c/+0x12d` |

Accepted streams:
- profile 5 or 8 with BL + RPU and no EL;
- profile 7 with BL + EL + RPU (single track).

The HEVC `CodecPrivate` must be at least 23 bytes. Exactly 23 bytes is an hvcC without parameter-set arrays (the
VPS/SPS/PPS are only in the keyframes, typical of a remux from an `hev1` MP4). Such a file is accepted only when the
`hvcc` flag is set: `dvhook.sh hvcc on`, which `dvmkv.sh` runs only after `hvccfix.sh on` succeeded. With the stock
demuxer, signalling DV for it hard-locks the SoC (see Part 2b).

Pitfalls:
- In `MPC_DOVI_INFO_T`, bytes 8 and 9 are **not** profile/level (they are an ID / VS10 flag) and must stay 0.
  Profile and level belong only in the video info.
- Profile 5 needs the correct profile/level; profile 8.1 tolerates 0.

## Part 1b: liblp.so, MP4 files (v1.8.0)

Same library, same rules (file offset = runtime offset from the load base). Everything below is installed by the
same `dvhook.sh` as Part 1 and switched on and off with it; every code word and data word is checked before it is
written.

**Memory.**

| What | Offset | Size | Notes |
|---|---|---|---|
| Part 1 blob + `dvvC` shims | `0x6cdc00` | 1012 of 0x400 | RX padding |
| MP4 main blob (shims, hooks, ISO 639 table, chapters) | `0x5402fc` | 0xae8 | over `vMPCTestOperation4`, an MPC self-test only called by other self-tests |
| MP4 pre-scan blob | `0x530de8` | 0x9e4 | over `vMPCTestDvdRwdSpeedThr` (self-test thread entry) |
| Scan-type blob (Part 1d) | `0x530490` | 1318 of 0x958 | over `vMPCTestDvdRwdThr` (self-test thread entry, only referenced by `i4MPCTestPlayDvdRwd`) |
| MP4 state | `0x757e80` | 0xe8 | bss slack: parser pointer, languages by track_ID, tx3g mask, language list, skip bitmap, counters |
| MKV language list blob (Part 1f) | `0x53e410` | 0x898 | over `vMPCTestSendSetFileInf2Pipe` (self-test code) |
| MKV language list state | `0x757d00` | 0x40 | bss slack (Part 1f) |
| MP4 Dolby Digital Plus Atmos blob (Part 1f), `mp4_lang` | `0x5410bc` | 1046 of 0x724 | over `vMPCTestOperation6` (MPC self-test; callers: the self-tests `vMPCMpgFilePbTest`, `vMPCAviFilePbTest`, `vMPCTsFilePbTest`) |
| MP4 Atmos state (`struct jc`) | `0x757e60` | 0x10 | bss slack between the short Atmos name (0x757e50, 16) and the MP4 state |

Blob code addresses its own tables as `base + link address` (a plain table read would hit the player program).

**Sites.**

| Site | Stock | Patched | Purpose |
|---|---|---|---|
| `0x42c470`, `0x42eb08` | `cmp r3, r2` (`dvcC`) | `b` shim | `vMP4STSDHandle` read the Dolby Vision record only from `dvcC`; profile 8 files carry it in `dvvC` |
| `0x403f18` | `cmp r1, r2` (hdlr vs `subp`) | `b m_hdlr` | accept the `sbtl` handler as a subtitle track (max 8) |
| `0x4291d4` | `mov r3, #15` (drop) | `b m_stsd` | keep `tx3g` sample entries (stock kept only `stpp` and `mp4s`) |
| `0x3faba8` | `bl vSetExtSubLanguage` | `bl m_lang` | send the audio and subtitle language codes to the menus (PB message 0x42) |
| `0x58a0f0` | `bl mrSpsDecStringByFmtSRT` | `bl m_srt` | turn a tx3g sample into text (strip the 2-byte length and style boxes) and give it an end time |
| `0x4079fc` | `bls 0x407a24` | `b 0x407a24` | bad-interleave rule "audio >= 2 && subtitle >= 2": run the real check instead (see below) |
| `0x408204` | `bhi 0x408238` | `b 0x408238` | bad-interleave rule "> 512 MB && <= 7167999 bit/s": skipped |
| `.data 0x6ee3a4` | `vMP4MOOVHandle` | `m_moov` | reset state, pre-scan the tracks (language list), read Nero chapters from `moov/udta/chpl` |
| `.data 0x6ee2a0` | `vMP4MDHDHandle` | `m_mdhd` | language by track_ID (mdhd v0 and v1; v1 puts it past the 0x28 bytes the box walker reads) |
| `.data 0x6ee2b4` | `vMP4HDLRHandle` | `m_hdlrbox` | leave out the tracks the language list did not choose |
| GOT `0x6e25c0` | `CLpMp4Parser::mrGetStreamInfo` | `m_gsi` | tx3g stream records: UTF-8 text (format 9), video size |

**tx3g timing.** MP4 text samples reach the subtitle decoder with no end time, so a line only blinked. A line given
an end time holds the screen until then and later lines are ignored. `m_srt` uses the start time of the next text
sample already queued in the decoder (ring at decoder `+0xaa8`), else start + 3 s.

**Language list and the 8-track limit.** The parser stores at most 8 audio and 8 subtitle tracks (a 9th subtitle
record overlaps other parser fields, and the demuxer configuration only takes 8). With more, `m_moov` pre-scans the
`trak` boxes (handler, `mdhd` language and duration, `stsd` entry type, `stsz` sample count) and chooses: the
default audio track, then every track of the listed languages in list order, then the rest in file order, leaving
out subtitle tracks of unlisted languages with fewer than 1 sample per 30 s of their duration (forced-only tracks:
after a seek the demuxer reads from the position of their current sample, which can be minutes back). `m_hdlrbox`
then skips the stock handler for the tracks left out, so the parser never registers them.

**Chapters.** The box walker dispatches `chpl` only directly under `moov` and never enters `udta`, where every muxer
writes it. `m_moov` walks `moov`'s children itself and fills the parser's Nero chapter table (+`0xb8c8` version,
+`0xb8cc` count, max 32, +`0xb8d4` start times in 90 kHz, the first forced to 0 like the MKV parser).

**Bad-interleave mode (Oppo's bug, fixed in v1.8.0).** `CLpMp4Parser::fgAllocateTableForBadInterLeaveFile` sets
parser `+0x2991`. With it, `CLpMp4MediaManagerProxy::mrSetCfaParseRange` gives the kernel demuxer (`splitter.ko`
CfaMp4) two parse ranges: the main one with video only (range flag `0x614` = 1) and an audio range (proxy `+0x19c8`,
flag 2) read by a second parser instance. A subtitle range is built at proxy `+0x2388` (flag 4) but never sent (range
count 2, no size or pointer), and the subtitle filter sits on the audio instance whose range has no subtitle part.
The kernel log (`cliprog drv.lpdmx.cfa.mp4.d_l 9`) then shows `disable SPS` on every parse step: MP4 subtitles of
every format (tx3g, VobSub, TTML) never reach the decoder. Dolby Vision files skip the check (parser `+0x6dc8`).
For other files the mode is chosen by:
- a real check: video and audio more than 3 s apart (270000 at 90 kHz) at a chunk, or the first audio chunk more than
  0x280000 bytes from the first video chunk (0x780000 for UHD); a file with more than 199999 video and audio samples
  is never put in the mode;
- two blunt rules: **2 or more audio and 2 or more subtitle tracks** (the log line says so literally), and **files
  over 512 MB with an average bit rate up to 7167999 bit/s**.

The two rules caught most ordinary MP4 films. v1.8.0 skips both (the two branch sites above); the real check still
chooses the mode. Tested: files with the only audio track stored after all the video still get the mode, exactly as
on stock. A second audio track stored as one block at the end of the file is silent in both modes (the audio
parser walks all audio tracks in file order), so the rules did not protect it either.

## Part 1c: liblp.so, subtitle formats (VobSub v1.8.1, PGS v1.9.0)

Same library and rules as Parts 1 and 1b, installed and switched by the same `dvhook.sh`. The code lives in a fourth
blob at `0x53f4c4` (0x7fc bytes, over `vMPCTestOperation1`, an MPC file-playback self-test with the same callers as
`vMPCTestOperation4`); the shared state at `0x757e80` grew to 0x128 bytes (VobSub frame sizes by track_ID, the
`pgmix` flag at `+0xe6`). All of the bugs below are in the stock firmware.

### Who draws subtitles

Three parties are involved:
- **MPC**, liblp's playback controller: a command table `_arMPC1ProcCmdInfo` (`0x724830`) of (command, pointer to 10
  × (state, handler)); states 0 stop, 2 play, 3 pause, 4 backward, 5 backward pause, 6 preload, 8 wait pause,
  9 wait stop. The handler pointers are relocated at load.
- **SPS**, liblp's software subtitle decoder: draws text and VobSub on its own graphics plane
  (`mrSpsEnableScreen` `0x57e790`) and, for format 12 (PGS), drives the player program's Blu-ray PG decoder through
  `TSFile_*` imports (`TsFile_Init/Start/DisplayEnable`, `TSFile_ConsumeData`, `TSFile_TimeExpired`).
- **The player program** (`bdpprog.1`): owns that PG decoder and, in "SP callback" mode, a parser of its own for MKV
  PGS (`pb_parse_sp_mkv_pgs`).

For an MKV the player program always asks for `PB_SP_USE_CALLBACK_FOR_PGS`. At file open
(`CLpMkvMediaManagerProxy::mrMkvSetFileInf`), if the start track is PGS, liblp sets the MPC flag `fgSupportSpFilter`
(ctx `+0x30a8c`): `mrMPC1ProcSetMMedInfCmdInStopSt` then allocates an MPC subtitle stream instead of creating an SPS
(`fgMPCSpInit` `0x520924`, SPS id at ctx `+0x309b4`), and PGS packets go to the player program by callback
(`[MPC] SP DATA AVAILABLE` → `<MKV_PGS>PBMG_SP`). Otherwise an SPS is created. The choice is made once, in the stop
state. The start track is chosen by the subtitle language of the player's setup, not by track order or default flag.

### VobSub palette in MKV (v1.8.1)

| Site | Stock | Patched | Purpose |
|---|---|---|---|
| `0x3bf444` | `bl x_memset` | `nop` | `CLpMkvParser::mrGetVobSubInf` (`0x3bf424`) runs for every subtitle track with CodecPrivate and first clears the file's single palette slot (parser `+0x2e18`, 0x4c bytes; 16 × 4 palette at `+0x2e24`): an ASS track listed after a VobSub track left an all-black palette |
| `0x3e1128` | `cmp r0, #0` | `bl v_vobsw` | in `mrChangeSpStNo` (`0x3e05a8`), after `mrChangeStreamInfo`: if the new track is internal and format 7 (VobSub), send its palette again with `CLpMovieMpcWrapper::mrSetSpPalette` (`0x4ee5e8`, MPC command 0x15). Stock sends it only from `mrMkvSetSpStreamInf`, at open, when the start track is VobSub: a track chosen later kept the old palette (dark green after text) |
| `.data 0x7256b0` + 8k + 4, states 1 to 5, 8, 9 | 0 | `v_pltst` | MPC accepted command 0x15 only in state 0 (`mrMPC1ProcSetSpPltInStopSt` `0x5550c8` → `fgMPCSpSetPlt` → SPS command 0x107) and answered `0xa1000107` while playing. The new entries go through a guard to the same handler; the guard returns without calling it when no SPS exists (SPS id `-1` and ctx `+0x30a75` = 0), where the stock handler asserts |

Data words whose stock value is 0 are a separate list in `dvhook.sh` (`ZSITES`): "0" is also what a not yet relocated
word looks like, so they are written last and restored to 0.

### VobSub frame size in MP4 (v1.8.1, v1.9.0)

The MP4 path gives the SPS VobSub stream records with width and height 0 and mode 2, and the SPS then assumes a
720x576 frame; a 720x480 track is drawn at 5/6 of its height on screen. The size is only in the track header.
`.data 0x6ee354` (MP4 box dispatch table, `tkhd`) points to `m_tkhd`, which reads the box from the file and keeps
width and height; the `hdlr` hook stores them for `subp` tracks by track_ID; `m_gsi` (the `mrGetStreamInfo` hook of
Part 1b) sets the VobSub records (format 1) `r[7]`/`r[8]` to the size and `r[3]` to 1 (up to 480 lines) or 2, as
`CLpMkvParser::vGetSpStrmInf` does for MKV. Since v1.9.0 it does so on **every** call: the parser rewrites the mode
(not the size) later, and v1.8.1 only acted when the size differed, so the subtitles could go back to the 576-line
view. The palette is read by Oppo's code from the `esds` as the binary 16 × 4 YCbCr table MP4Box writes; ffmpeg
stores `.idx` text there, which gives wrong colours (a known limitation).

### PGS after a switch: PES packets (v1.9.0)

After a switch to a PGS track with an SPS running, `mrSpsScmdSpFormat` (`0x574d20`) goes to format 12 and
`mrSpsGetAuTblData` hands every packet to `TSFile_ConsumeData` (`0x582bc4`). The PG decoder parses a packet as one
MPEG PES packet (`00 00 01 BD`, header with PTS and DTS) holding **one** PGS segment, as a transport stream delivers
it. A Matroska block is a whole display set of bare segments (type, 16-bit length, data; no `PG` magic, no time
stamps), so nothing parsed: "segment ignored; is not a PCS".

| Site | Stock | Patched | Purpose |
|---|---|---|---|
| `0x582bc4` | `bl TSFile_ConsumeData` | `bl p_feed` | `pg_feed`: if the packet does not start with a PES start code, copy the block, split it at the segment lengths and give the decoder one packet per segment: a 19-byte PES header (stream id `0xBD`, PTS = DTS = the block's 90 kHz time from packet `+0x18`) chained to the segment as a second fragment (the decoder walks fragment lists). Two heap blocks (`x_mem_alloc`) per display set |
| `0x58abdc` | `push {r4-r6, lr}` | `b p_done` | first instruction of `SpsTsPgDataConsumedCb`: for one of our packets (magic) count down and return; with the last one free the two blocks and continue with the **real** packet, so the SPS releases it exactly once. Other packets pass through |

A transport stream's own PES packets are recognised by their start code and passed on unchanged.

### PGS as the start track with other formats in the file (v1.9.0)

| Site | Stock | Patched | Purpose |
|---|---|---|---|
| `0x3d2370` | `mov r1, #1` | `bl p_mode` | `mrMkvSetFileInf`, start track is PGS: stock selects the callback mode (no SPS). `pg_mode` returns 0 (create the SPS, like any other start track) when the file has a subtitle track of another format (`vGetSpStrmInf` format ≠ 0xc for any of the proxy's `+0x125` tracks) or external subtitles (`u4GetExtSpCount`), and records that in `pgmix`; a PGS-only file returns 1 and keeps the stock path |
| `0x57e36c` | `bne 0x57e380` | `b p_scr` | `mrSpsInitScreenPlane`: stock opens no screen plane when the SPS starts in format 12 (it was written for transport streams), so nothing could be shown, not even text after a switch. With `pgmix` the plane is opened |
| `0x3e0a40` | `b 0x3e07e8` | `b p_same` | `mrChangeSpStNo`: "the same track is set again, it is track 1 and PGS" does a full stream change in stock. The player program sets the start subtitle again after every start and seek; with the SPS in use that restarted the PG decoder and lost the display sets it already held (several seconds of subtitles). With `pgmix` it is treated like any other track |

Everything here is gated on `pgmix`, which `pg_mode` sets at each MKV open and the MP4 open clears.

### PG decoder clock (v1.9.0)

The player program's PG decoder counts in 45 kHz: it halves the PES time stamps, and `TsSpDecoderProxy::SetAtTime`
doubles its timers again for the SPS. But `mrTsSpsDecoder` (`0x58afa0`) calls `TSFile_TimeExpired(when, now)` with
both values in 90 kHz and the proxy passes them on as they are, so after the first timer the decoder believes it is
twice as far into the film: every display set is due on arrival, and its clear follows at once. `mrSpsDcmdPlay`
calls `TSFile_Start(STC)` with the clock from before a seek, which made the read-ahead burst after a seek show and
clear a line immediately. Stock never showed any of this, because this path drew nothing for MKV.

| Site | Stock | Patched | Purpose |
|---|---|---|---|
| `0x58affc` | `bl TSFile_TimeExpired` | `bl p_texp` | halve `when` (r0:r1) and `now` (r2:r3), then tail-call |
| `0x573908` | `bl TSFile_Start` | `bl p_start` | start the PG decoder's clock at 0, so every display set gets a timer and only the per-set check decides |

These two sites are not gated: they are only reached when an SPS feeds the PG decoder. For transport-stream PGS the
test file behaved the same before and after (PGS from about 20 s after the start, as on stock).

**What is left.** A seek into the middle of a line does not show that line (the display set is before the seek
point); the line after it is on time.

**Testing.** An offline simulation (an ARM emulator running the stubs against the library image) covers every stub: `v_vobsw`, `v_pltst`,
`m_tkhd`, `pg_feed`/`pg_done` (packet layout, counts, release of the real packet, pass-through of PES input),
`pg_mode`, `p_same`, `p_scr`, `p_texp`, `p_start`: 84 checks. On the player, a console log with every debug module
of the player program on shows the PG decoder's own messages; the pictures were checked with the TV's screen
capture of the HDMI input.

## Part 1d: liblp.so, progressive or interlaced (option `native_25p`, v2.0.2)

**The gap.** `MPCVidElmStrmInf` (0x140 bytes, handed to the MPC with `mrSetStreamInfo`) has a scan type at `+0x2c`:
0 unknown, 1 progressive, 2 interlaced. The Blu-ray path sets it. `CLpMkvParser::vGetVidStrmInf` and
`CLpMp4Parser::mrGetStreamInfo` never write it. The player program copies it to its source description
(`0x13425ac` in the RU program, `+0x34`) and decides in `FUN_007cc254`: scan known and not 24 fps and below
2000x1200 -> use it; unknown -> "interlaced" when the rate is 25, 29.97 or 30 and the picture is below 2000x1200,
else progressive. An interlaced source gets twice the rate. Forcing the field to 1 or 2 in a test build switched a
1080p25 MKV between 25 and 50 Hz, with no change in the program.

**Reading it.** New code in a fourth self-test function, `vMPCTestDvdRwdThr` (`0x530490`, 0x958 bytes; blob
`mp4d.bin`, section `.cave5` of the MP4 ELF, 1318 bytes):

- `avc_prog(avcC)`: takes the first SPS of the record, removes the emulation-prevention bytes (up to 192 bytes) and
  walks it to `frame_mbs_only_flag`: profile/level, `seq_parameter_set_id`, for the High-family profiles the chroma
  format, bit depths and scaling lists, then frame-number and picture-order fields, reference frames, width and
  height. Running out of bits, or an SPS count of 0, gives "unknown".
- `hevc_prog(hvcC)`: byte 6 of the record, `general_progressive_source_flag` set and
  `general_interlaced_source_flag` clear.

Only "progressive" is ever reported. Interlaced, a field-coded H.264 stream with progressive content, MPEG-2, VC-1
and anything unreadable stay "unknown" and get the program's stock guess, so nothing that played at 50 / 60 Hz for
a good reason changes.

**MKV.** `CLpMkvParser::mrParseTrackEntry` reads every track's CodecPrivate into a buffer (`sl`, length at
`[sp, #0x20]`) and, for a video track, takes profile and level from it: `V_MPEG4/ISO/AVC` at `0x3c0450`, HEVC at
`0x3c04ac`. In each block one `mov r3, #1` (`0x3c0468`, `0x3c04c4`) becomes a `bl` to a shim (`k_avc`, `k_hevc`)
that calls the reader and does the `mov`. The result and the parser pointer go to dvhook's state (`+0x41 prog`,
`+0x44 progp`); `dv_clear` (start of every Tracks element) forgets it. `dv_decide` (H2) copies it to `vprog` when
the parser is the one being played and the switch `scanon` (`+0x42`) is set, and `dv_vinfo` (H3) writes `+0x2c = 1`
when the height (`+0x18`) is 720 or more.

**MP4.** The moov pre-scan (`mp4_moov`) calls `vid_trak` for each trak until one answers: `mdia/hdlr` = `vide`,
then `minf/stbl/stsd`, up to 0x1c0 bytes of it, the boxes after the 78-byte visual sample entry, `avcC` or `hvcC`.
It runs only with the switch on. `mp4_gsi` (after `mrGetStreamInfo`) writes `+0x2c` of the parser's video record
(`parser + 0x7400`): 1 for progressive and 720 lines or more, else 0.

**The switch.** `dvhook.sh scan on|off` writes `scanon`. `dvmkv.sh` runs `scan on` after `dvhook.sh on` when
`vidopt.sh get native_25p` answers `on`. With the switch off the hooks still read the headers but nothing is passed
on. SD is left out on purpose: a 576p25 file flagged progressive would be sent in Source Direct at a rate HDMI has
no 576-line mode for.

## Part 1e: liblp.so, text subtitles (v2.2.0)

Two text paths exist. **Embedded** text (MKV `S_TEXT/UTF8` and `S_TEXT/ASS`, MP4 `tx3g`) goes through the subtitle
decoder: `mrSpsDecTextStringByFormat` → `mrSpsDecStringByFmtSRT` / `...ASS` (the ASS one skips the 8 commas) →
`mrSpsUpdateDecBufByTextString` → `mrSpsFillShowDataInfo` (tags and lines) → `mrSpsRenderTextOnSurf` →
`c_utext_render_textbox` (exported by the player program). **External** files are parsed in liblp (`CLpSp*Parser`)
but drawn by the player program's DivX subtitle code with plain string drawing (no per-segment style): only the
encoding can be fixed in liblp.

Code: `src/liblp/mp4/mp4.c` (section `.subtext` in `vMPCMpgFilePbTest` 0x542360, 0x9fc bytes; `.subtx3g` in
`vMPCTestPauseWithAThr` 0x53276c, 0x810 bytes; both MPC self-test code reachable only from other self-tests), shims
in `src/liblp/mp4/shims.S`, sites in `src/liblp/mkinstall.py`.

| Site (runtime VA) | Was | Now |
|---|---|---|
| 0x58a0f0 `bl mrSpsDecStringByFmtSRT` | | `m_srt` → `txt_srt`: `mp4_srt` (tx3g sample), `tx3g_styl` (style boxes → `<b> <i> <u>`, rewritten in place into the sample, whose `styl` box leaves room), `txt_dec` |
| 0x58a0fc `bl mrSpsDecStringByFmtASS` | | `m_ass` → `txt_dec` |
| `txt_dec` | | `txt_fix` (keep `<b> <i> <u>` in lower case, `<br>` → LF, drop other `<tags>`; `{\...}`: `\i \b \u` 0/1 → tags, `\an7-9` / SSA `\a5-7` → top, rest dropped; never longer than the input), then `txt_wrap` (balanced lines at spaces; width 2 for East Asian wide characters; limit = 2 × box width / font size + 2 = 49 at 1520 / 66, or `dvhook.sh wrap N`) |
| 0x57fdfc `bl mrSpsRenderTextOnSurf` | | `m_rend` → `txt_rend`: box height (decoder +0x9d40, 280) at least 600, growing upwards (bottom +0x9d38 kept); a top line: bottom = height + (1080 - the bottom box's end), so Subtitle Shift applies in reverse, vertical alignment (+0x9d54) 1 = top (3 = bottom). Tagged lines and segments have only their tags' style (2 / 4 / 8): the menu's plain-text style from 0x584008 (edges, 0x20 and up) is OR-ed in |
| 0x584e18 `bls` | `{...}` deleted | `b`: not deleted (`txt_fix` handles `{\...}`; literal braces stay) |
| 0x583b48, 0x583ba4 `mov r1, #0x7c` (pipe) | a pipe is a line break | `#0xff` (never in UTF-8) |
| 0x584f0c `cmp ip, #200` | lines over 200 bytes rejected | `#1000` |
| 0x585fcc `bls`; 0x5858a4, 0x585c14 `cmp, #54` | wraps after 54 bytes (single-line non-UTF-8 lines; styled segments) | off (`b`; `#1000`) |
| 0x5839e0, 0x583a80, 0x583b04, 0x583b80 (tag finder), 0x584f44 / 0x584f50, 0x585ad0 / 0x585ae0, 0x585f78 / 0x585f84 (fill) | 3 lines | 4 lines; line array (0x14 per line) 0x3c → 0x50 at 0x584f7c / 0x584ff0 |
| GOT 0x6eb8dc `CLpSpParser::vAnalyzeFileFormat` | BOM only: EF BB BF → 3 (UTF-8), FF FE → 2, FE FF → 1, else 0 = menu code page | `x_anal` → original, then `ext_utf8`: type 0 + valid UTF-8 with a non-ASCII character in the parser's read buffer (`**GOT 0x6ecbfc`, size `u4GetSpParserBufSize`) → 3 |

Decoder fields used (default style): x +0x9d34 (200), bottom +0x9d38 (990), width +0x9d3c (1520), height +0x9d40
(280), font size +0x9d44 (66), line height +0x9d48 (72), horizontal alignment +0x9d50 (2 = centre). Style bits of a
segment: 2 italic, 4 bold, 8 underline. State: `struct st` +0x134 (top, wrap width, counters, last decoder).

**Font.** The player loads one font for menus and subtitles by OSD language (player program `FUN_007a60f8`): Chinese →
`font_sub.bin`, Japanese → `font_jp.bin`, Russian → `font_rus.bin`, others → `font.bin` (a 12-byte header: u32 LE 1,
u32 LE 8, u32 BE length, then TrueType). `src/subtitles/mkfont.py` builds the shipped `font.bin` from the player's own
`font.bin` and `font_sub.bin`: ő ű Ő Ű from ó ú Ó Ú with the acute contour doubled, ș ț Ș Ț mapped to the cedilla
glyphs, the 2,027 Big5 level-1 characters missing from `font.bin` copied from `font_sub.bin` (scaled from 256 to
1024 units per em and matched on a shared character), and since v2.4.1 ď ť ľ Ľ rebuilt with the apostrophe-like
caron (the font's `quoteright` at 0.8, right of the stem's top at ascender / cap height; the font had a full caron
above them). The original timestamps are kept, so the same inputs give the same file. The boot wrapper swaps it into
`/res` when its md5 matches (`6b363141...`).

**Chinese menu font (v2.4.5).** In the player's `font_sub.bin` (md5 `f67fafba...`) two glyphs have an extra contour
with no area: 核 U+6838 a flat 9-point line at y -34, x 186-207 (256 units per em), under the bottom right stroke;
獛 U+735B a vertical 7-point line at x 255, y 70-190. Common renderers (FreeType) draw nothing for it; the player's
rasterizer draws a 1-pixel line (seen under every 核 on the TV with a Chinese menu language, subtitles and menus).
No other glyph of `font_sub.bin`, `font_jp.bin`, `font_rus.bin` or the shipped `font.bin` has such a line (only
1-point contours and 2-unit ones in three Hangul glyphs, too small to show). `src/subtitles/mkfontsub.py` removes the
two contours: each glyph is rewritten in its own place (shorter, zero padding up to the next glyph), so the file
length and `loca` stay; the glyf table checksum and `head.checkSumAdjustment` are updated. It writes only the changed
ranges (`font_sub.patch`, 828 bytes: 2200800:340, 3203944:480, 156:4, 336:4). `install.sh` copies the player's file,
writes the ranges with `dd` and keeps it only when the md5 is `d9bb8259...`; the boot wrapper links it into `/res`
like `font.bin`. Checked on the studio 203 with Simplified Chinese menus: 核 without the line in subtitles, menus
unchanged.

## Part 1g: player program, ISO files under Music (v2.2.0)

`libplb` classes files by extension (table 0x11dd124, 0x53 entries of 20 bytes; class 2 audio, 4 photo, 8 video; type
0x53 = ISO at 0x11dd728). The jailbreak sets the ISO class to 8. A folder node (+0x78 file list, record +0 class, +0x24
name, +0x20 next; counts +8 audio, +10 video) keeps the class each file had when the folder was scanned, and sorts by exact class, so
0xA does not work: the file would be dropped. `isomusic.sh` sets the ISO class word, and the records and counts of the opened
folder, to 2 for a Music list and to 8 otherwise, at two places: `_plb_set_current_dir_folder` 0x161f34 `bl _plb_lock`
(the player's browser; class in r6, node at `[sp,#16]`) and `_plb_get_media_file_info` 0x160cee (phone apps; class mask
r7, filter flag sl). The browser's sorted list is built per class, so an ISO is in both. The code is in four wrapper
functions turned into tail jumps (0x156224, 0x15624c, 0x156288, 0x1562ba). Opening an ISO goes by type (jailbreak
0x1c02d78), not by class.

## Part 1f: liblp.so, MKV language list and forced subtitles (v2.2.0)

`CLpMkvParser::mrParseTrackEntry` stores a track only at the end of its TrackEntry: audio records 0xa0 each at
`[parser+0x2e00] + 400` (count byte +0x34, at most 10: `cmp r1, #9`), subtitle records 0x70 each at `+2000` (count
+0x36, at most 32: `cmp r2, #31`); more are dropped (that path returns without freeing the name and CodecPrivate).
It reads TrackNumber, type, CodecID, FlagDefault (audio: default index +0x35), Language (3 bytes, record +0x88 /
+0x38), Name and CodecPrivate, but not FlagForced (0x55AA) or LanguageIETF (0x22B59D). `mrParseTrackAudio`, run for
the Audio element before the track is stored, set the count to 9 when it was more than 9 and then wrote sample rate
and channels into record [count]: every audio track past the 10th overwrote the 10th record, and the file's last
audio track ended up as the 10th. The proxy copies the records in `mrGetParserResult` (vtable +0x10).

Code: `src/liblp/mp4/mp4.c` (`mkv_scan`, `mkv_keep`, `mkv_start`, `mkv_chg`; section `.langsel` in
`vMPCTestSendSetFileInf2Pipe` 0x53e410, 0x898 bytes, called only from the self-test thread
`vMPCTestPauseWithA2PipeThr`; the BCP 47 and ISO 639 helpers are in `.subtx3g`), shims `k_tracks`, `k_aud`, `k_sub`,
`k_start`, `m_chgsp` in `src/liblp/mp4/shims.S`. State `struct ml` at 0x757d00 (bss slack between the end of .bss,
0x757cd4, and dvhook's state at 0x757e00): parser, track numbers left out and forced (bit per number < 128), forced
subtitle records, counters, the last Subtitle Language value. `dvhook.sh mkv` prints it.

| Site (runtime VA) | Was | Now |
|---|---|---|
| 0x3c57ec, 0x3c2ff0 `bl mrParseTracks` (r2:r3 = Tracks size) | dvhook H0 | `k_tracks` → `mkv_scan`, then H0: the Tracks element is read ahead in one piece (`x_mem_alloc`, at most 64 KB; `CLpMkvParser::mrMkvReadDataFromBuffer` 0x3b3a40 at the parser's position +0x21f8), parsed with Matroska defaults (Language `eng`, FlagDefault 1); afterwards +0x21f8 is restored and +0x2944 (bytes left in the read buffer) set to 0 so the parser refills from there. With a language list and more than 10 audio / 32 subtitle tracks the tracks are chosen as in the MP4 pre-scan (forced tracks of unlisted languages left out first) |
| 0x3c0578 `cmp r1, #9`, 0x3c0920 `cmp r2, #31` | count checks | `b k_aud` / `b k_sub` → `mkv_keep` (TrackNumber at `[sp,#72]`, parser r6): left out → `b 0x3c0a64` (the unknown-type path, which frees the track's allocations); kept → the compare, back. Subtitle records of forced tracks are noted by index |
| 0x3b68e4 `bls` (`mrParseTrackAudio`) | count > 9 → set to 9, write record 9 | `b`: count stays, the record pointer is 0 and nothing is written |
| 0x3bac6c `mov r0, #11` (`CLpMkvParser::eMapPBAudioCodec`, `A_TRUEHD`; r5 parser, r6 record) | PB code 0xb, named "MLP" | `bl k_thd` → `mkv_thd`: 0x1a ("Dolby TrueHD") or, for a track `thd_scan` found Atmos in, 8 (SDDS). Both give decoder control 0 in `eMapAudioCodec2Ctrl` (the decoder type comes from `eMapMpcAudDecType`); the code goes to the menus (messages 0x43, 0x6e) and the file query |
| player program: pointers to "SDDS" at 0x7d99dc, 0x7da328, 0x7df664 (front display), 0x8f4300 (`FUN_008f4100`, audio text), 0xa72e50 (IP control or front display, not told apart); 0x100f7a0 = entry 8 of the long-press Info panel's table (0x100f780, by code), a filler "LPCM"; `osdmsg.bin` string 936 in the RAM table 0x1a55cd4 (12 pointers, the info bar and audio menu) | "SDDS" | "Dolby Atmos" (ASCII at liblp 0x757cd8, UTF-16 at 0x757ce4, bss slack); written by `dvhook.sh on` only after the program check and when each word still holds its stock value; string 936's pointers are saved to `/tmp/dvhook-s936.bin` for `off` |
| 0x4e7fb4 `bl mrMapPBACodeMode` (`CLpMpcWrapper::vMsgAElmStrmCallback`: the audio the decoder reports, the long-press Info panel) | decoder type 6 = 0xb, "MLP" | `k_aelm` → `mkv_aelm`: while an MKV plays on this wrapper, `mkv_thd` of its current audio record |
| MKV proxy vtable: `mrStop` 0x6de630, `mrUnInit` 0x6de614, destructor 0x6de608 + GOT 0x6ead24 | | `k_stop`, `k_uninit`, `k_dtor` → `mkv_dtor`: forget the proxy `mkv_start` noted (it is not destroyed on stop), so that nothing but a playing MKV is renamed. DVD-Audio MLP not tested |
| 0x3d68f8 `bl mrMkvSetStreamInf` (`mrOnStateSettingFileInfo`) | | `k_start` → `mkv_start`: reads Subtitle Language and the OSD language from the player program (`a_cfg_get_subtitlelanguage` 0x7ba644 / `a_cfg_get_osdlanguage` 0x7ba3b8, Thumb, acfg items 0x3a / 0x37; values are indexes of the 10-byte ISO 639 table at 0x1252068, entry = index, index, 3 letters, 2 letters, `_`; English 0x7e, Off 0x1e4, Auto 0x1e5, OSD Traditional Chinese 0x1e6). `dvhook.sh on` stores these three addresses only after checking 16 bytes of each getter and the English entry (one line per player program in `dvhook.sh`, `src/porting/findnames.py`); otherwise the start stays stock. Armed with Auto, or with `forced_subs` and a language |
| vtable 0x6de654 `CLpMkvMediaManagerProxy::mrChangeSpStNo` | | `m_chgsp` → `mkv_chg`: when armed, the first call that switches a subtitle on (`PB_SPSTN_PARAM_T` +4 number, +5 on) is changed. Target language: Subtitle Language, for Auto the OSD language (Chinese menus: Simplified `zs`, 0x1e6 Traditional `zt`). Track keys come from the read-ahead (by track number, record → number noted in `mkv_keep`; `LanguageIETF` included), else the record's language. Exact key first, then any Chinese. `forced_subs` on: only FlagForced tracks, none → +5 = 0. Off (Auto only): the Default flag preferred, else the first match, else the player's choice |

**Atmos.** `mkv_scan` notes `A_TRUEHD` tracks; with any, `thd_scan` walks the Segment from the end of Tracks to the
first Cluster (element headers only) and through its children by position (at most 200; a BlockGroup is entered),
reading 96 bytes of each SimpleBlock / Block of a TrueHD track: the first major sync (`F8 72 6F BA`, signature
`B7 52` at +8) gives the number of substreams (+16, high nibble) and substream_info (+17); 4 substreams and bit 7
(16-channel presentation) = Atmos, kept as a bit per track number. The parser's read position is restored afterwards.

**v2.3.0.** The same walk looks at `A_EAC3` tracks: `ddp_joc` (section `.ddp` in `vMPCTestPlayVcdThr` 0x52d25c, 0x41c bytes)
reads the first syncframe's bit stream information up to `addbsi`; its extension type A flag = JOC = Atmos (laced blocks: the
frame is searched behind the lace sizes). Code 8 for them too, from 0x3bac44 `mov r0, #6`. Its name is in our memory (ASCII
0x757cd8 long, 0x757e50 short for the front display and IP control, UTF-16 0x757fc8) and `atmos_names` sets it for each
file. 0x3c0894 `strbeq` (three, no Language element: language left empty) -> `bleq k_alang`: "eng".

**Both kinds of Atmos in one file: a 2nd code, 0xe (HDCD).** Code 8 has one name per file (`atmos_names` w = 3 gave
"Dolby Atmos" to both). With TrueHD Atmos and DD+ Atmos tracks in one file, `mkv_scan` sets bit 1 of `struct ml` +0xfd
(`hd`; bit 0 = armed by `dvhook.sh`), code 8 is named for TrueHD and `mkv_thd` returns 0xe for the DD+ Atmos tracks
(also through `mkv_aelm`, the long-press panel). 0xe is HDCD's code: the audio-name switch at 0x8f4100 (`tbb` on
code - 2) maps it to "HDCD"; `eMapAudioCodec2Ctrl` (liblp 0x4ca59c) gives it decoder control 0 like 6, 8 and 0x1a, and
the program's other 7 pointers to "HDCD" (0x10a45db, inside "DISC_TYPE_HDCD") are disc-type texts, not audio codes.
Tested: DD+ Atmos as 0xe plays as a bitstream (the receiver showed Dolby Atmos). HDCD CDs play while liblp is unloaded,
so the names cannot live in liblp: they are a 0x180-byte block in the player program's RWX `.text1` at 0x1c07580
(between the DLNA ISO hook's data, which ends at 0x1c074e4, and `rowstub` at 0x1c07700): the texts in use, the stock
texts, the Atmos texts (0x80 each: "HDNM", long ASCII +4, short +0x20, info panel +0x30, UTF-16 +0x44). The program's 5
generic name functions' pointers to "HDCD" (next to the SDDS ones; RU 0x7d99f0, 0x7da33c, 0x7df678, 0xa72e64 short,
0x8f4314 long), the long-press panel's slot 0xe (0x100f7b8, "LPCM" filler -> +0x30) and osdmsg string 743 ("HDCD" in
all 12 languages; the info bar and audio menu; the stock pointers are kept in `/tmp/dvhook-sHD.bin`) point at the
block in use. `hd_set` (main blob) copies the Atmos texts in at `mkv_start` of such a file and the stock texts back
at `mkv_dtor` of the playing proxy (stop, end, destroy), so an HDCD CD always reads "HDCD" / "LPCM", also with liblp
gone or after `dvhook.sh off`. The 6 places per program follow the SDDS ones in each `PLAY` line (porting: the first
pointer to a "HDCD" string after each SDDS pointer; the panel's slot 0xe = slot 8 + 0x18). `dvhook.sh on` arms code
0xe only with `.text1` mapped, the block zero or ours, every place stock or ours and string 743 "HDCD" in all 12
languages; else it says "one name for both kinds" and both stay "Dolby Atmos" (stock programs without `.text1`).

**MP4: Dolby Digital Plus Atmos.** The MP4 parser (`vMP4STSDHandle`) stores MPC audio type 0x15 for an `ec-3` sample
entry and never reads its `dec3`; the proxy turns the type into PB code 0x14 ("Dolby Digital Plus") through its table
0x635d20. The `dec3` (EC3SpecificBox, ETSI TS 102 366 F.6) ends, after the substream entries (3 bytes each, 4 with
dependent substreams), with an optional byte whose bit 0 is `flag_ec3_extension_type_a` (JOC) and the complexity index:
Atmos tracks of the test files have it (`01 10`), plain 5.1 has neither byte; no byte = not Atmos (no syncframe check).
Code: section `.mp4atm` of the MP4 ELF (`mp4j.bin`, in `vMPCTestOperation6` 0x5410bc, 0x724 bytes; `mp4_lang` moved there
too, the main blob was full), state `struct jc` at 0x757e60 (parser, moov count, playing proxy, bit per audio index,
counters; `dvhook.sh atmos` prints it and code 8's names).

| Site | Was | Now |
|---|---|---|
| 0x42fce4 `mov r3, #15` (`vMP4STSDHandle`, after `ec-3` stored type 0x15; r4 parser, `[sp,#0x50]` u64 stsd position + 4) | next state | `b m_ec3` → `mp4_ec3`: the first entry (stsd + 16; sound description 0x24 bytes, QuickTime v1 +16, v2 +36), its `dec3` child read with `mrAsyncTxData2Buf` (the pre-scan's `child`, at most 12 reads); JOC → bit (audio index = count - 1, < 8) and `atmos_names(2)` ("Dolby DD+ Atmos" / "DD+ Atmos"). The bits hold for the parser and moov count (`struct st` hits[0]) they were found with |
| 0x3e95c4 `str r5, [sp, #0x14]` (`CLpMp4MediaManagerProxy::mrUpdateAudDecType`: code of message 0x43 for the track playing; r4 proxy, r7 index) | 0x14 | `b m_aud` → `mp4_aud`: 8 for an Atmos track (only with `fn_sub`, as `mkv_thd`); notes the proxy and whether its track is Atmos. r5 stays 0x14 (the DD+-only message 0xb4 before it is unchanged) |
| `mp4_lang` (menu rows, message 0x43 per track) | 0x14 | the same `mp4_ddp` |
| `k_aelm` (0x4e7fb4, long-press Info panel) | `mkv_aelm` | `mp4_aelm`: `mkv_aelm`, then decoder codes 6, 7, 0x14, 0x18 → 8 while the noted MP4 proxy plays an Atmos track on this wrapper (+0x80) |
| MP4 proxy vtable `mrStop` 0x6de790, `mrUnInit` 0x6de774, destructor 0x6de768 + GOT 0x6eba1c | | `m4_stop`, `m4_uninit`, `m4_dtor` → `mp4_fgt`: forget the noted proxy |

An MP4 has no TrueHD (the parser knows no `mlpa`), so code 0xe is never needed. Like MKV, parsing another file with
DD+ Atmos or TrueHD Atmos while one plays would rename code 8 for both (not expected during playback; not tested).

**IP control audio names (QAT).** The answer's codec comes from the program's short name function (RU 0xa72b64; switch
on code - 2 at 0xa72d24, table 0xa72d28): it has no case for 6 / 7 (Dolby Digital Plus as MKV and discs code it; MP4's
0x14 says "DDP") nor for 0x1a (Dolby TrueHD), so plain DD+ and TrueHD in MKV answered with an empty codec. `dvhook.sh on`
points 6 and 7 at the "DDP" case and 0x1a at the "MP3" case, whose `ldr r1, [pc]; b` (0xa72d78) becomes `ldr.w pc` through
its literal (0xa72e54), which then holds `src/liblp/qatstub.S` in `.text1` at 0x1c07500 ("QATN", 39 bytes): "TrueHD" for
0x1a, else "MP3", back to the case's `strcat` (0xa72dc4). In the program, not liblp: it answers while a disc plays.
Only where all these bytes are as in RU-jb (RU and USA jailbreaks, jb_overlay V3); `off` puts them back.

**MP4: every audio track's codec in the menu.** The MP4 proxy sends message 0x43 (codec of a track: `{1, number, code}`)
only for the track playing (`mrUpdateAudDecType` 0x3e9400), so the audio menu named no other track (AC-3 beside AAC, DD+
Atmos beside DD+, ...) until it was selected; the MKV proxy sends it for all (`vSendFileInfMsg`). `mp4_lang` now sends it
for each audio track: the parser's MPC audio type (+0x29c0, 4 bytes per track: 'ac-3' 2, 'ec-3' 0x15, ...) through the
proxy's own table (0x635d20 = code 5, 0x14, ...); type 8 (its code depends on the stream) and code 1 are left out.
Subtitle menu rows: player program 0xa93b88 (RU; one address per program in `ROWS`, 22 bytes and the string table literal
checked) where a row's text gets its final " ": jump to `r_row` -> `sub_row`, which appends the CodecID's format and osdmsg
string 1058 ("Forced", translated) while an MKV plays.

The start choice is the player program's, not liblp's: the stream setup leaves subtitles off (0xdf answer 0), then
the program calls `mrChangeSpStNo` twice (number 0 off, then a number on). With Auto it always takes number 1, the
file's first subtitle track (checked with a file whose first track is French: stock showed French with English menus). MKV `LanguageIETF` and MP4
`elng` (Apple, in `mdia`, read by the MP4 pre-scan for Chinese tracks) give the selection keys `zs` (Hans, CN, SG) and
`zt` (Hant, TW, HK, MO); `dvhook.sh langs` turns `zh`, `zh-cn` into `zs` and `zh-tw` into `zt`, `chi` stays `zh`
(Chinese tracks without a tag). The menus still get the plain language codes.

## Part 1h: liblp.so — MKV open/index walk skip (`fast_mkv`, v2.4.5)

Opening an MKV file re-ran `mrMkvReadSegment`'s per-cluster walk on **every** open, long after the MKV index (the
Cues) had been built: the walk went over the clusters again, and behind it the per-codec cluster block scans
re-derived the `hvcC` / `avcC` codec private data that the file's TrackEntry already carries. A big 4K Dolby Vision
MKV spent 20-30 s at "loading" on this. Three RAM patches cut it, armed together as one group by
`dvhook.sh fast on` (the `fast_mkv` option, on by default; `fast_mkv = off` puts the stock way back, also on a
player where the page is already open: `dvhook.sh fast off` restores all four places). The stubs are raw ARM code
held in `mkinstall.py` (no build inputs; every branch PC-relative, so they work at any address liblp.so is loaded
at, also when the relp watcher re-applies them after a disc play). They sit in liblp's own code padding, which is
all zeros in the file:

| Place | Stock | Patch |
|---|---|---|
| site `0x3c64c4` | `add r0, sp, #0x78` | `b 0x10144` |
| site `0x3c64e0` | `bl 0x14d2e8` (avcC cluster block scan) | `bl 0x101ac` |
| site `0x3c6a04` | `bl 0x162ff0` (hvcC cluster block scan) | `bl 0x101c8` |
| site `0x3c62d0`, 8 bytes | `mov r2, #0; mov r3, #0` | `strd r2, r3, [r3, #0x60]; nop` |

**Walk-exit trampoline (`0x10144`, 100 bytes).** The site stands before the walk call: its two original
instructions (`add r0, sp, #0x78`; `strb r2, [sp, #0xd0]`), then `bl 0x3b3c04` (the walk) and `b 0x3c550c` (past
it). The trampoline reads the parser's state (`ldrb` at `[r3, #0x37]` and `[r3, #0x105]`, both must be 1: the index
is built) and, when it is, stores zeros to the walk's output words (`[sp, #0x78]`, `[sp, #0x7c]`) and branches
straight to `0x3c550c`: the walk never runs. When a flag is not set it runs the site's original two instructions
and the `bl 0x3b3c04` itself (a copy at the end of the stub, branch-verified against the site) and continues at
`0x3c550c`, so the stock path is byte-for-byte the stock one. The stub's own branches all point inside the stub or
at the site's two known targets (`0x3b3c04`, `0x3c550c`), and `mkinstall.py` re-encodes and re-checks the site's
branch (must land exactly on `0x10144`).

**Codec-info stubs (`0x101ac` / `0x101c8`, 24 bytes each).** The two `bl` sites call the per-codec cluster block
scans (H.264 at `0x14d2e8`, H.265 at `0x162ff0`). The stubs set the parser's codec-private-parsed flag
(`[r3, #0x102]` for H.264, `[r3, #0x103]` for H.265), return 0 in `r0` and end with `bx lr`: the codec info comes
from the file's own `hvcC` / `avcC`, which the parser already read, and no cluster block is scanned.

**MKA cues position (`0x3c62d0`).** The stock code zeroed the `r2`/`r3` pair that carries the cues position, so an
MKA (Matroska audio) file had no cues position and could not use its index. The one 8-byte write puts a
`strd r2, r3, [r3, #0x60]` (the pair stored where it belongs) in the place of the two zeroing `mov`s, with a `nop`
behind it.

In `dvhook.sh` the group has its own state machine (`fmstate`/`fmon`/`fmoff`), independent of the Dolby Vision
patch state: three stub caves (zeros-or-ours before a write, read back after it), three 4-byte sites and one 8-byte
site, each read back after the write; `fmstate` reports `ok` / `on` / unexpected (and aborts the group on anything
unexpected, the same model as `state`). `dvmkv.sh` runs `fast on`/`fast off` per the `fast_mkv` option in
`lp_opts`, which runs at boot and again whenever the relp watcher has re-loaded liblp.so; `restore` (the full
`off`) includes the group, so `fast_mkv` never survives a `dvhook.sh off`.

## Part 2: bdpdrv1 (profile 7)

### Firmware facts that matter

- In single-stream DV mode (`DOVI_[1]_SINGLE_[1]_BL_[1]_EL_[1]_RPU_[1]`) the MKV splitter (`splitter.ko`, PSR video
  filter) or the TS demux writes the interleaved stream into **one** video FIFO and builds two access-unit tables.
- The VDEC decodes:
  - **ESID 0** = BL + RPU: 3840×2160, dual-core (VLD0+VLD1) plus a look-ahead engine on ESID 7;
  - **ESID 1** = EL: 1920×1080 on VLD1.
- The software start-code reader (`u4VDEC_HAL_H265_GetStartCode_PicStart`) strips the NAL-62/63 wrapper
  (`(v & 0xfdff) == 0x7c01`). It also skips VCL NALs with `first_slice_segment_in_pic_flag = 0`. The hardware slice
  finder sees the raw bytes.
- The ESM (elementary stream manager) handle table is at `0x7ee41cac`. A handle points to a fifo struct
  `{sa, ea, rd, wr}`. The VDEC's per-ESID handle is at `0x7ee6e690 + 8 + esid*0x14 + 0xc` (from `VDec_Update_Esm`).
  BL and EL use **different handles and fifo structs over the same memory**.
- The video FIFO ring is 8 MB, but the barrel-shifter struct passed to the hardware describes a 12 MB window.
- VDP0 is the main (BL) video plane and VDP1 the second plane, used for the DV EL. The plane state is at
  `*(0x7ee3cb60 + 0x34) + id*0x880 + 0x118`; 2 means shown.
- `u4VDP_AssignSyncCtrl` assigns the AV-sync controller per plane. MKV with audio assigns it to VDP1 only.

### Driver fingerprint

`p7kel.sh check` (also run by the installer) reads these words through `/dev/mem` and refuses on any mismatch:

| Address | Expected | What |
|---|---|---|
| `0x7ea9c7b8`, `0x7e9fa2e0`, `0x7eaac9a0`, `0x7e9c0c4c` | original code | instruction after each hook point |
| `0x7e9a3f40` | `020050e3` | `VDP_SetEnable` entry |
| `0x7eb5bc94` | `70402de9` | `DOVI_CleanDCacheRange` entry |
| `0x7eb22120`, `0x7eb207c8` | `f04f2de9` | `i4VDecH265SPSPsr`, `vH265PreParseSPS` entries |
| `0x7eb26da0`, `0x7eb215d0` | original code | instruction after the two SPS hooks |
| `0x7eac868c`, `0x7eac8950`, `0x7eac8958` | original code | `fgVDecInitProc`: r4 = stream info, `movw r3,#0x4c94`, return point |
| `0x7eb26934`, `0x7eb26938`, `0x7eb2693c`, `0x7eb26974` | original code | `i4H265_Parse_Syntax_Proc`: r4/r6/r5 set-up, return point |
| `0x7ea9300c` | `08402de9` | `vVDecResetMultiCore` entry |
| `0x7e9b60d0` | original code | `VDPCheckFirstPicPts` after the hooked print |
| `0x7e9be544`, `0x7e9be570`, `0x7e9be5a8` | original code | `_VdpGetNextDisp`: r4 = VDP0, difference at `sp+0x110`, return point |
| `0x7eabb860`, `0x7eabb874`, `0x7eabb884` | original code | `fgVDecRetrieveEsIsPic`: r6 = stream info, r1 = ES message, return point |
| `0x7e9fa3ac` | `0x7ee41cac` + D | anchor: `_parESITable` (ESM handle table) |
| `0x7eabd2cc` | `0x7ee6e690` + D | anchor: VDEC instance table |
| `0x7e9a41ec` | `0x7ee3cb60` + D | anchor: VDP global state |
| `0x7eab77c8` | `0x7ee6e698` + D | anchor: `_arVDecEsmInfo` |
| `0x7eab87d4` | `0x7ee6e738` + D | anchor: `_arVDecEsInfo` |
| `0x7e98eca8` | `0x7ee3cb94` + D | anchor: `VdpData` |

The anchors give the **driver build's data offset** D: each is a literal pool word of the driver that points at one of
the global data objects the patch uses (the values above are the RU 65-0131 ones), and all six must show the same D
(a multiple of 4, at most ±0x1000). Driver builds seen so far share the code but place the module's data and bss
elsewhere:

| Build | D | Code differences |
|---|---|---|
| RU 65-0131 | 0 | — |
| USA | +0x90 | `vCheckEDID` (HDMI EDID handling) moves code from `0x7ebbbe30` on by 0x30 |
| third build (region unknown) | +0x50 | HDMI audio input handling (`u1UpdateHdmiIecInput`) and later functions move code from `0x7eb83cb0` on |
| Cambridge Audio CXUHD 66-0614 | −0x8 | HDMI video output (`vHDMIVideoOutput`) and later functions move code from `0x7ebc680c` on |

Everything the patch hooks or calls lies below `0x7eb83cb0`. Each port was checked against a driver dump
(`oppo-dv-mkv-driver-dump.zip`, now part of `oppo-dv-mkv-full-dump.zip`) by classifying every differing word in the shared code range: all are pointer,
branch or `movw` relocations, and the code caves hold the same original bytes.

`p7kel.sh` ships one blob, built for the RU layout, and moves its data addresses by D when it writes it: 9 words, 3
literal pool words holding an address and 6 `movw` holding an address's low half (refused if that half would wrap,
since the `movt` would then change too). `build.sh` also compiles the blob with `-DDSHIFT=0x90`, `0x50` and `0x1000`.
`mkkinst.py` finds the relocated words from the `0x1000` build, asserts that each is a data address inside an
anchored object, and that relocating the RU blob by 0x90 / 0x50 / 0x1000 gives exactly the compiled blobs. `check`
reports the build as `ru`, `us` or `data+0x..` / `data-0x..`. The CXUHD build was not compiled separately: v1.4.0
measured D = −0x8 on a CXUHD and switched the fix on there (its log and dumped driver show every site patched; a user
confirmed MKV Dolby Vision playback), and `ksim` check/off/on cycles on that dumped driver pass.

It also checks:
- `/proc/kallsyms`: `printk` at `0x803f7df0` and `jiffies` at `0x805760c0`;
- the original or patched instruction at each of the 12 hook sites. The hook bytes written by released older
  versions (v1.0.0–v1.2.0 differ at three sites) are recognised too: `check` then reports `sites old` instead of
  refusing, because the installer runs while the old patch is active and the new one only takes over at the next
  boot. `on` refuses in that state, and `off` also switches an older version's hooks off.

### Code cave and hooks

The main cave is the dead CLI test function `_FbmCli_Test_4K`, `0x7e98be80..0x7e98c7c0`. Code runs up to
`0x7e98c748`; the counters and state (`elstat`) follow, up to `0x7e98c7c0`. Since v1.3.1 the seek and end-of-file
fixes live in a second cave, the dead CLI test function `_Cmd_ImgResz_TestPerformance` (`0x7e94d210`, 1376 bytes;
v1.4.0: 448 bytes of code, then 16 bytes of counters, `c2stat` at `0x7e94d3d0`; the original bytes are identical in
every known driver build up to `0x7e94d728`). Like the first, it is reachable only from a CLI command table. `p7kel.sh` checks
the original contents of both caves by md5 (five chunks: page split and code/data split), so no firmware bytes are
shipped.

| Hook | Site | Original instruction | Entry |
|---|---|---|---|
| EL slice rewrite | `i4VDEC_HAL_H265_InitBarrelShifter` `0x7ea9c7b4` | `push {r0,r1,r4-r8,lr}` | `entry` → `elfix(bs, vld, lr)` |
| FIFO clamp | `i4ESM_FifoRdPtrSet` `0x7e9fa2dc` | `ldr r2,[pc,#0xc8]` (literal `0x7ee41cac`) | `rd_entry` → `rdfix(handle, rd)` returns the rd to use |
| AV-sync guard | `u4VDP_AssignSyncCtrl` `0x7e9c0c48` | `bl` to a debug print (replaced) | `sync_stub` |
| Stop | `VDec_Stop` `0x7eaac99c` | `cmp r0,#7` | `vdp_gate` (cave 2, single-stream DV only) → `vdp_entry` → `vdp_off(esid)` |
| EL SPS guard | `i4H265_Parse_Syntax_Proc` `0x7eb26d9c` | `bl i4VDecH265SPSPsr` | `spsfix(ctx, sps_base, pic)` |
| EL pre-parse guard | `i4H265_Pre_Parse_SPS_Proc` `0x7eb215cc` | `bl vH265PreParseSPS` | `ppfix(esid, .., .., .., out)` |
| EL FIFO clear | `vESM_FifoClear` tail `0x7e9fd48c` | `mov r3,#0` | `clr_entry` → `clrfix(handle)` |
| Reparse flag | `fgVDecInitProc` `0x7eac8954` ("ReInit From SSStop") | `strb r2,[r4,r3]` | `nofb_stub` (cave 2) |
| EL multi-core reset | `i4H265_Parse_Syntax_Proc` `0x7eb26968` | `bne` (skip the reset on single-core ES) | `mc_stub` (cave 2) |
| Frozen BL frame: record | `VDPCheckFirstPicPts` `0x7e9b60cc` | `bl` to a debug print (kept, after the stub) | `rec_stub` (cave 2) |
| Frozen BL frame: EL timing | `_VdpGetNextDisp` `0x7e9be5a0` | `b` after the VDP1-vs-VDP0 `PTS_DIFFERENCE` | `cmp_stub` (cave 2) |
| EL end of stream | `fgVDecRetrieveEsIsPic` `0x7eabb880` | `str r3,[r6,#0x5f4]` (picture start) | `eos_stub` (cave 2) |

#### elfix (EL slice rewrite)

It is called for every barrel-shifter init: BL cores, the look-ahead engine and the EL. `bs = {rdptr, fifo_end,
fifo_start, ...}`, all kernel linear-map addresses.

1. Bound the scan:
   - ring end = the ESM fifo end recorded by `rdfix` (not the 12 MB window). Since v1.3.1 it is recorded only for
     the BL and EL handles: `rdfix` also sees the audio and subtitle FIFOs, and with their end an EL access unit
     across the end of the 8 MB video ring was not rewritten (EL decode error, then a stall);
   - length = the distance to the furthest ESM write pointer for this FIFO, so it never reads unwritten data.
2. Skip the call if `rdptr` lies inside the EL access unit handled last. Every NAL header parse calls this hook.
3. Scan from `rdptr`. If it is an EL AU (wrapped NALs), count the wrapped VCL NALs with first_slice = 0. Stop at
   the second first slice, the RPU or the first plain non-slice NAL.
4. If there are any, rewrite each `01 7E` to `00 00` (giving `00 00 00 00 01`), then
   `DOVI_CleanDCacheRange(addr, 1)` for both bytes.

#### rdfix (FIFO clamp)

- It records the ESM ring bounds for elfix.
- If the caller is the EL handle (ESID 1), BL and EL share the FIFO (same `sa`), and the BL's `rd` is behind the
  EL's (more unread data from `wr`), it returns the BL's `rd`.
- It never changes the BL's own releases. Holding the BL back to a lagging EL deadlocks TS playback with audio: the
  FIFO fills, the demux cannot deliver audio, and AV sync never starts.

#### sync_stub (AV-sync redirect)

At the replaced debug-print `bl`:
- r4 holds the VDP object (byte 0 = id). The VDP objects are the per-plane state structs, and VDP0 = VDP1 − 0x880.
- r5 holds the query result.
- r7 holds the plane's previous controller.

Behaviour:
- **VDP0:** the stub sets a "seen" flag (elstat+80) and stores `jiffies` (elstat+88). It uses a flag rather than a
  zero timestamp because `jiffies` starts at −300 s and wraps to 0 at 300 s uptime.
- **VDP1 with a successful query:**
  - if VDP0 was assigned within the last 500 jiffies (HZ = 100), as in TS or Blu-ray, the stub returns unchanged;
  - otherwise (the P7 MKV path) it sets `r4 -= 0x880` and reloads `r7 = [r4+0x6c8]`. The rest of the firmware
    function then attaches the controller to VDP0, exactly like single-layer MKV.

#### spsfix / ppfix (EL SPS guard)

After a seek or a trick-play restart, the EL decoder can parse the base layer's 3840×2160 SPS, which has the same
SPS id. For the EL decoder (ESID 1, stream info at `*(0x7ee6e690 + 0xa8 + 4)`, single-stream flag at `+0x650ac`,
EL flag at `+0x650af`), an SPS wider than 1920 is handled as follows:
- **`spsfix`** marks the SPS invalid (`sps+0x2b4 = 0`, with `sps = base + sps_id*0x28a8`; width at `+0x450`) and
  returns `0xff03`.
- **`ppfix`** restores the previous pre-parse result. The output is `{w, h, x, valid}`, and the previous values
  are at `out[4..7]`.

The rejected SPS has already overwritten the EL's SPS slot (same id), and the EL frame-buffer group is sized from
that slot. Since v1.3.1 `spsfix` puts the EL's last width and height back (`elw`/`elh`); before, the EL could get a
4K buffer group and never decode again.

#### clrfix (EL FIFO clear)

On a seek, trick play or stop the firmware's `vESM_FifoClear` clears the BL's ESM handle and the audio one, but not
the EL's (handle 3, same FIFO memory). The EL decoder kept its old picture queue and decoded stale entries after a
seek. At the end of every `vESM_FifoClear(h)`, `clrfix` clears every other handle on the same FIFO memory (with a
recursion guard).

#### Single-stream DV only (v1.4.0)

The firmware plays Dolby Vision in two modes, stored per stream by `vVDec_Set_Dolby_Info` (`0x7eaaba08`; printed as
`[ESID_x] Hdr_Type: 2,fgIsDual: …,fgIsSingle: …`): stream info `+0x650a8` Hdr_Type, `+0x650ac` **fgIsSingle**,
`+0x650ad` fgIsDual, `+0x650ae..+0x650b0` BL / EL / RPU present. MKV and TS (BL, EL and RPU in one video track) are
single-stream (`fgIsSingle` 1 on both ESIDs). UHD Blu-ray (separate BL and EL streams) is dual-stream (`fgIsSingle`
0), the firmware's own working path. In v1.3.1 the cave-2 stubs and the stop hook did not check the mode and also
ran on discs: `mc_stub` reset the multi-core block about 11 times per decoder (re)start while the dual-core BL could
be mid-picture, which showed as green strips in a disc menu with looping DV video and could hang playback after
chapter skips. Since v1.4.0 every cave-2 stub returns to the original path unless `fgIsSingle` is 1 (`nofb_stub`,
`mc_stub` and `eos_stub` read their own stream info, `rec_stub` the EL's (ESID 1, `0x7ee6e73c`), `cmp_stub` does
nothing without a record), and `VDec_Stop` goes through `vdp_gate`, which calls `vdp_entry` only when the EL stream is
single-stream. `fgIsSingle` is cleared at a full stop. Fingerprint words for the field: the `vVDec_Set_Dolby_Info`
stores at `0x7eaaba34..0x7eaaba50` and the literal `0x6503c` at `0x7eaabaa8`.

#### Seek fixes (cave 2, v1.3.1)

In single-stream DV, `_VdpGetNextDisp` holds the BL plane (VDP0) while the EL plane (VDP1) has no frame queued
(`0x7e9bab50..0x7e9bab6c`; with the VDP debug mask `0x7ee3cb68` bit 0x40 it logs `check main and sub Q buffer
count`). If the EL plane runs dry after a seek, the BL frames stay queued, the BL decoder runs out of frame buffers
(state 9), the shared FIFO fills, the EL decoder starves (state 1) and the picture freezes while the clock runs.
Chapter skips, seeks, and audio or subtitle changes all do a *same-stream stop* and restart. Three ways that
emptied the EL plane are fixed:

- **`nofb_stub` (stale reparse flag).** `fgNoFbReParse` (stream info `+0x4c9c`) is set between "free frame buffer
  found" (state 9) and the decode. A full stop clears it (`vVDecReleaseProc`); a same-stream stop did not, so the
  first EL picture after the restart skipped its frame-buffer setup (`No empty OutFbInfo`) and was lost. The stub
  does the displaced store and clears the flag on the "ReInit From SSStop" path.
- **`mc_stub` (EL multi-core reset).** The BL decodes on two cores. `i4H265_Parse_Syntax_Proc` resets the HEVC
  multi-core block (`vVDecResetMultiCore`) before every BL picture (stream info `+0x65012 == 1`), and a full stop
  does too (`vH265ReleaseProc`). A same-stream stop that interrupts a BL picture (log: `Wait VDEC_DECODING(vld:0)`)
  leaves the block stale; the EL's first picture after the restart (single core) then never finishes (`Decode
  Timeout`, `cur FBId:255`) and the EL resumes about a second later, at its next I picture. Seen in 19 of 20 such
  skips, against 1 of 81 otherwise. The stub makes the EL decoder (ES 1) do the same reset while its picture count
  (`+0x10`) is at most 1, unless the BL is decoding at that moment (state 5).
  **v2.0.1:** up to v2.0.0-beta the stub also ran at every file start (picture count 0 or 1 there too). A file start
  follows a full stop, which has reset the block, so nothing is gained; and the BL decoder is then in its first
  header parse (state 2), not in state 5, so the reset was not held back. When it hit, the BL logged its first
  access unit and RPU and then nothing more (no `[RM-0]` resource decision, no LAE connect, no `u4H265NotiHdrInfo`
  for ES 0), the EL went on alone, the shared FIFO filled and the player hung at 0:00; `VDec_Stop` for ES 0 never
  finished. With FEL clips started and stopped one after the other: a hang within 7 starts in each of six runs; 0 in 22 with
  the site restored; 0 in 22 with the new stub. Now `nofb_stub` (which runs exactly on "ReInit From SSStop") sets a
  flag in `c2stat+16`, `vdp_gate` (entry of `VDec_Stop`, a full stop) clears it, and `mc_stub` resets only while it
  is set, clearing it once the EL has more than one picture. Before the reset it waits (bounded loop) while the BL
  decoder is in state 2 (header parse) or 4 (picture start), then skips if it is in state 5 as before.
- **`rec_stub` / `cmp_stub` (frozen BL frame).** VDP1 times each EL frame against the frame VDP0 shows now
  (`EL − BL` PTS: < 0 late = dropped, 0 shown, > 0 wait; dovi threshold at `0x7ed2d3d8+0x30`). After a same-stream
  stop VDP0 keeps showing its last pre-seek frame until the first new BL frame is due. After a backward jump that
  frame is newer than every new EL frame, so VDP1 dropped them all. `rec_stub` records the frame-info pointer of
  the frame VDP0 shows when the first picture after the restart arrives (`VDPCheckFirstPicPts`, then the original
  debug print). While VDP0 still shows that frame, `cmp_stub` sets the difference to `+0x7fffffff`, so VDP1 waits,
  as it does after a forward jump. The record is cleared as soon as VDP0 shows another frame.

The stubs read the VDP0 object pointer (`0x7ee3cb94`) and the ESID 0 stream-info pointer (`0x7ee6e738`); both are
global data, +0x90 in the USA driver build.

#### End of file (cave 2, v1.3.1)

At the end of the file the EL decoder (MPV1) gets one last ES message from the shared FIFO: a data message with no
read pointer (`+0x14` = 0) and no picture flags (`+0x10` = 0), covering only the bytes after its last picture. The
BL decoder first gets the end-of-stream in-band command, which sets the EOS flag (stream info `+0x184` bit 0x80);
`i4H265VParseProc` then treats such a message as the end (flush the DPB, no picture). The EL never got that
command, so it parsed the empty message as a picture starting at address 0 (`Forbiden Zero bit error`,
`SLICE_REF_PIC_LOST`) and, in `fgH265ResultChk`, summed its bitstream bytes from address 0
(`ui4DecDebugChecksum`, NULL pointer in `v7_dma_inv_range`). The oops killed MPV1: the picture froze on the last
frame, the player stayed in PLAY, and nothing played again until a reboot. It happened every time, with MEL and
FEL films; v1.2.0 does the same (tested with the MEL film), and the older releases have the same EL path.

`eos_stub` does the displaced store (`+0x5f4` = picture start) and, for a message with neither a read pointer nor
picture flags, sets the EOS flag. The EL then takes the firmware's own end-of-stream path, the BL finishes its last
pictures, playback ends and the player returns to the file list. A read pointer of 0 never occurs in a real
message (the FIFO is in the kernel linear map), so no other message is affected.

#### vdp_off (stop)

On `VDec_Stop(1)`, if VDP1's state is still 2, it calls `VDP_SetEnable(1, 0)`. That disables the composer EL and
lets the EL frame buffers be released, which is what the natural end-of-file path does.

### Enable flags and counters

`elstat+0x18` holds the enable mask; the release uses `7315`. The cave-2 fixes have no enable bit; they are
switched with the other hooks by `p7kel.sh on|off`.

| Bit | Meaning |
|---|---|
| 1 | scan (elfix active) |
| 2 | rewrite slices |
| 16 | legacy (always set) |
| 64 | unused (was debug printk during development) |
| 128 | FIFO clamp |
| 1024 | stop fix |
| 2048 | EL SPS guard |
| 4096 | EL FIFO clear |

`p7kel.sh status` prints the sites state (`ok`, `off`, or `old` when an older release's patch is active), the
first 32 bytes of `elstat`, and `seek=` with the five cave-2 words (`c2stat`, `0x7e94d418` since v2.0.1; the fifth is the "restart after a same-stream stop" flag), all zero on discs: EL multi-core resets, the VDP0 frame recorded
at the last restart (0 once VDP0 moved on), EL frames held back from the frozen frame, and end-of-stream messages
flagged (one per file played to the end).

| Word | Field |
|---|---|
| 0 | magic `XFLE` |
| 1 | calls |
| 2 | EL pictures fixed |
| 3 | slices rewritten |
| 4 | longest scan |
| 5 | last rd |
| 6 | enable |

The VDP0 sync timestamp, the clamp counters and the stop counter live further in the struct (see `elfix.c`).

### Black letterbox bars (`bgfix.sh`, v1.6.0)

Found and tested by a user ([issue #5](https://github.com/fandangos/oppo-dv-mkv/issues/5)). The pixel mixer (PMX)
fills everything outside the video window with a background colour. The player sets it as RGB through the middleware
(`[PMX_SET_MW] SET_TYPE_BG,r(%d),g(%d),b(%d)`, stored per mixer at `0x7ed7a6c0` in the RU build; RGB 0,0,0 in every
RAM dump we have). The middleware converts it to limited-range YCbCr (black = `0x108080`, `Y<<16 | Cb<<8 | Cr`) and
calls `PMX_SetBg(id, ycc)` (`0x7e9eadc4`: ids 0 and 1, stores the word at `+0x20` of the mixer's 0x1e4-byte context),
which calls `PMX_HalSetBg` (`0x7e9e1868`: returns at once for any id but 0):

```
7e9e1868  cmp r0, #0 ; bxne lr
7e9e1870  ldr r0, =<PMX context>          (data address: differs per driver build)
7e9e1874  ubfx ip, r1, #20, #4             Y  >> 4   <- patched to  mov ip, #0  (00c0a0e3)
7e9e1878  str lr, [sp, #-4]!
          ... for the 4 mixer paths at context +0xc, +0x24, +0x14, +0x1c:
          bfi into bits 4..7 of +0xb8 (Y), +0xb9 (Cb, from ubfx r1,#12,#4), +0xba (Cr, from ubfx r1,#4,#4)
```

Stock black gives `10 80 80` at `+0xb8..+0xba`, luma 1/16 of full scale: about 0.1 nit in PQ (Dolby Vision output),
black in SDR/HDR10. Patched: `00 80 80`. `PMX_Reset` and `MW_PMX_Init` also go through `PMX_HalSetBg`, so every later
background gets luma 0 too. The code is byte-identical in the four known driver builds (RU, US +0x90, +0x50, CXUHD
−0x8), so `bgfix.sh` does not need p7kel's data offset: it checks `PMX_HalSetBg`'s first 8 bytes and the instruction
after the site (the literal load in between holds a data address and is skipped) and writes the 4 bytes. After
writing it sets the background once more through the driver CLI (`drv.pmx.set.bg 0 0x108080`, handled by
`_PmxSetCmdBg`) so it shows without a restart. `bgfix.sh status` prints `on`/`off`, `check` adds "compatible".

## Part 2b: splitter.ko (MKVs without parameter sets in the hvcC, `hvccfix.sh`, v1.7.0)

The MKV demuxer runs in the kernel module `splitter.ko` (size 978326, loaded at `0x7f54b000` on every player we have a
dump of; `hvccfix.sh` takes the base from `/proc/modules`). Offsets are from the module's `.text`, which starts at the
base. In Ghidra, with the module imported as an ELF file, add 0x10034.

Functions: `i4CfaMkvTurnOn` `+0x590ec`, `vToNextState` `+0x5adf8`, `vMkvSkipBlock` `+0x5aebc`,
`i4CfaMkvPbb2FifoAUCtrl` `+0x5af04`, `vCfaMkvTxBlock` `+0x5c1e8`, `vCfaMkvTxDoneStCtrl` `+0x5de84`,
`cli_cfamkv_debug_off` `+0x60904`.

Instance fields (r8 in `vCfaMkvTxDoneStCtrl`): `+8` read position (u64), `+0x10` state, `+0x80530` CodecPrivate file
offset (u64), `+0x80538` CodecPrivate length still to send (u64, 0 = no header), `+0x80544` NAL length size,
`+0x804bc` arrays left (u8), `+0x804c0` NAL length (u16), `+0x804c4` position inside the hvcC (u32).

Normal flow: `i4CfaMkvTurnOn` reads the CodecPrivate when `+0x80538` is not 0 and goes to state 0xb (log
`Parse SequenceHeader!`). State 0xb, codec 0x15 (HEVC): the first call takes the NAL length size (byte 21) and the
array count (byte 22); then every call reads one array header and NAL length and queues that NAL as a header packet
(`i4CfaMkvPbb2FifoAUCtrl` type 1). For the last one it sets the read position to offset + length, the length to 0 and
the state to 0xd; when the packet is out, case 0xd continues with `vToNextState(param_1, inst, 5, 0, 2)` (the next
element).

The bug: with 0 arrays, the branch at `+0x5f340` (`bcs +0x5f3b8`, "nothing to parse") falls into the packet code with
the NAL length at `+0x804c0`, which this file never wrote. Length 0: `i4CfaMkvPbb2FifoAUCtrl` logs `Video Data Len =
%d,error handle,skip this Block!` and calls `vMkvSkipBlock`, which sets the read position from the current block's
fields (`+0x80`/`+0x88`, zeroed at turn-on): offset 0, `vMoveUnkownElementID :DMX Error!`, demux error, and the
middleware restarts the stream at the next keyframe (`VDec_SameStreamStop`, `Range:Video TimeCode`). Any other length
sends that many bytes after the CodecPrivate as a parameter set.

The patch: site `+0x5f340` `1c00002a` → `6f05002a` (`bcs +0x60904`). The stub (`hvcc.S`, in `cli_cfamkv_debug_off`,
which only the driver CLI table calls) sets the read position to offset + length and the length to 0, then branches to
`+0x5e234`, the shared tail of the state switch (`vToNextState(param_1, inst, 5, 0, 2)`, then the function exit).
Word `+0x40` of the stub counts its runs (`hvccfix.sh status`). `build.sh` assembles `hvcc.S` and checks it against
the hex in `hvccfix.sh`.

`hvccfix.sh` checks the 40 bytes before the site and the word after it, the literals with the struct offsets the stub
uses (`+0x5ed2c`, `+0x5ed30`, `+0x5ed5c`, `+0x5ed84`), the 32-byte tail at `+0x5e234` (its `bl` is relative, so the
same at any base) and the cave's 17 original words. Three of those are `bl UTIL_Printf` (another module); they are
rebuilt from the untouched `bl UTIL_Printf` at `+0x6094c` (+6, +4 and +2 words), so `off` restores the exact original
bytes. The cave is written first, then the site.

Debugging: the demuxer's MKV log switches are bytes in its `.bss` (`/sys/module/splitter/sections/.bss`):
`_fgCfaMkvDbgVideoLog` `+0x2723` and `_fgCfaMkvDbgLog` `+0x2725` (1 = on). With them on, an affected file logs
`prCfaMkvInst->uArraysNs : 0x0` before the error.

## Part 2b-2: splitter.ko (next file hangs after a stopped MP4 with audio, `ftrfix.sh`, v2.0.1)

Each stream has a demuxer filter (`Ftrh 0x2340000` video, `0x2340001` audio, ...; table of 0x44-byte entries) with a
parser filter slot (`Pfrh`) behind it: log lines `[LPDMX][FTR] FTR set Pfr, Ftrh: .. Pfrh: ..`. At a stop the
middleware sends `DEMUX_SET_TYPE_CTRL` (disable: `i4FilterIfSetDisable`, log `diable ftr:2340001`) and later
disconnects the component (`_FtrMw_Disconnect` -> `i4FilterIfDisconnectSpt`, `.text+0x2d830`), which does

    if (fgFilterIsEnable(ftr) == 0 && i4Filter2PfrDelete(ftr) == 0 && i4SplitterIfDisconnectFtr(..) >= 0 ...)

With MP4 the audio stream handler of `bdpprog` sometimes never sends the disable for the audio filter (the video
one always comes). The filter is still enabled at the disconnect, `i4Filter2PfrDelete` is not called
(no `i4PSR_Filter_Destroy, u4FilterHandle:0x1`, no `Pfrh: 0xffffffff` for `0x2340001`) and the slot leaks. At the
next start `0x234000c` / `0x2340010` get Pfr 2 / 3 instead of 1 / 2 and a handle of -1 is used as an index:
`Unable to handle kernel paging request` in `u4FilterGetPfrHandle+0x10` (from `i4Filter2PfrConnectPsr`) or
`vFilterUpdateSyncUser+0x20`. Reproduced on the stock demuxer with nothing of ours loaded in it.

The patch, both in `i4FilterIfDisconnectSpt`:

| Site | Original | Patched |
|---|---|---|
| `+0x2d870` | `bl fgFilterIsEnable` (`46faffeb`) | `bl i4FilterIfSetDisable` (`a60000eb`, `+0x2db10`) |
| `+0x2d878` | `bne` fail (`f2ffff1a`) | `nop` (`0000a0e1`) |

`i4FilterIfSetDisable` tests `fgFilterIsEnable` itself and returns -1 at once for a disabled filter; for an enabled
one it disables the stream in the demuxer and the parser filter, as the middleware's own disable does. Its result
is ignored and the function goes on to `i4Filter2PfrDelete`. `ftrfix.sh` checks the whole disconnect function and
the 96 bytes of `i4FilterIfSetDisable` before writing.

## Part 2b-3: splitter.ko (profile 7 MP4 that stops after a second, `mp4elfix.sh`, v2.0.1)

`vCfaMp4TxAvcPayload2Fifo` (`.text+0x44eb0`) walks the length-prefixed NALs of a sample. NALs below a size limit
(`inst+0x308`) are collected into a batch: `inst+0xd32` batch open, `+0xd34` entry count, `+0xd38` bytes, `+0xd40`
entries; `inst+0xd10` (u64) is "bytes left in this sample". `inst+0x22eb` = "EL header pending", set at every uninit.
When a NAL header reads `7e 01` (the EL wrapper) with `22eb` set, the code at `+0x450a4` sets `22ea` and clears
`22eb`; `22ea` makes the demuxer leave the payload state for state 0x10 (`vCfaMp4TXELHeader2Fifo`: the parameter
sets of the `hvcE` box, one packet per call) and come back.

Without an open batch that detour is clean. With one (an x265 stream has a suffix SEI, NAL type 40, after the BL
slice, small enough to open a batch), the code at `+0x45cf0` takes the EL NAL back out of the batch (count - 1,
bytes - length) but leaves its length + prefix subtracted from `+0xd10`. After the detour the NAL is read and
subtracted again. At the last NAL of the sample (the RPU) `length + prefix <= left` fails by exactly the size of
that first EL NAL: `x_thread_delay(5000)`, demux error, flush. The BL decoder then logs `Rpu Type 0x00400000 is not
right` on a stray queue entry and decodes EL data as base layer, and the application stops the file. Files with one
sample per chunk never batch; a file whose BL has no suffix SEI has no open batch at the first EL NAL.

Three other ways were tried and dropped (giving the bytes back, never taking the detour, taking it later): the EL
header has to reach the parser before any EL data, or a later stop leaves the next profile 7 file hanging. The
patch keeps that order:

| Site | Original | Patched |
|---|---|---|
| `+0x453d4` | `ldrb r3, [r6, r5]` (`0530d6e7`; r5 = 0x22ea, nonzero = do not batch) | `b` stub (`626d00ea`) |

The stub (`mp4el.S`, 8 words at `+0x60964`, in `cli_cfamkv_debug_off` behind the `hvccfix.sh` stub; these 8 original
words hold no addresses, so they are kept in the script) loads `22ea` as before and, when that is 0 in a Dolby
Vision file (`inst+4`), loads `22eb` instead: no batching while the EL header is pending. Side effect: in a Dolby
Vision MP4 without wrapped EL NALs (profile 5 / 8, or a profile 7 file with unwrapped EL) `22eb` is never cleared
and the file is not batched at all; such files played and seeked normally in our tests. `mp4elfix.sh` checks the
code that arms the detour, the batch test around the site, the un-add at `+0x45cf0` and the code behind the cave.
`build.sh` assembles `mp4el.S` and checks it against the hex in the script.

## Part 2c: bdpdrv1 (non-square pixels stretched to 16:9, `sarfix.sh`, v1.7.0)

Addresses are bdpdrv1 virtual addresses (module at `0x7e8d3000`).

Where the sample aspect ratio goes: the HEVC SPS parser calls `vH265SetSampleAsp` (`0x7eb1f668`), which stores the
SAR (from `aspect_ratio_idc`, or `sar_width`/`sar_height` for idc 255) at EsInfo `+0x16c`/`+0x170`.
`vH265SetCurrFrameBufferInfo` copies it to the frame header (`+0xfc` SampleWidth, `+0x100` SampleHeight), next to
the picture size (`+0xc2`/`+0xc4`) and the aspect-ratio code (`+0xe8` = EsInfo `+0xd9c`; for HEVC this is the
middleware value EsInfo `+0xd94`, 0 for MKV; 0xd means the SAR came from the container, EsInfo `+0xe7c`/`+0xe7e`).
Log (VDecPrintf mask 0x1000): `[H265] : eMWAsp[0], SampleWidth[1199], SampleHeight[1200], AspectRation[0]`.

The bug: `_VdpUpdateFrameInfo` (`0x7e9b83d8`) sets the source shape for aspect code 0 to
(SampleWidth × width, SampleHeight × height), unreduced, stores it at VDP path `+0x698`/`+0x69c` and passes it to
`VDP_GetFixedRegion` (`0x7e9af770`). That compares it with the TV shape (16:9 here) and pads the source window by
`size × (tvH × p6 − tvW × p7) / (tvW × p7)`, in unsigned 32-bit arithmetic. For 1199:1200 at 3840x1744 the shape is
(4604160, 2092800); 1744 × 7952640 wraps, the padding is 29 lines instead of 414, and the output window becomes
`(0, 17, 3840, 2125)` instead of `(0, 207, 3840, 1746)` (VDP log flags `0x400`/`0x800` and `+4` bit `0x100`:
`SrcMax`, `A_B`, `FIX ASP`, `Fix ratio`). `u4VDP_DesiredResolution` (`0x7e9c172c`, called for every new picture)
makes the same unreduced pair for the decoder's pre-scaling decision (`VDP_HalIsAbleToScale`). `VDP_SetupRegion` and
`VDP_DecideSrcOutRegion` reuse `+0x698`/`+0x69c`. The products stay safe while both values are below about 4745
(`VDP_GetFixedRegion` multiplies by a TV width of up to 221 and a picture size of up to 4096), which every 1:1 picture
meets.

The patch: site `0x7e9b8538` (`ldr r3, [r8, #0xfc]`, `fc3098e5` → `3054feea`) and site `0x7e9c187c`
(`ldrh r2, [r6, #8]`, `b820d6e1` → `682ffeea`) branch to the stubs in `sar.S` at `0x7e94d600`, in the unused tail of
`_Cmd_ImgResz_TestPerformance` (only the driver CLI table calls it; `p7kel.sh` uses its start up to `0x7e94d3e0`, the
function ends at `0x7e94d728`). Each stub redoes the two multiplies, then calls `fit`: with
`s = 20 − clz(a | b)`, if `s > 0` both values get `(x + 2^(s−1)) >> s`, so the larger one fits in 12 bits. Then it
stores them where the stock code does and branches to the join (`0x7e9b8574`, `0x7e9c18c4`). r0–r3, ip and lr are
free there because the other path into each join calls `VDP_GetSrcAspectRatio`. Pairs below 4096 are unchanged.

`sarfix.sh` checks each branch with its aspect-code test and the code up to the first instruction after the join
(68 and 84 bytes; no data addresses), both site words and the cave's 30 original words, which are the same in every
known driver build; `off` restores them. The cave is written first, then the sites. A stub in the cave with one or
no site redirected (an interrupted `on` or `off`) is reported as `partial` or `off`, and `on`/`off` complete it.
`build.sh` assembles `sar.S` and checks it against the hex in `sarfix.sh`.

Workaround without the patch: set the stream's SAR to 1:1, for example `ffmpeg -i in.mkv -map 0:v:0 -c copy -bsf:v
hevc_mp4toannexb,hevc_metadata=sample_aspect_ratio=1/1 video.hevc`, then mux it again with mkvmerge (Dolby Vision
and HDR10+ metadata stay in the stream).

## Part 2c-2: bdpdrv1 (4:3 / 16:9 flag of SD files in Source Direct, `arflag.sh`, v1.9.0)

Addresses are bdpdrv1 virtual addresses (module at `0x7e8d3000`).

`VDP_DecideSrcOutRegion` (`0x7e9b0f34`) ends its aspect handling at `0x7e9b1e2c` with
`bl VDP_SetAspectRatioDescription` (`0x7e9b0a80`): r0 = the picture's aspect code (frame header `+0xe8`, the
`SRC_ASP_*` names in `strSrcAspMsg`: 0 unknown, 1 1:1, 2 4:3 full, 3..8 letterbox kinds, 9 16:9 full, 10 2.21:1,
11 16:9 pan-scan, 12 undefined, 13 customized = ratio from the container), r1 = the TV aspect mode from
`VDP_GetPMXTvAspectRatio`. The function indexes two tables with (mode section x 14 + code), sections for modes 2, 3,
5 and "other": `TVE_ASP_MATRIX` (analogue WSS) and a table of (HDMI picture aspect, AFD) pairs at the address in its
literal pool (`0x7e9b0f00`) `+0x30`. It stores the pair in `_u1HDMIPar` / `_u1HDMIAfd` and calls `vVdpSetAspectRatio`
(`0x7eb85f30`), which sends the AVD command behind the AVI InfoFrame when the pair changes. Picture aspect 0 = 4:3,
1 = 16:9.

With Source Direct and SD output the mode is 3 for 4:3 MKVs and for every H.264/HEVC file in TS or MP4 (6 for 16:9
MKVs), and the picture is sent unscaled (`FIX ASP` log: output window = the whole 720x576 or 720x480 frame). The mode
3 section says 4:3 for codes 0 to 8 and 16:9 for codes 9 to 13. H.264 in MKV arrives with code 13 whatever the
container ratio is (log `[H264] : IBCAsp[0], MWAsp[13], CodecAsp[0], CurrAsp[13]`), so 4:3 is flagged 16:9. H.264 and
HEVC from TS and MP4, and HEVC from MKV, arrive with code 0, so 16:9 is flagged 4:3. MPEG-2 gives 2 or 9 from its
sequence header. With a scaled output (1080p, 2160p) the mode was 6 in every test, the "other" section, where every
code gives 16:9: the picture is scaled into a 16:9 frame, with bars when it is 4:3.

The patch: site `0x7e9b1e2c` (`13fbffeb` → `136efeeb`) calls the stub in `arflag.S` at `0x7e94d680`, behind
`sar.S` in the same unused function tail (`sar.S` ends at `0x7e94d678`, the function at `0x7e94d728`). For r1 = 3
and r0 = 0, 1 or 13 it reads the source shape at VDP path `+0x698`/`+0x69c` (r4 holds the path all through
`VDP_DecideSrcOutRegion`; the same pair as the `Src AR` log, kept small by `sarfix.sh`), and sets r0 = 0 when
2w < 3h, else 13; a zero in the pair leaves r0 alone. Then it branches to `VDP_SetAspectRatioDescription`, which
returns to the caller. Only r2 and r3 are used.

`arflag.sh` checks the code that reads the shape through r4 (24 bytes at `0x7e9b1d30`), the call with its arguments
(32 bytes before and 8 after the site), the first 16 bytes of the called function, the three table entries the stub
relies on (mode 3: codes 0 and 1 → 0, code 13 → 1; the table address moves between builds, the values do not), the
site word and the cave's 17 original words; `off` restores them. The cave is written first, then the site.
`build.sh` assembles `arflag.S`, checks it against the hex in `arflag.sh`, and checks that both stubs fit.

Debugging: VDP log flags as in Part 2c show `TV ASP`, `Src Asp`, `Src AR` and `FIX ASP`; `_u1HDMIPar` /
`_u1HDMIAfd` are at `0x7ed2ce58` / `0x7ed2ce59` in the RU build.

## Part 2c-3: bdpdrv1 (Dolby Vision left on after playback, `dvexit.sh`, v2.0.0)

Addresses are bdpdrv1 virtual addresses (module at `0x7e8d3000`), data addresses those of the RU build.

Two flags, read by `VDP_Hal_Isr` at `+0x46c` and `+0xa3e` of one base: `_bVideoDobly` (`0x7ee3c50c`, the video path
is Dolby Vision) and `_bVideoDoblyPre` (`0x7ee3cade`). At every vsync the interrupt compares them, switches a
hardware path bit when they differ, and copies the first to the second (`0x7e9955e4`).

`VDP_Routine` handles the "HDR information changed" event (bit `0x800` of its event word, `0x7e9b3e8c`) in the block
from `0x7e9b44ec`. From `0x7e9b5044` on, with sb = `&_u4VdpDolbySrcType` (`0x7ee3c928`): for a Dolby source it
switches the HDMI signalling on (`vDolbyHdrEnable(1)`, or `vLowLatencyDolbyVisionEnable(1)` for the low latency
output modes); for no Dolby source it prints `disable dovi path` and leaves r7 = 0. Then, at `0x7e9b5204`:

```
cmp   r7, #0
bne   skip
ldr   r3, =_bVideoDoblyPre
ldrb  r3, [r3]                 ; 0x7e9b5210, the site
cmp   r3, #0
beq   skip
mov   r0, r7 ; bl vDolbyHdrEnable ; mov r0, r7 ; bl vLowLatencyDolbyVisionEnable ; clear two sync flags
```

So the HDMI side leaves Dolby Vision only if the routine handles the event while the interrupt has not yet copied a
cleared `_bVideoDobly` into the marker. With Output Resolution on Source Direct a stop also changes the HDMI
resolution, the routine runs late, and the kernel log of a bad stop has `disable dovi path` without the
`[HDMI][HDR] _fgDolbyHdrEnable =0` line that follows it in a good one. Afterwards `_fgDolbyHdrEnable` (HDMI state
`0x7eea9788` `+0x87d`) is still 1 with source type, `_bVideoDobly` and the marker all 0, and the event does not come
again: the menu goes out with the Dolby Vision signalling. The fault is stock; with oppo-dv-mkv v1.9.0 it was hit on
about three stops of four (the extra work in the player program at a stop changes the timing).

The patch: site `0x7e9b5210` (`0030d3e5` → `2b61feeb`) calls the stub in `dvexit.S` at `0x7e94d6c4`, behind
`arflag.S` in the same unused function tail (the function's own return is at `0x7e94d724`). It returns the marker in
r3 when that is set. Otherwise, when `[sb]` is 0 and `_bVideoDobly` (marker address `- 0x5d2`) is 0, it returns
`_fgDolbyHdrEnable | _fgLowLatencyDolbyVisionEnable`, so the stock switch-off that follows runs once (both HDMI
functions return at once when their flag already has the value). A source type other than 0 covers Dolby sources
and the forced graphics-only mode (`VDPDoviHdrForceRun` sets type `0x10`). The stub uses r1 and r2, which are free
there (the path that follows calls functions).

The VDP code is at the same addresses in every build we have, the HDMI code is not (`vDolbyHdrEnable` is at
`0x7ebc7860` in RU, `+0x30` in the USA builds, `-0x10` in the `+0x50` build, `+0x4` in the CXUHD). The stub's last
word is therefore written by `dvexit.sh`: the address of the literal in `vDolbyHdrEnable` that holds the HDMI state
base (function `+0xa0`), with the function found through the `bl` at `0x7e9b5220`.

`dvexit.sh` checks the test and the switch-off around the site (apart from the two `bl` words), the `ldr sb` at
`0x7e9b5044` and its use at `0x7e9b52a4`, the two flag offsets in `VDP_Hal_Isr`, 12 bytes of each of the two HDMI
functions (the loads at `+0x87d` and `+0x87e`), that both functions use the same base, the site word and the cave's
18 original words; `off` restores them. The cave is written first, then the site. `build.sh` assembles `dvexit.S`,
checks it against the hex in `dvexit.sh` plus the RU literal, and checks that the stubs fit one behind the other.
Tested with the script on every driver image and the stub's 48-case truth table in an emulator.

The patch does not bring back a menu that is already black: the next stop does.

## Part 2c-4: bdpdrv1 (TV-led Dolby Vision metadata: CM 2.9, CM 4.0, L5, `dvcm.sh`, v2.0.0; v2.1.2)

Addresses are bdpdrv1 virtual addresses (module at `0x7e8d3000`), data addresses those of the RU build.

### The path of the metadata

Per frame, synchronous in `DOVI_Process`:

```
md_parser_main -> rpu_decoder_get_output
  dm_data_payload_read            0x7eb480fc   RPU bits -> vdr_dm_data_payload (0x1438 bytes, 255 ext blocks of 0x14)
  dm_rpu_payload_2_byte_sequence  0x7eb442d8   -> dm metadata buffer (0x1334 bytes: 0x46 header, count, 255 slots of 0x13)
control_path_main                 0x7eb54dec   commit_reg, then
  update_md_for_hdmi              0x7eb55f9c   edits the buffer in place for the HDMI side
get_md_len, Dovi_Core3_HalSetRawMetadata  0x7eb3ebf8   copies length + 5 bytes of every slot to the HDMI raw buffer (0x200)
```

A slot is a 4-byte length, the level, the payload. In TV-led mode this buffer is what the TV maps the picture with.

### CM 2.9: three instructions in `update_md_for_hdmi`

The function walks the slots (level at slot `+4`):

| Site | Stock | Patched | Effect |
|---|---|---|---|
| `0x7eb56394` | `053042e2` `sub r3, r2, #5` | `063042e2` `sub r3, r2, #6` | the test that drops levels 5 and 6 drops only level 6: L5 stays |
| `0x7eb563b4` | `2e00001a` `bne` | `2e0000ea` `b` | L1 is no longer replaced by the player's own crush / clip values (source maximum above the mastering display's) nor its average clamped |
| `0x7eb564a8` | `1300001a` `bne` | `130000ea` `b` | positive L2 offset is no longer cut to neutral (2048) when L5 has non-zero offsets |

Measured on an LG C1: without L5 in the metadata the TV ignores positive lift (L2 and L8 offset) altogether; with L5
it honours it and blanks everything outside the active area; with L5 all zero it honours it for the whole frame.

### CM 4.0: the second extension block list

`dm_data_payload_read` reads one list of extension blocks and knows levels 1, 2, 4, 5, 6 and 255; for any other
level it counts the block out and skips its bits. A CM 4.0 RPU has a second list after the first (block count
`ue(v)`, byte alignment, blocks), before the CRC. The driver never reads it, and its structures have no room for
the longer CM 4.0 blocks (0x14 / 0x13 bytes per block).

The stub (`dvcm.S`) keeps the CM 4.0 blocks in the unused tail of the two buffers, already in the byte layout of the
HDMI metadata (4-byte length, level, payload; fields above 8 bits as two bytes, big-endian), and appends them
behind the stock blocks in the HDMI writer:

- payload struct `+0x1200`, metadata buffer `+0x1100`: magic `DM4C`, block count, byte count, at most 0x180 bytes
  of blocks;
- field widths per level (bits): L3 12 12 12; L8 8 12×6 12 12 8×12 (as many fields as the block's length holds:
  payload 13, 15, 17, 23 or 29 bytes); L9 8 16×8; L10 8 12 12 8 16×8; L11 8 8 8 8; L254 8 8.

| Hook | Site | Stock word | What it does |
|---|---|---|---|
| `c4_reset` | `0x7eb4834c` | `4a00c5e5` | `dm_data_payload_read`, where the block count is stored: clears the stash for this RPU |
| `c4_ext` | `0x7eb48630` | `4a30d2e5` | unknown level in the first list: reads the block if it is one of the six, then the stock skip |
| `c4_list2` | `0x7eb48354` | `140094e5` | at the function's return: reads the second list if at least 8 bits are left |
| `c4_copy` | `0x7eb43eb0` | `f08fbde8` | return of the struct converter: copies the stash from the payload struct to the metadata buffer (16 bytes more since v2.1.2: they overwrite the pause stash's magic, see below) |
| `c4_fixed` | `0x7eb55134` | `2a0300eb` | `control_path_main` calling `get_fixed_metadata` (metadata the driver generates): no blocks of ours, no pause stash |
| `c4_send` | `0x7eb3ece0` | `d020c7e1` | `Dovi_Core3_HalSetRawMetadata` after its copy loop: appends the stash, raises the block count and the length; nothing if it would pass 0x200 bytes. Since v2.1.2 the hook goes to `c4_sendx` first (screen saver, below) |
| `c4_l5` | `0x7eb5512c` | `9a0300eb` | `control_path_main` calling `update_md_for_hdmi`: runs it, then rewrites L5 (below) |
| `c4_pause` | `0x7e9b3518` | `6165ffeb` | `VDP_Routine` calling `VDP_HalSetupSoftwareRegister`, every vsync: L5 again while paused (below), then that call |

### L5 for the output frame

L5 holds four offsets in pixels of the coded picture; the TV applies them to the frame it receives. `c4_l5`
converts each: the bar the player adds on that side plus (file offset − source crop) × output size / source size,
rounded up. Source rectangle (x y w h) at video HAL state `0x7ed2bbf0` `+0xa4`, output rectangle at `+0x1bc`,
output raster at Dolby context `0x7eea45e8` `+0x20` / `+0x24`. With no source rectangle the L5 slot is removed.

### Graphics outside the active area

`c4_gfx` then widens the area to the bounding box of itself and whatever the OSD planes show outside it. OSD canvas
1920×1080; output raster 1920×1080 or 3840×2160 (anything else: no widening).

- plane n enabled: bit 0 of `0x7ede0aac + 0x100 n`; plane struct `0x7ede1740 + 0x38 n`, region list id at `+0xc`;
- list n at `0x7ede562c + 0x14 n`, first region at `+4`; region n at `0x7ede562c + 0xe10 + 0xc n`, next at `+8`;
- region headers, 0x50 bytes: `[0x7ede1114] + 0x50 n` for n < 0x78, `[0x7ede1118] + 0x50 (n − 0x78)` above;
- header: colour mode = byte 3 >> 4; bitmap (physical) = (word `+4` & 0xffffff) << 4 | bits 7-8 of u16 `+0x1e` << 28
  | bits 2-3 of byte `+0x18` << 30; pitch = (u16 `+8` & 0x7ff) × 16; bitmap size u16 `+0x24` × `+0x26`; the window
  shown: its first pixel at (u16 `+0x20`, `+0x22`) of the bitmap (HClip, VClip), width u16 `+0x2c`, height `+0x28`,
  at x `+0x2e`, y `+0x2a` on the canvas (the driver's own `_OSD_RGN_Get*` getters read these fields); palette =
  (word `+0xc` & 0x3ffffff) << 4 | bits 4-5 of byte `+0x18` << 30.

During playback the UI plane (0: info bar, menus, PGS of PGS-only files) is one 1920×1080 ARGB8888 surface (mode
14), the subtitle plane (2) one ARGB4444 surface (mode 13, text subtitles) or 8-bit palette surface (mode 2,
VobSub, alpha in byte 3 of the palette entry), transparent where nothing is drawn. PGS in a file that also has
other subtitle formats (drawn by the player's Blu-ray subtitle decoder) is a window of a full-screen 8-bit palette
bitmap on plane 2, only as big as the subtitle and clipped at its own position, for example 1110×117 at 405,963.
Up to v2.1.0-beta the stub took the bitmap size for the window, found that window running off the canvas and
skipped it, so those subtitles in the bars were blanked by the TV. Every enabled plane, up to four
regions each, is sampled at every 8th pixel of every 4th row, only in rows and columns outside the active area;
a pixel with alpha widens that side, with one sampling step of margin. A region in another format counts as drawn
as a whole. Bitmaps and palettes between physical `0x100000` and `0x3f000000` are read through the kernel's linear
mapping (physical + `0x80000000`); `dvcm.sh` checks that mapping in the page tables. About half a million
instructions per frame with two empty planes and 2.40:1 bars.

A disc's own graphics (its BD-J program: pause bar, pop-up menus) are on plane 1, one 1920×1080 ARGB8888 surface,
double-buffered, in the reserved "ch3" memory (kernel `drvmem_base_ch3` / `drvmem_size_ch3` at `0x805b3860`:
physical `0x40000000`, 40 MB) above the linear map. The driver maps each surface on its own
(`_OsdCreateBitmap_ByPlane`, ioremap, write-back cached), with no fixed offset. Up to v2.1.1-beta the stub skipped
such a region, so the TV blanked those graphics in the bars. Since v2.1.2 a window outside the linear map is read if
it lies inside ch3: per sampled row, the row's page and the next two are mapped with the kernel's `kmap_atomic_pfn`
(`0x800179c4`; `__kunmap_atomic` `0x800177e4`; the same kernel on every player we have). In this 3.10 kernel nested
`kmap_atomic` calls take consecutive fixmap slots, so the three pages are one 12 KB window (a row is at most 7680
bytes); the stub checks that the third slot is two pages after the first. Rows that lie all inside the active area
are not mapped. 210 mappings per frame with 2.40:1 bars (810 pillarboxed); no measurable CPU load (the player was
22 % busy during a UHD disc's playback with and without it). This code lives in a second cave, `rpu_payload_dump`
(`0x7eb45298`, an RPU dump routine of the same Dolby debug code, no caller, 3432 bytes to the end of its page),
together with the "drawn as a whole" fallback moved out of the first cave.

### While paused

`VDP_Routine` (a kernel thread woken at every vsync, holding `MutexVDP`) calls `DOVI_Process` only for a new frame.
While paused nothing processes the metadata, the TV keeps the last frame's, and graphics that appear then (the
disc's pause bar, the player's pause icon and info bar) stayed blanked in the bars, in every version since v2.0.0.
Since v2.1.2 `c4_l5` keeps each frame's offsets before widening in the metadata buffer at `+0x1290` (magic `DL5P`,
the offsets, a "fresh" byte; `c4_copy` and `c4_fixed` overwrite the magic first, so it is valid only for a frame
that went through `c4_l5`). `c4_pause` runs at every vsync, before that vsync's Dolby processing. If `DOVI_Process`
is on (Dolby context `+4` = 3: on now and before; 0 after stop), the stash is valid and no frame came since the last
vsync, it widens the kept offsets again for what the planes show now and, only if L5 changes, hands the buffer
(Dolby context `+0x60`) to core3 again as for a frame: `get_md_len`, `i4Dovi_Core3_MetaData_Update`. Core3 sends
what `Dovi_Core3_HalSetRawMetadata` copied once the 0x30 bits of `_pDoviCore3Mode` are set; writing the raw buffer
alone changes nothing. While paused this costs no measurable CPU (0.4 % busy).

The player's screen saver (after some minutes paused: an opaque black full-screen region on plane 1, a 32×16
bitmap scaled up, and the moving logo, 682×116 on plane 0) would make that follow the logo: in a scene with lift
the TV raises the black of the bar around it, a rectangle wandering with the logo. Its state is the OSD's own,
`_arOsdPlaneInfo` (the stub's `c4_pla`) `+0x164`: 2 off (also at boot), 1 starting, 0 up, 3 ending; the driver
itself takes 0 and 3 for up. While it is up `c4_pause` widens nothing; it sends once when the saver comes up and
once when it goes. `c4_sendx`, in `Dovi_Core3_HalSetRawMetadata` before `c4_send`, then cuts the L5 block out of
the raw buffer (later blocks moved down, block count and length lowered) and notes in the pause stash that it did.
Without L5 the TV maps the whole frame the same way: on the LG C1 the bars and the picture area read the same
(5/8/4 of 255 in the TV's own screen grab, before: 0 in the bars, 5/8/4 inside).

### The script

The stub is 2128 bytes in `parse_cmd_line_option` (`0x7eb53688`, 2384 bytes), a command line parser of the Dolby
control path's test harness with no caller in the driver, and 952 bytes in `rpu_payload_dump` (cave 2). All the code
above is at the same addresses in every driver build we have; the data is not (RU 0, USA `+0x90`, a third build
`+0x50`, CXUHD `−0x8`), and inside the first cave function only the first 2176 bytes are the same everywhere, which
is why the stub must stay below that; the script always writes and restores all 2176 (the stub, then the function's
own bytes), so `off` is exact also over an earlier version. The stub's last six words are its data addresses. `dvcm.sh` reads them from literal pools of the driver's own code
(`_OSD_PLA_GetEnable`, `VDP_HalGetFbAtIsrW`, `dovi_set_out_res`, `OSD_PLA_GetFirstRegion`, `OSD_RGN_LIST_GetHead`,
`OSD_RGN_GetAdd`) and requires all six to be moved by the same amount.

Checked before anything is written: the words around every site, the first words of every function and join the
stub branches to, the instructions that load the six addresses and the region header getters (field offsets), the
kernel's linear mapping, every site (stock or hooked) and both caves (stock or this stub). The kernel functions cave
2 calls or relies on (`kmap_atomic_pfn`, `__kunmap_atomic`, `get_drvmem_ch3_mem` for the ch3 globals' addresses)
are checked by their bytes; with any other kernel cave 2 goes in with `c4_hiset`'s first word a branch to "skip the
region" (graphics outside the linear map not read, as up to v2.1.1) and `check` says so. A driver with hooks into
either cave and other cave contents is another version of this patch (`other`): `on` first restores stock. `on` writes
cave 2, cave 1, then the hooks (reset next to last, without it the others find no magic and do nothing; the vsync
hook last), then the three CM 2.9 words; `off` goes the other way and restores both caves. `build.sh` assembles
`dvcm.S`, compares both caves with the hex in the script plus the RU addresses, checks the hook words against the
stub's symbols and that each part fits.

Tested: the script on every driver image (also over the previous version, and back to a byte-identical stock image);
on each patched image the L5 code in an emulator (55 cases, with ch3 bitmaps behind an emulated `kmap_atomic_pfn`
that really maps and unmaps each page, so any read outside a live mapping faults, plus 18 cases of the pause path
and the screen saver) and the parser, converter and HDMI writer on every RPU of a CM 4.0 file against `dovi_tool`'s
decode, also with the screen saver up (the same blocks without L5); on the RU player against the TV's own player
(README, Tests).

## Part 2d: audio DSP decoders (`bdpaudec.db`, v1.7.0)

`bdpdrv.ko` loads the audio DSP's decoder from `/res/bdpaudec.db` at the start of every playback
(`i4LoadDecoderFromDb`): a u32 count, then entries `{char name[32]; u32 version; u32 sections; u32 offset}`; at the
offset, per section a u32 size, the code and a u32 checksum. Firmware 65 changed three decoders: `alacdec`,
`truehd_dec` and `EAC3dec_1st`. Its `alacdec` (same version number) is slower: 192 kHz/24-bit ALAC from Apple's
encoder (predictor order 8) runs past the DSP's real-time limit and crackles. The same frames at a lower sample rate,
and ffmpeg encodes (order 6 or less), play clean.

`src/audio/alacdec.bin` is the `alacdec` entry of firmware 56 and 60 (identical in both). At install time the
installer appends it to the player's own `bdpaudec.db` (only the stock v65 file, md5 `0abee82b…`, the same in every
known region and on the CXUHD) and points entry 28 (`alacdec`, offset field at byte 1276) at it; the result must have
md5 `31b1901f…`. Every other decoder, TrueHD and E-AC3 included, stays the firmware 65 one. The boot wrapper links
`/res/bdpaudec.db` to that file (RAM only; not when a fail-safe skips the patches).


It is gated on the `liblp.so` md5 and on a layout of the running player program (see
[Player program layouts](#player-program-layouts)). It writes into the running player through `/proc/<pid>/mem`.
The addresses below are those of the RU program.

| What | Where | Change |
|---|---|---|
| Rendered text colour table (ARGB, 24 entries = the menu grid) | bdpprog `.data` `0x01238c20` | slots 9, 11 → `A0A0A0`, `686868`; slots 18–23 → `C8`, `B4`, `A0`, `88`, `68`, `48` grey |
| Palette mirror (RGBA, entries 10..33) | liblp `0x6aa790` + runtime base | same values |
| Glyph render flags | bdpprog `0x4cbfdc` (ARM) | `movw r2,#0x1004` (RENDER\|MONOCHROME) → `mov r2,#6` (RENDER\|NO_HINTING) |
| Outline colour row | bdpprog `0x8da2a4` (Thumb) | `adds r3,#0x1c` → `#0x1d` (options = palette 29..34, last = black) |
| Outline preview colours | bdpprog `0x1238c80` | `B4`, `A0`, `88`, `68`, `48`, `000000` |
| Outline (edge) width | liblp `0x584998` (5 instructions) + `0x584ad8` | 1 → 2 |

Every instruction patch checks the expected original (or already patched) bytes first; the colour tables are written
only when their md5 is the stock one (120 bytes of table + preview in bdpprog, 96 bytes of the liblp mirror).

**Menu squares:** `image_bdp83.bin` is a container with a 282-entry index (`u16 w, u16 h, u32, u32, u32 size,
u32 offset`, 20 bytes each, after a `u32` count). Entries 216..239 are the 56×30 subtitle-colour squares. The
installer:
1. copies the player's own `/mnt/rootfs_normal/res/image_bdp83.bin` (md5 `463cec55…`, identical in every regional
   v65 firmware);
2. writes the 8 shipped squares over entries 225, 227 and 234–239, zero-fills the rest of each old square and
   updates the size fields;
3. accepts the result only if its md5 is `44bedb87…`.

At boot the wrapper replaces the `/res` symlink by a directory of symlinks and points `image_bdp83.bin` at the rebuilt
file. This happens in RAM, so the root filesystem is never written.

## Part 4: factory menu shortcut (`fpage.sh`)

The Factory Page is built by the Playback Setup key handler `FUN_008482f8` (called from `FUN_00848980`). Its
trigger: the list's highlighted index (widget command `0x1000301d`) must be 1 (Gapless Playback); key `0xbf00e`
(F3 in the CLI key table, which lists code, name pairs) arms it (state `0x13464c4`: `+0x129` armed, `+0x12a` count,
`+0x12b..` buffer, cleared); keys `0xbf010` (F5) and `0xbf016` (F11) are stored as `key - 0xc` and compared with
`{4, 10}` (`0x123887a`, 2 bytes); any other key disarms. On a match it clears the firmware-update tag check flag
`0x12515d9`, builds the page in the Setup widget block `0x134512c` and runs `ipcd_exec("inetd")`. Digit keys are
`0x10030..0x10039`.

| Site | Original | Patched |
|---|---|---|
| `0x8483bc` literal | `0x000bf010` (F5) | `0x00010030` (`0`) |
| `0x84838a` | `adds r1,#6` (F11 = F5 + 6) | `adds r1,#0` (`0`) |
| `0x8483cc` | `beq.w 0x848966` (not armed: return) | `beq.w 0x848394` (arm: `r2` = state address, non-zero; `r3` = 0) |
| `0x8483e2` | `movs r2,#2` (compare length) | `movs r2,#3` |
| `0x8486a4` literal | `0x0123887a` (`{4,10}`) | `0x00fe77e5`: three `0x24` bytes (`'0' - 0xc`) in a read-only table |

So the first 0 arms, the next three fill the buffer and match. F3 (`0x10028` after the change) can no longer arm it.
These are the RU addresses; the jb_overlay V3 copy (`82e04bcf`: 40 bytes differ, `res` → `tmp` in five resource paths
and a few `.text1` patches) and the USA jailbreak's program (`a351825d`) have the same ones.

**Older stock trigger (Cambridge CXUHD 66-0614, `FUN_00835374`):** the same page builder with the trigger Oppo used
before: with index 1 highlighted, a digit `0x10030..0x10039` is shifted into a 4-byte buffer as `key - 0x30`
(state `0x131f13c`: `+0xa9` armed, `+0xaa..0xad` buffer) once armed, key `0xbf003` (BLUE in the program's CLI key
table) arms, any other key disarms, and the buffer is compared with `02 04 05 08` (`0x1212355`). So BLUE 2 4 5 8 opens
the page with the normal remote and nothing is patched: `fpage.sh` names the keys and exits with 2, the installer
reports the part as "not needed". `fpage.sh` finds the player by name, picks the layout of the running
program and writes through `/proc/<pid>/mem`, after checking every site holds the original or the patched bytes.

## Part 5: video options in the player program (`vidopt.sh`, v2.0.2)

RAM patches of `bdpprog.1`, applied by `dvmkv.sh` as soon as the process exists (before `liblp.so` is even mapped:
the program picks its first HDMI output about 9 s after boot and keeps it until something is played). Options come
from `options.txt` (the stick's `oppo-dv-mkv-options.txt`); `vidopt.sh apply | off | status | check | get NAME`.
Addresses below are the RU program's; the tables are generated per program (next section).

**`native_25p`, the program half.** `FUN_007cf354` switches the HDMI output. In its Source Direct case (0x11) the
rates 25/29.97/30 are doubled for every output below 2160 lines: `cmp.w r3, #0x870` at `0x7cf550`. The limit
becomes `#0x438`: 1080-line outputs keep the source rate, 720/576/480 are still doubled (HDMI has no 25/30 Hz modes
for them). The other half is in liblp (Part 1d). The rate codes of the source description (`+0x44`): 1 = 60,
2 = 59.94, 3 = 50, 4 = 30, 5 = 29.97, 6 = 25, 7 = 24, 8 = 23.976.

**`menu_refresh`.** With nothing playing ("idle") the PAL programs (RU, EU, AU) test "last rate was 50" before
"idle" in Auto / UHD Auto and prefer 2160p50; 1080p Auto prefers 1080p50; Source Direct idle is a constant 3
(50 Hz). The idle rate is otherwise the rate of the last output, hence 25 Hz menus after a 2160p25 film. Three
sites: `mov.w r3, #3` -> `#1` at `0x7cf4d4`, and the compare chains at `0x7cf604` (14 bytes) and `0x7cf6ec` (16
bytes) re-ordered in place so that idle is tested first and branches to the 60-first checks the code already has
(for `menu_refresh = 50`, to the 50-first ones). The US-family programs (US, JP, CN, TW) are built differently and
already prefer 60 Hz: no layout, the option reports "not supported".

**`default_language`.** Four halfwords in `.data` between the constants `01 02 01 01 02 00` and `01 01 "OPPO_PLA"`
(`0x12321ee`): OSD, disc menu, audio and subtitle language, as indexes into the program's 10-byte ISO 639 table
(`0x7e` English, `0x16c` Russian, `0x50` Chinese, `0x1e4` Auto). RU has `6c01` four times, EU/AU/US `7e00 7e00 7e00 e401`,
CN `5000` four times, TW `e601 7e00 7e00 5000`. `0x1e6` lies past the end of the ISO table (`0x1e4` entries): it is the
Traditional Chinese entry of the menu language list (`2, 7e 6d 8d 193 cc 19e 76 15c 50 1e6 cf 16c 1e4` at `0x122670c`
in the RU program; the same list in every program we hold, CXUHD without Polish), and is used for the OSD only.
`zh-tw` writes the TW set.
Setup > Reset Factory Defaults (`FUN_00888bb8`) resets the settings items from these at run time, so the RAM patch
is what a reset reads. The reset the firmware does by itself at boot when its settings fail their check runs before
the patch.

`findsites.py` finds the Source Direct block and the output-switch block as wildcarded patterns from the reference
and the language words by their two neighbours; `mklayouts.py` writes the three tables (`L25`, `LHZ`, `LLANG`) into
`vidopt.sh`, each line with a fingerprint of the block it patches. A site that holds neither the original nor one of
our own values is reported as "unexpected" and nothing is written.

## Part 6: boot message (`bootmsg.sh`, `bootmsg.bin`, v2.1.0)

Addresses: the RU 65-0131 player program; its jailbreak copies (RU and USA jailbreak, jb_overlay V3, rebranded
clones) have the same main code, and `bootmsg.sh` checks fingerprints of everything below before writing.

**The popup.** `misc_view_dv_lock_tip_show_frame` (`FUN_0080cdcc`, Thumb) is the tip "Zoom is not available for
Dolby Vision content.": case 4 builds the text with sprintf, converts it (`c_uc_ps_to_w2s`) and sets it on the text
widget (`c_wgl_do_cmd(h, 0x400f1402 SETTEXT, w2s, len)`), moves the icon (`c_wgl_move`), then shows the frame for
4 s with `0x00ac8344` (show with timeout, Thumb; hide callback `_misc_dv_lock_tip_ui_timeout_cb_wgl` `0x0080cd35`).
When that fails (it does at the home menu: the frame is shown, but its timer is not registered) it uses its own
timer instead: `x_timer_start(*0x01344a6c, ms, 1, 0x0080cd81, 0)`. The widgets, in the misc view's table at
`0x01344c0c`:

| Handle at | Widget | Created by | Rectangle (parent) |
|---|---|---|---|
| `0x01344c74` (+0x68) | `h_id_frame_dv_lock_info` | `FUN_00813cd0` | at 100,43 on the screen |
| `0x01344c78` (+0x6c) | the red "not allowed" icon | `FUN_00813dd4` | moved by the tip to {1611, 18, 1700, 68} |
| `0x01344c7c` (+0x70) | `h_id_frame_dv_lock_info_bg` (the bar) | `FUN_00813f88` | {200, 800, 1520, 920} |
| `0x01344c80` (+0x74) | `h_id_text_dv_lock_info` | `FUN_008140ec` | {0, 0, 1320, 120} in the bar |

Oppo's code shows this tip from several threads (playback key handlers, a timer thread), so the widget calls work
outside the misc view's own thread.

**Getting there.** A shell script cannot call into the player, and no idle code path of the player reads anything
we control. `usleep` is a PLT import (`0x0003294c`, GOT slot `0x011d9224`) that the RS-232 thread
(`FUN_007e3124`: `read` the port, `usleep(100000)`, forever; default pthread stack) and other threads call all the
time. While a message is pending, `bootmsg.sh` points the GOT slot at `bm_usleep` in the stub; the first thread that
comes through claims the request (`ldrex`/`strex`), runs the step and continues into the real `usleep`. The slot is
written with one aligned 4-byte write and put back as soon as the message has been shown and reset.

**The stub** (`src/bootmsg/bootmsg.c`, 560 bytes at `0x01c07800`, in the jailbreak's free tail of its RWX `.text1`
segment, after the DLNA hook): a 160-byte header the script writes (magic `BMSG`, state, the original `usleep`,
duration, results, bar position, 128-byte text), then the code.

| State | Set by | Step |
|---|---|---|
| 1 -> 2 -> 3 | `bootmsg.sh show` | set the text, hide the icon (`c_wgl_set_visibility(icon, 2)`), move the bar to y 437 (the middle of a 1080-line screen), show the frame for the duration (stock timer fallback as above) |
| 4 -> 5 -> 6 | `bootmsg.sh`, after the duration | bar back to {200, 800, 1520, 920}, icon visible again, so Oppo's own tip looks as before |

`bootmsg.sh show` waits for the player and for the frame handle (the widgets exist), and until 25 s of uptime;
`dvmkv.sh` runs it in the background at the end of the boot with "all patches loaded" or the parts that did not
load; the boot wrapper runs it on the boot the fail-safe skips the patches. A part did not load when its script
exits non-zero or prints a failure ("unexpected", "failed", "mismatch", ...); "not supported on this player program"
of a video option is known at install time and does not count.

Checked before anything is written (fingerprints of the program file): the tip function and both hide callbacks,
the show-with-timeout helper, the bar's creation code (its rectangle is put back), the exported stubs used
(`c_strlen`, `c_uc_ps_to_w2s`, `c_uc_w2s_strlen`, `c_wgl_do_cmd`, `c_wgl_move`, `c_wgl_set_visibility`,
`x_timer_start`/`stop`) and the `usleep` PLT entry; the stub's place must be zero or hold this stub; the GOT slot
must hold a resolved address.

## Part 7: DLNA disc images (`dlnaiso`, `dlnaiso.sh`, `dmrhook.sh`, `dmrhook.bin`, v2.1.0)

**Why a disc image showed a black screen over DLNA.** DLNA playback (renderer pushes and the browser) goes
`bd_play_dlna_media_file` -> the plain stream player; it never reaches `bd_play_ISO_and_file`, the jailbreak's ISO
player (`0x01c02d78`, `.text1`), which runs `losetup /dev/loop1 <path>`, `mount /dev/loop1 /mnt/iso` and plays
`/mnt/iso` as a disc. That path only needs a file the kernel can open.

**The server** (`src/dlnaiso/dlnaiso.c`, static ARM, musl): a read-only NFSv3 + MOUNT v3 server on
127.0.0.1:20490 (no portmapper; `dlnaiso mount` passes port and mountport to the kernel's NFS client: `vers=3,
tcp, soft, rsize=1M, nordirplus`). Every `/tmp/dlnaiso/<name>.url` is a file `<name>` in `/mnt/dlnaiso`; reads become
HTTP range requests in 1 MB blocks (24-block LRU cache, 3 fetch threads, read-ahead on sequential reads, four read
positions tracked for the BL and EL streams of a UHD disc). The root file handle is accepted whatever the server's
start time, so a restarted server revives an old mount. A URL with a login is sent with HTTP Basic auth and logged
without it.

**Disc folders:** a URL with a `/BDMV/` or `/VIDEO_TS/` path part, or a folder URL ending in `/`, is listed with
WebDAV `PROPFIND` (`Depth: infinity` per top folder, `Depth: 1` folder by folder as fallback; only `BDMV`,
`CERTIFICATE`, `AACS`, `VIDEO_TS`, `AUDIO_TS`) and published as a UDF 2.01 image built in memory: VRS at sectors
16-18, main and reserve VDS at 32 and 48 (PVD, IUVD, PD, LVD, USD, TD), LVID at 64, AVDP at 256 and at the last
sector, then the file set. Every file's data starts on its own 1 MB image block, so one cache block is one range
request of one file.

**The hook** (`src/dlnaiso/hook`, 2949 bytes at `0x01c06000` + 2.4 KB of data, `.text1`):

| Site | Original | Change |
|---|---|---|
| `0x944484` (DLNA player start, pushes and browser) | `push.w {r4-r9,lr}; mov r4,r0; sub sp,#0x10c` | `ldr.w pc,[pc]` -> `dmr_try`: a disc image (MIME, extension, `BDMV`/`VIDEO_TS` link) is published with `ipcd_exec("sh /tmp/dlnaiso.sh dmrN URL")` and played with `bd_play_ISO_and_file("/mnt/dlnaiso/dmrN.iso")`; anything else continues in the stock function |
| `0x946318` (`lu_dmr_player_msg_cb`: play, pause, stop, seek from the control point) | `push.w {r4-r8,lr}; movs r6,#0; sub sp,#0x100` | `dmc_try`: while a disc plays, Pause, Play and Stop become remote keys (`0x0071410c`); a status thread reports PLAYING / PAUSED / STOPPED and the position (`c_pbmg_pbc_stt_get`, `c_pbmg_time_info_get`, the disc menu as `00:00:00`) through the DMR library's state strings |
| `0xc04628`, `0xc04630` (browser classifier extensions) | `".mpe"`, `".xvid"` | `".iso"`, `"blurayiso"` |
| `0xc045cc`, `0xc045d4` | `movs r4,#0x23` / `#0x25` | `movs r4,#0x3b`: DLNA type 0x3b, shown with the ISO tag and label |
| `0xc04fea`, `0xc05110` (item name) | `tbb` entry `0x72`, `".xvid"` | `0x49` (the type 0x25 code), `".iso"`: without it the row is empty |
| `0x1c004ac` (jailbreak browser `play_by_index`) | `beq` ISO branch | `jb_isofix`: `/dlna/` paths take the normal route (the jailbreak would loop-mount the `/dlna/` path) |

`dmrhook.sh` checks fingerprints of the program file (the PLT entries used, the player functions called, both hooked
functions, the classifier and name code, the jailbreak's `play_by_index` and ISO player entry), the original or
patched bytes at every site and a zero (or this hook's) code area before writing. `dlnaiso.sh --boot` (from
`dvmkv.sh`) starts the server, mounts `/mnt/dlnaiso`, writes `/tmp/dlnaiso.sh` (what the hook runs) and turns the
hook on.

## Part 8: Setup > Extras page (`xtmenu.sh`, `xtload.bin`, `xtmenu.bin`, v2.1.2)

Addresses: the RU 65-0131 player program and its jailbreak copies (same main code); `xtmenu.sh check` compares
fingerprints of every function, table and descriptor used (file offset, length, md5) before anything is written.

**Setup's menus.** The Setup app (handle at `0x01345120`, globals at `0x0134512c`) builds its pages with BBK's
table-driven `wgl_menu` widget (type `0x3cf`). The category list is the descriptor at `0x0126aed4` (0x38 bytes: menu
id, style, content type, item height / width / gap / count, items of 0x14 bytes with column data and a sub-descriptor,
columns, rows per page, runtime pointer). Callbacks are registered per menu id and event (table `0x012552a4`,
registry `0x012a6a68`, `menu_reg_cb_entries` `0x0066e08c`): 0 select, 1 pre-create, 2 highlight, 3 get focus,
4 lose focus. Setup's message handler (`0x00824120`) runs Oppo's own key layer first (`0x0003f260` down, `0x0003f880`
up, `0x0003ffc8` right / OK on a row that opens something, `0x0004026c` left), which keeps the rows in its own bytes
(`0x0134756f` category, `0x01347576` page row, `0x01347578` option row), computes where the highlight bar goes
(`0x00823fa0` into `0x012388ec`) and has Setup's message 7 move the focus (`0x0134799f`: 5 into a page, 6 into an
option list).

**Loading.** `xtmenu.sh on` (from `dvmkv.sh`) uses a 156-byte loader stub in the jailbreak's free `.text1` tail
(`0x01c07b00`), reached through the `usleep` GOT slot like the [boot message](#part-6-boot-message-bootmsgsh-bootmsgbin-v210):
it maps 64 KiB RWX at `0x01b80000` (unused gap between the program's `.bss` and `.text1`; `xtmenu.sh` reads the
maps file first and refuses if anything is there), copies `xtmenu.bin` there and runs its init once. The init only
works on memory: it reads `options.txt`, builds the page and option-list descriptors (Playback Setup's columns and
Auto Play Mode's list columns reused), registers their callbacks (ids `0x1f0`..`0x1f7`, unused), points the category
list's events 0, 2 and 3 at wrappers and Setup's message handler (its app record + 0xd0) at a jump stub, then sends
Setup a message. Widgets are changed only in the Setup thread (a change from another thread deadlocked with a
repaint): there the row is inserted before Exit (`0x10003030`), Oppo's two 7-row limits in the key layer are
patched to 8 (`cmp r1,#5` at `0x0003f2b2`, `movs r2,#6` at `0x0003f8ea`; the box reset at `0x00840516`), the list
shows 8 rows, and the category box (a fixed 484x632 bitmap, Setup image 107) is drawn from a stretchable template
of the same bitmap (`c_wgl_img_tpl_create` `0x006aecb4`) one row taller. Every other message jumps on to Oppo's
handler.

**The callbacks** copy Oppo's: the page those of Playback Setup (styles, help line, hints, the frame `G+0x3c`, the
line under the category), the option lists those of Auto Play Mode. One rule matters: a page creates the option list
of its highlighted row at once, hidden (`wgl_menu` `0x00669f68`, style bit `0x10000000`), also while it is getting the
focus. The lists' pre-create and focus callbacks therefore only set the check mark (`0x10003021`), never a
highlight, as Oppo's do (`0x0084e754`, `0x0084ea20`); Setup highlights the row when the list really opens. A
highlight there ran the list's highlight callback with the shared "just got the focus" flag (`0x013464c4+0x26`) still
set, and the page then kept the frame of an option list and the bar on the category.

**Saving and switching.** A chosen value rewrites `options.txt` (each option's `key = value` line replaced, missing
ones added at the end, other lines kept; written to `options.txt.tmp`, `fsync`, `rename`). `dv_mkv`, `dv_l5` and
`forced_subs` (v2.2.0: `dvhook.sh fsaddr`, the `fopt` byte of Part 1f's state, header +176) are switched in the
running patches at once; `xtmenu.sh` hands over where: `dvhook.sh dvaddr` (a flag byte in dvhook's
state in liblp, offset 0x48: 1 = the MKV hook leaves the file to the player, as `dvhook.sh dv off` does) and
`dvcm.sh l5pa` (the physical address of the one instruction in dvcm's driver stub that keeps L5: `sub r3,r2,#6`,
`0xe2423006`; Oppo's `sub r3,r2,#5`, `0xe2423005`, drops it, as `dvcm.sh l5 off` does; written through `/dev/mem`
only when one of the two values is there). The other options are read at boot as before.

Strings: the page's own texts are in the code (`src/setupmenu/xtext.h`, 12 languages in Setup's order: en de fr es it
sv nl pl zh-CN zh-TW ja ru, chosen by Setup's language index `GW(0x14)`, the same one `osdmsg.bin` strings use); On and
Off are Oppo's strings 1553 / 1554 of `osdmsg.bin` (table `0x01a55cd4`, `[id * 12 + language]`). After a change of the player's language Setup writes its own
category texts into rows 0..6 (its row 6 is Exit, string 1481), so every highlight / focus of the category list first
puts back row 6 (Extras) and row 7 (string 1481) and refreshes the page and option-list texts (v2.2.0). The fonts
for Chinese, Japanese and Russian menus are loaded at boot (Oppo asks for a restart); every text was checked on the
TV in those fonts.

## Part 9: SMB2 / SMB3 shares (`smbbr`, `smbbr.sh`, v2.3.0)

**Stock.** The kernel's `cifs` (3.10.26, built in) knows `vers=1.0` only: an SMB2 server answers -EOPNOTSUPP (95), `vers=2.0`
and up are -EINVAL. The player program runs shell commands through its `ipcd` daemon for everything else (RU 65-0131,
`smb.c`, 0x6ef000-0x6f4500): `nmblookup \*`, `smbtree -b -D`, `nmblookup -A IP...` and `nmblookup GROUP` to find servers,
`net rpc share list -S IP -U 'dom/user%pass' -l` to log in, `mount -t cifs '//IP/SHARE' '/mnt/cifs1' -o ro,...,noserverino,
rsize=49152` (up to 4 times), `umount.cifs -l`, then `rm -rf` of the mount directory. After a mount it reads /proc/mounts and only
looks for the directory (`" " + path`), not the type. Output that contains `: NT_STATUS_LOGON_FAILURE` (login) or `: Permission
denied` (mount) opens the login box. Commands by name (`[m]ount`, `[n]et rpc`, ...) are killed after 30 / 240 s.

**`smbbr.sh on`** (first thing in `dvmkv.sh`, no player program code): a tmpfs on `/tmp/smbbr` (a bind mount's source cannot be
in the rootfs, EINVAL), the real `net`, `nmblookup`, `umount.cifs`, `mount` bound to `/tmp/smbbr/real/`, then `smbbr` bound
over all four, `mount` last. `mount -V` must answer the same as before, or everything is undone. `-n`: no /etc/mtab.

**`smbbr`** (`src/smb`, static ARM, musl) acts by the name it is called with, and starts the real program unless the command line
is one of those above:

- `nmblookup *`: real answer + servers found by a TCP 445 scan of the player's own network (/24 at most, 0.9 s). Name and
  group come from the NTLM challenge of an SMB2 session setup (no account needed). `-A IP` and `GROUP` answer from that scan for
  servers without NetBIOS.
- `net rpc share list`: real one first; when it fails, SMB2/3 session, `NetrShareEnum` level 1, printed in the same format.
- `mount -t cifs`: real one first; when it fails, a child (`smbbridge`, own session, password wiped from its arguments) connects
  to the share and serves it as NFSv3 on 127.0.0.1:20491 and up; the parent mounts that read-only (it must be: `rm -rf` above).
  4 SMB connections (3 for data), 32 x 1 MB cache, 10 blocks of read-ahead. Lost connections are retried for 22 s. Cache freed
  20 s, process ended 15 min after the unmount (a lazy unmount can have a paused film behind it).
- `umount.cifs`: `umount2` for our mounts (the real one refuses other file systems).

`hwcrypto.c`: the SoC is a Cortex-A53 in 32-bit mode; AES, PMULL and SHA instructions work although /proc/cpuinfo does not list
them (probed with SIGILL, C code otherwise). AES-CMAC 6594, AES-CCM 2621, SHA-256 1112 Mbit/s (libsmb2's C: 49, 25, 177).

Log: `/tmp/smbbr/log` (no passwords).

**`dvcm` addition (v2.3.0), `c4_full`** (cave 2, called from `c4_l5`): L5 offsets of a release cropped from 16:9 that still count
the cut bars. Source shown whole (x = y = 0), bar = (9/16 x width - height) / 2 > 0, and |top - bar|, |bottom - bar| both <= width / 256:
top = bottom = 0 (example: 3840x1920, L5 107 / 107, bar 120). A genuinely letterboxed picture inside a cropped frame with just that
offset would be taken for one (3840x1920: 2.24:1 to 2.33:1).

## Part 10: HDR10+ (`dvhook.sh`, `hdr10p.sh`, v2.3.0)

`bdpdrv1` has the whole chain: the HEVC decoder copies the ST 2094-40 SEI (`i4VDecH265SEIPsr`, 0x7eb263c8; stream type 4 at
instance +0x6503c), `VDP_Routine` builds the 27-byte VSIF (OUI 90-84-8B) per frame and `vVdpSetHdr10PlusMetadata` sends it when
`bVDPHdr10PlusOutEnable` is set. The player program sets that (0x7ce5ec) when the source type is 5 (HDR10+), the TV's
EDID has the HDR10+ block and HDR Setting is Auto.

- **MKV source type:** liblp gives HDR10 (1). `mkv_scan` looks at the first block of the first HEVC track (`h10_blk`, section `.h10` in
  `vMPCTestPlayMpgThr` 0x5334d8, 0x2e0 bytes): SEI 4, B5 003C 0001 04 before the first slice. `eMPCScomMapVideoHdrType` 0x5275dc
  (HDR10 -> 2) jumps to `k_hdr` -> `h10_map`: 5 for such a file while it plays (option `hdr10plus`). Dolby Vision codecs set 3
  after that.
- **Dolby Vision and HDR10+ in one file:** `k_mmed` in front of dvhook's H2 -> `h10_pick`: profile 7, or 8 with compatibility 1 or 6, and
  HDR10+ found. The TV's dynamic HDR byte is +0x94 of what `c_scom_get_support_format` (0x5e3e88; CXUHD 0x5d87d0) fills in
  (handle at the string table - 0x778c): 0x10 HDR10+, 0x02 Dolby Vision. HDR10+ is taken when the TV has it and it is preferred or
  the TV has no Dolby Vision: the Dolby Vision record is forgotten, as with `dv_mkv = off`. Options byte: struct ml +0xfc.
- **Keyframes (`hdr10p.sh`):** `i4VDecH265SPSPsr` sets the type to 1 (HDR10) at every PQ SPS unless it is 2 (Dolby Vision) or 3. With SEI
  before VPS / SPS / PPS (AUD CLL MDCV T35 VPS SPS PPS) every keyframe became HDR10: VSIF off, SDR / HDR10 packet, on again. 0x7eb22ea4
  `strne` -> `strlo` (only 0 and 1 are set to 1).
- **Mastering display SEI after the HDR10+ SEI (`hdr10p.sh`, v2.4.5):** `i4VDecH265SEIPsr`, payload 137 branch: for a type other
  than 2 / 3 it sets the type to 1 when the transfer is PQ (+0x65044, bic 2 == 0x10), also when the T.35 SEI of the same
  picture came first (AUD T35 MDCV CLL VPS SPS PPS ... IDR, seen in HDR10+ profile B releases): the keyframe went out as HDR10,
  the TV re-synced every 2-3 s (stutter). 0x7eb26564..0x7eb26570 (ldr / ldr / bic / cmp) get condition LO: they run only
  after `cmp type, #2` said 0 or 1, so for type 4 the flags stay NE and `moveq` / `streq` are skipped; the mastering flags
  (+0x65048/9) are still set. Checked on a Hisense: the TV's picture format events at each keyframe are gone.

## Part 11: audio EDID override (`audedid.sh`, v2.3.0)

`fgParserExtEDID` (0x7ebb8bb8) calls `vParserCEADataBlock`, which adds the audio descriptors to `_HdmiSinkAvCap` (0x7eea9788 on RU: +0x54
format mask, +0x58.. per format, +0xd6 speakers). The hook runs it again on a built-in audio and speaker block. The code replaces
`_SetUserAudDecEdid` (console command `hdmi.auddecedid`, unused; 0x7ebd6d38, 0x7ebd6d68 or 0x7ebd6d3c by driver build), so that
command is "apply now": the same block, then `AVD_GetEdid` (the driver's copy), no hot-plug. Do not call `vClearEdidInfo` / `vCheckEDID`
to read the EDID again: it fails outside a real hot-plug and leaves the player without a sink.

## Player program layouts

The player program `bdpprog.1` is built per region; a jailbreak adds its own segment and a few patches but does not
move code, so a jailbroken or jb_overlay copy has the layout of its stock regional program. Across the seven v65
regional programs (RU, EU, AU, CN, TW, JP, US/default) the patched code moves by small amounts:

- the glyph function is identical everywhere (`0x4cbfdc`);
- the outline function moves (`0x8da27c` TW … `0x8da5bc` US);
- the colour tables are at `0x1238c20` (RU, EU, AU, CN, TW) or `0x1241c20` (JP, US: data segment +0x9000);
- the factory-menu trigger spells the region into the firmware version string (`movs r2,#'R'` …), so it differs by
  two immediates between regions, and moves; in the US program extra code before the key compares shifts the first
  literal pool, so its sites are not at one fixed distance from each other and the arming `beq.w` gets another
  offset (`3ff4e3af` instead of `3ff4e2af`); the read-only `"$$$"` the key pattern pointer is moved to also differs.

Two more programs come from testers' full dumps. The USA jailbreak's `bdpprog.1` (`a351825d`) is the RU 65-0131
jailbreak program with 25 bytes changed, all in the jailbreak's own `.text1` (a check skipped and some feature tests
removed), so it uses the RU layout. The Cambridge Audio CXUHD 66-0614 program (`35427c58`, no `.text1`) is an Oppo
build of the same code base where everything moved: glyph flags `0x4c0924`, outline `0x8c1e7c`, colour tables
`0x12126fc`; its factory-menu trigger is the older stock one (see Part 4), so it has a subtitle layout and an entry in
`fpage.sh`'s `STOCK` table instead of a factory-menu layout.

`src/porting/findsites.py` locates every place from the RU jailbreak program: whole functions (glyph, outline) or two
short blocks (factory menu) are turned into patterns with every PC-relative field, call and `movw`/`movt` immediate
wildcarded, searched in the target, and each site is then verified (original bytes, or decoded meaning: the F5 key
literal, the arming `mov.w r3,#0`, the `beq.w` to the same exit as the block's `bne.w`, the `{4,10}` pattern
behind the pointer). The arming branch is re-encoded for the target. When the two factory-menu blocks are missing,
it looks for the older stock trigger block (`OLD_TRIG`, taken from the CXUHD program, PC-relative fields wildcarded)
and decodes the arming key, the digit pattern and its length. `mklayouts.py` groups the programs by identical sites
and fingerprints, per part (a factory-menu error does not drop a program's subtitle layout), and writes the
`LAYOUTS` tables of `subs.sh` and `fpage.sh` and `fpage.sh`'s `STOCK` table (fingerprints of the trigger block, the
arming-key literal and the digit pattern, then the keys); `regen.sh` runs both over the programs in `builds.txt` and
fails if a program does not map completely.

A layout line holds fingerprints (file offset, length, md5 in the program file) of everything it relies on: the two
subtitle functions and the stock colour tables; the factory-menu blocks and the `"$$$"` bytes. On the player the
scripts take the first layout whose fingerprints all match `/proc/<pid>/exe`, so a program changed inside a patched
function matches nothing and is left alone, while one changed elsewhere (another jailbreak build) is still recognised.
The AU program shows why the data fingerprints matter: its factory-menu code is byte-identical to RU's at the same
address, but its read-only data is 8 bytes off, so only the `"$$$"` fingerprint keeps it from using the RU layout.

## Extras hook (v1.7.1)

The last step of `dvmkv.sh` before the 90-second health mark:

```sh
for x in ${OPPODV_EXTRAS:-/mnt/ubi_boot/oppo-dv-mkv-extras}/*/start.sh; do
  [ -f "$x" ] || continue; xd=${x%/start.sh}; n=${xd##*/}
  [ -e "$xd/disable" ] && { log "$n: skipped (disable file)"; continue; }
  ( sh "$x" 2>&1 | while read l; do log "$n: $l"; done ) &
done
```

- It runs only when the wrapper starts `dvmkv.sh`, i.e. when the fail-safes allow patches (no `disable`, bootcount
  below 2). A player crash within 120 s of a patched start disables everything, extras included.
- Each extra runs in its own background subshell: a hung `start.sh` can't delay the health mark, so it can't make
  the bootcount fail-safe switch oppo-dv-mkv's patches off. Its output still reaches `dvmkv.log` while it runs.
- Extras must stay off the sites listed in this document (liblp.so hooks, the bdpdrv1 code cave and hooks, the
  splitter.ko stub, the player program's subtitle and menu sites) and off `/res` swaps that the wrapper makes.
- `OPPODV_EXTRAS` overrides the folder (tests).

## Debugging tips (for developers)

- The kernel log goes to `/proc/kmsg`.
  - `busybox dmesg` only holds a few hundred lines, and the player floods it.
  - To capture everything up to a hard lock, stream it to a PC:
    on the player `cat /proc/kmsg | busybox nc -l -p 5556`, and on the PC `nc <player-ip> 5556 > log`.
- The stock `dd` segfaults on large reads from `/dev/mem`. Single words and small ranges are fine.
- Useful log lines:
  - `[VDEC]: [H265-1]: Dec Err` (EL decode error);
  - `Decode Timeout` (BL);
  - `[DOVI]HDMI EDID inf:e d` (the display supports DV) versus `inf:0 0` (failed EDID read: no DV output);
  - `SDR -> DOVI` (DV output started);
  - `[VDP1] Dovi VDP2 Disable and disable Composer EL` (EL plane off).

## Offline alternative

`docs/unwraprest.py` makes the equivalent change offline on a raw HEVC elementary stream (it drops the 2-byte wrapper from every continuation slice instead of zeroing it in place):

```
python3 unwraprest.py in.hevc out.hevc
```

A single-stream P7 TS with a DOVI descriptor, built from the output, plays as FEL Dolby Vision on **stock** firmware.
It does not help with MKV, because the MKV splitter then puts the unwrapped EL slices into the base layer. It is
kept for reference only.

## Part 12: UOP Free and Auto Region (`uopfree.sh`, `bdregion.sh`, `bdhook.bin`, `bdregiond`, v2.4.0)

Ports of autoABC / UOPfree (DamnFine815, MIT), as own source in `src/uopfree` and `src/bdregion`.

- **UOP Free:** the word at `0x1281638` in the player program (0 = the disc's rules, 1 = free, 2 = everything
  prohibited) is read at every key; `uopfree.sh` sets it to 1. The Extras row writes it at once.
- **Auto Region:** the region code byte at `0x12346fc` (01 A, 02 B, 03 C, ff = the player's own) is copied to PSR20
  only when a disc loads. `bdhook.bin` (at `0x1c03a00`) has two parts: a branch at the start of
  `Java_org_bluray_system_RegisterAccess_nGetPSR` (`0x2aefc0`) that answers PSR20 for physical BD-J discs from a
  mailbox the daemon fills (8 s time-out, then the original), and a wrapper on the `ipcd_exec` GOT entry
  (`0x11d8e40`) that, after the player mounts a disc image on `/mnt/iso` or links a folder to `/mnt/link`, asks the
  daemon to set the region before the disc starts. `bdregiond` finds the region with `bdregion` (HDMV region program
  simulation, BD-J configuration files and `()Z` region methods in a small JVM), `bdhdmv` (the two common HDMV
  patterns) and `bdcallgraph` (BD-J call graph), each checked against the original tools with thousands of generated
  discs (0 differences).
- With `/mnt/ubi_boot/autoABC` (or a standalone UOPfree: `/mnt/ubi_boot/UOPfree`, `bluray_uop`) present, `dvmkv.sh`
  starts neither, and the Extras page only saves the options. Since v2.4.1 `install.sh` refuses to install while
  either is there (also autoABC's launcher as the boot hook, or an older install chained to it); uninstalling still
  gives a chained autoABC its boot hook back.

## Part 13: external subtitles of disc images (`extsub.sh`, `extsub.bin`, `extmulti.bin`, v2.4.0)

The player's disc module (`playback_disc_extern_subtitle.c`, `0x93ee00`-`0x941960`, state at `0x134d2e0`) has its
own external-subtitle path for discs, separate from liblp's for video files. At disc start `FUN_0093f464(path)`
turns `Title.iso` (or a folder `Title`) into `Title.srt`, then `.ssa`, `.ass`, `.smi`, keeps the first that exists
at `+0x4d4` and its type at `+0x4d0`. Every subtitle list then adds **one** entry after the disc's own streams
(byte `0x1970136`), named "Other"; choosing it starts `SubParseThread` (`0x940bf8`), which parses the file into a
list of cues at `+0x4e0` (records of 0x114 bytes: start ms, end ms, 256 bytes of text, length, index, next).

- **Tags:** the SRT (`0x940050`, UTF-16 `0x940230`) and SSA/ASS (`0x93fea0`) parsers only skipped one `<i>`, `<b>`,
  `<u>` or `<font ` at the start of a line; their cue clean-up `0x93fc58` (142 bytes: `\N` line breaks, `{\...}`
  blocks) is replaced by `extsub.bin` (140 bytes), which also removes every `<tag ...>` and `</tag>`.
- **LF line ends:** the SRT parser reads lines with `fgets` and writes a space over `s[len-2]` when the line ends in
  `\n` **or** `s[len-2]` is `\r`; for LF-only files that was the last character. The branch at `0x940148` (`bne` ->
  `b`) leaves only the `\r` case.
- **Several files:** `extmulti.bin` sits in a 64 KiB RWX region at `0x1b90000`, mapped through the Extras page's
  loader stub. `es_setpath` replaces `FUN_0093f464` (an 8-byte `ldr.w pc, [pc, #k]` jump at its start): it lists
  the folder, keeps `Title.*.{srt,ass,ssa,smi}` (bare name first), reads the language from the name (ISO 639-1 / 639-2
  through the player's own tables `0xac7b48` / `0xac7b88`, or the English name) and puts the first file at `+0x4d4`
  as before. Eight more jumps make the lists count N files instead of one and name them: the popup's build
  (`0xa93c58`) and refresh (`0xa94772`), the name function `0xa936ac` (`0xa93748` total, `0xa93768` the file
  entries' names), the selection (`0xa942ac` current entry, `0xa94344`: a file entry points `+0x4d4` at that file,
  through `c_mem_alloc`, and starts the parse thread) and the info banner (`0x8f4806` name, `0x8f4b90` total). Each
  place is checked against its original 8 bytes; `extsub.sh off` puts them back. The phone app's list
  (`bd_request_get_subtt_menu_list`, `0xaadd54`) still counts one file.
- **Title change (next version):** the player's "pb_reset" (`0x93fda0`) runs when a title or episode ends (BD message
  0x23 with no video stream, `0xaf835c`), on a disc subtitle stream message (0x27, `0xaf8756`), when a disc menu is
  shown (0x40, `0xaf87c2`), on DVD's two equivalents (`0x8b8a10`, `0x8b8aa4`), and on stop / media start / unmount.
  While the file subtitle is shown it hides it and frees `+0x4d4` (`FUN_0093f628`); only the next disc open set it
  again, so after an episode or the Top Menu every file was gone from the lists until the image was stopped and started
  again. A 10th jump replaces `FUN_0093f628` with `es_reset` (stub `t9`, which passes pb_reset's return address from
  `[sp, #12]`): for the in-playback resets listed above, while the image is mounted (byte `0x1c05a04`), the path is
  kept; every other caller frees it as before. The subtitle is still switched off (as stock does); choosing a file
  again works at once. A stop also passes through the end-of-title message, so the path now stays after a stop with
  the subtitle on, which is what the player already did after a stop with it off (the next image open replaces it).

## Part 14: discs unload liblp.so and the splitter module (`rowstub.S`, `dvmkv.sh relp`, v2.4.1)

**What the player does.** While a disc (physical, or an image it plays through the disc path) plays, `bdpprog.1`
unloads `liblp.so`; its range is then reused, e.g. by a `/dev/bdkmem` mapping (`rwxs`, device memory). When the disc
stops, liblp is loaded again at another address (seen: `3bf4f000` -> `2e32c000` -> `2e0b4000`), as a fresh copy
without any RAM patch. The `splitter` kernel module is unloaded and loaded again with it (here at the same address),
also fresh: `hvccfix`, `ftrfix` and `mp4elfix` read `off` afterwards. All of this predates v2.3.0; until v2.4.1 every
liblp and splitter fix stayed off after a disc until the next restart.

**The v2.3.0 remote bug.** The subtitle menu row patch (Part 1, v2.3.0: `ROWS`, RU `0xa93b88`) put `ldr.w pc, [pc]`
with liblp's `r_row` address into the player program. With liblp gone, SUBTITLE on a disc ran `/dev/bdkmem` contents
as code: the thread that handles the keys died, the rest of the player went on (IP status queries answered, an IP
`#SUB` got no reply, no forbidden sign), and every later key was ignored. Restoring the 12 stock bytes in RAM made the
same disc work.

**The trampoline** (`src/liblp/rowstub.S`, 240 bytes, no relocations, at `0x1c07700` in the jailbreak's free
`.text1`, between the DLNA hook and the boot message stub; programs without `.text1` get no row patch). Header: magic
`RROW`, target (`r_row`, 0 = off), the 8 bytes expected there, the return address (`ROW - 0x12 + 1`), a counter of
stock paths taken. The site jumps to the entry (+24). It reads the target's first 8 bytes with `process_vm_readv` on
its own pid (syscall 376; `EFAULT` instead of a fault for an unmapped range or device memory) and jumps to `r_row`
only when they match; otherwise it does the stock thing at the site (a final `" "` on the row text at `sp+0x98`) and
returns. `dvhook.sh on` writes the stub (place zero or ours), the header, then the site; `off` clears the target.

**Pointers into an earlier liblp.** The Atmos names (Part 1, `SDDS` list and osdmsg string 936) are pointers from the
program into liblp's bss. After a reload they point into the old range; they are only read for audio code 8, which
only a patched liblp produces, so nothing reads them before they are set again. `dvhook.sh` keeps the bases it armed
in `/tmp/dvhook.bases` and treats a pointer into any of them as its own (`ours`): `on` points it at the new copy,
`off` puts the stock value back, and the saved stock 936 table (`/tmp/dvhook-s936.bin`) is never overwritten with old
pointers. The Setup > Extras page keeps the absolute addresses of the Dolby Vision and forced_subs bytes (Part 8):
`xtmenu.sh live` sets them to 0 while liblp is gone (the page then only saves) and to the new ones when it is back.

**Putting everything back.** `dvmkv.sh` writes `/tmp/oppodv-lpwatch.sh` and runs it with no file open (only
`/dev/null` and its own script in `/tmp`, cwd `/`; nothing of ours may hold `/mnt/ubi_boot` while the player is
switched off). Every second it compares liblp's maps line and the splitter's address in `/proc/modules`; on a change
it runs `dvmkv.sh relp` (output appended to `dvmkv.log`): liblp gone -> `xtmenu.sh live`; liblp back -> wait for the
`subs.sh lib` first (the liblp half only: palette mirror and edge width; the program half stays in RAM), then the
splitter module (10 s), `hvccfix`/`ftrfix`/`mp4elfix on`, `dvhook.sh on`, `lp_opts` (the same function the boot uses:
dv off, 25p, hvcC, HDR10+ options, language list, forced subtitles), `xtmenu.sh live`. About 8-10 s after the disc stops.

**Boot order.** `dvmkv.sh` runs its parts in three groups. EARLY, as soon as the player process exists: `smbbr.sh`,
`vidopt.sh apply`, `subs.sh prog` (the program's colour + outline preview tables, glyph flags, outline row; no wait
for liblp). LIB, once liblp.so is mapped ("player ready"): `subs.sh lib` first, then `dvhook.sh`, the kernel module
fixes, `lp_opts`. LATE: UOP Free, ISO under Music, factory menu, DLNA ISO, Setup page, external subtitles, Auto
Region, boot message, watcher, extras. A playback takes its subtitle colour from liblp's palette mirror when it starts
and keeps it to the end: with `subs.sh` at the end of the liblp parts (~30 s after power-on, the player accepts the
first play at ~26-31 s), the first playback after a boot could show the stock colour until it was played again or the
colour was chosen again in the menu. `subs.sh lib` now runs ~0.3 s after "player ready" (~10 s). `subs.sh prog` waits
up to 5 s for stock or patched content, then skips as before; `subs.sh` without an argument does both halves, as in
older versions.

**Boot debugging.** With `$D/bootdebug` present, `dvmkv.sh` writes every log line also to `boot.log` (synced at once,
a `start` line before each part; the previous boot in `boot.log.1`) and runs `/tmp/oppodv-bootmon.sh` for 180 s:
every ~4 s uptime, thread count, the busiest threads, threads in R or D state with their wait channel, the Auto
Region gate counters, and new kernel log lines (busybox `dmesg` copied to `/tmp`: the firmware has none; the buffer is
full, so new lines are found after the last one seen) into `bootmon.log` (`.1` = the previous boot).
