oppo-dv-mkv - Dolby Vision (profile 5, 7 FEL/MEL, 8) from MKV for the jailbroken Oppo UDP-203
https://github.com/fandangos/oppo-dv-mkv

Since v1.6.0 the Dolby Vision MKV fix also makes the bars around a Dolby Vision picture that does not fill the
screen (e.g. 3840x1600 films) true black instead of dark grey (visible on OLED TVs).
Since v1.7.0 it also plays profile 5/8 MKVs remuxed from an hev1 MP4 (no VPS/SPS/PPS in the HEVC CodecPrivate)
in Dolby Vision; before, such files played the stock way and had to be remuxed. It also stops films with very
slightly non-square pixels (e.g. 3840x1744 films with a sample aspect ratio of 1199:1200) from being stretched
to 16:9 (a bug in the player's letterbox maths, also on stock firmware).
Since v1.9.0: in MKVs with several subtitle formats, PGS subtitles can be switched to and from SRT, ASS and
VobSub tracks and keep their timing after a seek; MP4 VobSub subtitles stay in their place (player bugs).
Since v1.9.0: SD files (576/480 lines) played with Output Resolution = Source Direct get the right 4:3 / 16:9 flag
over HDMI (4:3 H.264 MKVs were shown stretched, 16:9 H.264/HEVC in M2TS/MP4 squeezed; a player bug).
Since v2.0.0: with Output Resolution = Source Direct the player leaves Dolby Vision when a film stops or ends
(the home menu and screen saver could stay black with the TV still in Dolby Vision; a player bug).
Since v2.0.0 (beta): in TV-led Dolby Vision the TV gets the film's metadata as authored: CM 2.9 (L1 above the
mastering level, positive lift, the active area L5) and CM 4.0 (L3, L8, L9, L11, L254), which the player lost on
the way; subtitles and menus in the black bars stay visible (player bugs, for every Dolby Vision source).
Since v2.0.2 (beta): video options (all off unless you turn them on): edit oppo-dv-mkv-options.txt next to the AutoScript folder before
installing. native_25p = on: HD MKV/MP4 files at 25 or 30 frames/s play at 25 / 30 Hz instead of 50 / 60 Hz
(interlaced 1080i files are recognised and play as before). menu_refresh = 60: home menu at 60 Hz on RU, EU and AU
firmware. default_language = en: the language a factory reset sets. See "Video options" in the README on GitHub.
Since v2.1.0 (beta): Blu-ray / UHD / DVD disc images (ISO) and disc folders (BDMV, VIDEO_TS on a WebDAV server)
play over DLNA, pushed from a phone/tablet app or picked in Network > DLNA server, with their disc menus (part of the
Dolby Vision MKV fix; RU and USA jailbreak, jb_overlay; dlna_iso = off turns it off). After every boot the player
shows for 10 s "oppo-dv-mkv <version>: all patches loaded", or names the parts that did NOT load (boot_message = off
hides the first). default_language = zh-tw: Traditional Chinese menus after a factory reset.
Since v2.1.2 (beta): Setup > Extras, a new page in the player's own Setup menu (between Network Setup and Exit),
changes the options on the player: Dolby Vision MKV and L5 at once, the others after the next power-on (English only
for now; RU 65-0131 program family). New options: dv_mkv = off (no Dolby Vision from MKV, the player's own way),
dv_l5 = off (no L5 to the TV, Oppo's way), setup_extras = off (no Extras page). Installing with
oppo-dv-mkv-options.txt on the stick replaced what was set on the player (up to v2.4.3). Since v2.4.4 an
install keeps what was set on the player; only the lines you change in oppo-dv-mkv-options.txt replace it.
Since v2.3.0 (beta): servers that only speak SMB2 / SMB3 (Windows, a NAS with SMB1 switched off) can be opened in the
player's Network menu (part of the Dolby Vision MKV fix; smb23 = off turns it off). Not tested with Windows yet.

HEVC MKV files with HDR10+ play in HDR10+ on a TV that has it (hdr10plus = off: HDR10, the player's own way); for files with
Dolby Vision too, dynamic_hdr = dv or hdr10plus chooses when the TV has both. audio_edid_override = on (off as shipped): all audio
formats whatever the receiver reports, for a zone 2 that reports stereo; untested on a real one, and a device that cannot
decode them gives silence or noise.
Since v2.4.5 (beta): video_edid_sdr = on (off as shipped, also in Setup > Extras): the TV is taken for an SDR-only one, so
HDR10, HDR10+ and Dolby Vision play in SDR (Dolby Vision tone-mapped by the player). From the next power-on.
Since v2.4.0 (beta): bd_region = on (off as shipped): the region of each Blu-ray (A/B/C) is set from the disc itself.
uop_free = on (off as shipped): remote keys work where a disc forbids them. Both also in Setup > Extras; ports of
autoABC / UOPfree by DamnFine815 (MIT). Since v2.4.1 the installer refuses while standalone autoABC or UOPfree is
installed: remove it with its own uninstaller first. ext_subs (on): several subtitle files next to a disc image or Blu-ray folder (Title.srt, Title.en.srt,
Title.pt-BR.srt ...), each in the subtitle menu under its language; <i> and other tags no longer drawn as text.
The boot message now reads "OPPO-DV-MKV <version>" / "by Vitor Dall'Acqua".
Since v2.4.2 (beta): one install is enough (a busy first boot no longer removes parts), the boot message goes away
by itself, and with a disc in the tray at power-on Auto Region waits for it (eject and reload a region-locked disc
if its region is wrong).
Since v2.4.3 (beta): profile 7 MKVs no longer break up or freeze where the bitrate jumps; the player restarts by
itself after an install or uninstall (no unplugging), MKVs over DLNA
start faster, an update over v2.2.0 no longer stops with "unexpected bytes in the caves", and the check zip also
copies the installed version's logs to the folder oppo-dv-mkv-logs on the stick (for bug reports).

Also: better subtitles (anti-aliased, thicker outline with black, grey colours for HDR/DV) and a factory menu
shortcut (Setup > Playback Setup, cursor on Gapless Playback, press 0 0 0 0), for the player programs of every
regional v65 firmware, jailbroken or run by jb_overlay (RU, EU, AU, CN, TW, JP, US; the USA jailbreak uses the RU
one). Cambridge Audio CXUHD 66: better subtitles; its own firmware opens the factory page with Playback Setup,
second item, BLUE 2 4 5 8, so nothing is installed for that part. On the factory page NEVER press "Fmt buda" /
"Fmt apda" (they format storage); read the README section "Factory menu" first.

!!! USE AT YOUR OWN RISK. This modifies how your player boots. The author(s) accept NO responsibility for
!!! any damage, bricked players, lost warranty or anything else. Read the full README on GitHub first.

WHICH ZIP
  oppo-dv-mkv-*-full.zip               Dolby Vision MKV fix + better subtitles + factory menu shortcut
  oppo-dv-mkv-*-mkv-subtitles.zip      Dolby Vision MKV fix + better subtitles
  oppo-dv-mkv-*-mkv-only.zip           Dolby Vision MKV fix only
  oppo-dv-mkv-*-subtitles-only.zip     better subtitles only
  oppo-dv-mkv-*-factory-menu-only.zip  factory menu shortcut only
  Each part is checked on its own: a part that cannot be installed safely on your player is skipped, the others
  are installed. Running another zip later switches to it (installs what is in that zip, removes the rest).

REQUIREMENTS
  - Oppo UDP-203 with a jailbreak built on Oppo's v65 firmware. Tested: the free "RU 65-0131" jailbreak.
    USA-region players: Dolby Vision fix supported (USA driver build). jb_overlay: supported (chained).
    Cambridge Audio CXUHD 66: Dolby Vision fix confirmed by a user.
    Others: untested; the installer checks each part and skips the ones that do not match (changing nothing at all
    if no part matches).
    To check a player WITHOUT installing, use the oppo-dv-mkv-*-check.zip release the same way.
  - A FAT32 USB stick. No other USB storage plugged in while installing.
  - Display set to TV-led Dolby Vision (all testing was done in TV-led mode, NOT player-led / low latency).

INSTALL
  1. Copy the contents of this zip (the AutoScript folder and this file) to the ROOT of the USB stick.
  2. Power the player OFF, plug the stick into the REAR USB port, power the player ON.
     At boot the player runs AutoScript/install.sh from the stick (takes a second or two).
  3. When the home menu is up the player shows "THE PLAYER RESTARTS BY ITSELF NOW" and restarts a few seconds later
     (since v2.4.3). The stick can stay in: AutoScript/AutoScript.TSS is renamed to AutoScript.TSS.done, so it does
     not run again (to run it again, copy the zip to the stick again). If it shows "1. REMOVE THE USB STICK /
     2. UNPLUG THE POWER CABLE FOR 10 SECONDS" instead: do that (the POWER button only puts it in standby), then plug
     it back in and power it ON.
  4. Optional: open oppo-dv-mkv-result.txt in the root of the stick on a PC. First line INSTALLED or FAILED, then one
     line per part: installed / NOT installed (with the reason) / not needed (with the reason) / not in this zip.
     First line NOTHING TO INSTALL: this player does not need what is in this zip, nothing was changed.
     Full log: oppo-dv-mkv.log.
  5. The fix is now active at every boot.

UNINSTALL
  Use the oppo-dv-mkv-*-uninstall.zip release the same way (log ends with "UNINSTALLED").
  Emergency off switch: after two boots in a row that never reached the healthy mark (90 s after power-on, or a
  normal power off / restart before that) the boot wrapper skips the patches for one boot, then tries them again;
  after a crash of the player shortly after a patched start it disables them until the next install.
