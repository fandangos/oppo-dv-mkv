#!/bin/sh
# oppo-dv-mkv USB installer. Run by the player at boot through AutoScript/AutoScript.TSS (USB stick, rear port).
# Installs (or, if AutoScript/UNINSTALL exists, removes) the parts of this release that are on the stick:
#   Dolby Vision MKV fix (with DLNA disc images), subtitle improvements, factory menu shortcut; with every part the boot
#   message (what loaded, on screen after each boot).
# Each part is checked on its own; a part that cannot be installed safely on this player is skipped (and removed if an
# older copy was installed). Why, per part: oppo-dv-mkv-result.txt in the root of the USB stick.
# If AutoScript/CHECKONLY exists it only writes a compatibility report to the log and the result file, changing nothing.
#   /mnt/ubi_boot/bdpprog               boot wrapper (run by the jailbreak launcher instead of bdpprog.1)
#   /mnt/ubi_boot/bdpprog.prev          the boot script of jb_overlay, if it was installed first (the wrapper chains to it;
#                                       autoABC: only from v2.4.0 installs, given back by the uninstaller)
#   /mnt/ubi_boot/oppo-dv-mkv/          dvmkv.sh + the installed parts: dvhook.sh, p7kel.sh, bgfix.sh, sarfix.sh, arflag.sh, dvexit.sh, dvcm.sh, hvccfix.sh, uopfree.sh, bdregion.sh (+ bdhook.bin/.sym, bdregiond, bdregion, bdhdmv, bdcallgraph), extsub.sh (+ extsub.bin, extmulti.bin),
#                                       ftrfix.sh, mp4elfix.sh, alacdec.bin, bdpaudec.db, vidopt.sh, isomusic.sh, dlnaiso, dlnaiso.sh, smbbr, smbbr.sh, hdr10p.sh, audedid.sh,
#                                       dmrhook.sh, dmrhook.bin, xtmenu.sh, xtload.bin, xtmenu.bin (Dolby Vision MKV fix),
#                                       bootmsg.sh, bootmsg.bin (all), subs.sh,
#                                       image_bdp83.bin, font.bin, font_sub.bin (subtitles), fpage.sh (factory menu), languages.txt (MP4/MKV language list, from
#                                       oppo-dv-mkv-languages.txt on the stick), options.txt (video options, from
#                                       oppo-dv-mkv-options.txt on the stick). RAM patches applied at every boot.
# Nothing in the firmware itself is modified. Log: oppo-dv-mkv.log in the root of the USB stick.
VERSION=@VERSION@
S=${OPPODV_SRC:-/mnt/sda1/AutoScript}                 # this folder on the stick
L=${OPPODV_LOG:-/mnt/sda1/oppo-dv-mkv.log}
R=${OPPODV_RESULT:-/mnt/sda1/oppo-dv-mkv-result.txt}  # short per-part result, rewritten at every run
U=${OPPODV_UBI:-/mnt/ubi_boot}                        # persistent partition used by the jailbreak launcher
LIBLP=${OPPODV_LIBLP:-/usr/local/lib/liblp.so}
PLAYER=${OPPODV_PLAYER:-/usr/local/bin/bdpprog.1}
LAUNCHER=${OPPODV_LAUNCHER:-/usr/local/bin/bdpprog}
MODULES=${OPPODV_MODULES:-/proc/modules}
D=$U/oppo-dv-mkv
PREV=$U/bdpprog.prev
# parts of this release: decided by which files are on the stick
[ -f $S/oppo-dv-mkv/p7kel.sh ] && DV=1 || DV=; [ -f $S/oppo-dv-mkv/subs.sh ] && SUBS=1 || SUBS=
[ -f $S/oppo-dv-mkv/fpage.sh ] && MENU=1 || MENU=
IN_DV=$DV; IN_SUBS=$SUBS; IN_MENU=$MENU   # what this zip contains (DV/SUBS/MENU become what gets installed)
SQUARES="09 11 18 19 20 21 22 23"
RESORIG=${OPPODV_RESORIG:-/mnt/rootfs_normal/res/image_bdp83.bin}
DBORIG=${OPPODV_DBORIG:-/mnt/rootfs_normal/res/bdpaudec.db}   # audio DSP decoders (stock v65: 0abee82b...)
FONTORIG=${OPPODV_FONTORIG:-/mnt/rootfs_normal/res/font.bin}  # subtitle / menu font (stock v65: dbc31c6c...)
FONTSUBORIG=${OPPODV_FONTSUBORIG:-/mnt/rootfs_normal/res/font_sub.bin}  # the same with a Chinese menu (stock v65: f67fafba...)
exec >>$L 2>&1
# once per boot: some players start AutoScript twice (e.g. with a second USB disk); two runs must not overlap
mkdir ${OPPODV_LOCK:-/tmp/oppo-dv-mkv.lock} 2>/dev/null || { echo "=== installer already started during this boot, not again"; exit 0; }
echo "=== oppo-dv-mkv $VERSION installer, $(date), uptime $(cut -d' ' -f1 /proc/uptime)s"
# result file: one line per part, written at the end of every run (also on failure). *_R: the part's result
DV_R=; SUBS_R=; MENU_R=; HEAD=; NOEFF=; NOPAGE=
line(){ [ -n "$1" ] && echo "${2:-not installed}" || echo "not in this zip"; }
result(){
  { echo "oppo-dv-mkv $VERSION - $HEAD"
    echo "Dolby Vision MKV fix:   $(line "$IN_DV" "$DV_R")"
    echo "Subtitle improvements:  $(line "$IN_SUBS" "$SUBS_R")"
    echo "Factory menu shortcut:  $(line "$IN_MENU" "$MENU_R")"
    [ -n "$NOPAGE" ] && echo "Options: $NOPAGE"
    [ -n "$NOEFF" ] && echo "Options with no effect on this player program (their part cannot run here): $NOEFF"
    echo "Details: oppo-dv-mkv.log (same folder)."; } > $R; sync; }
fail(){ echo "FAILED: $*"; [ -n "$WROTE" ] && echo "The boot wrapper was not (re)activated; the player keeps its previous behaviour." || echo "Nothing was changed."
  HEAD="FAILED: $*"; [ -n "$WROTE" ] || HEAD="${HEAD%.}. Nothing was changed."
  case "$DV_R" in installed*) DV_R=;; esac; case "$SUBS_R" in installed*) SUBS_R=;; esac; case "$MENU_R" in installed*) MENU_R=;; esac
  result; exit 1; }
m5(){ md5sum "$1" 2>/dev/null | cut -d' ' -f1; }
# a part's check, stdout + stderr, without the player's "Unknown HZ value! (94) Assume 100." lines: its ps (procps
# 3.2.8) prints one on stderr when the CPU is busy (first boot after an update); the "= supported" tests below failed
# on it and the update REMOVED the DLNA disc images and the boot message until a second install
ck(){ o=$("$@" 2>&1); r=$?; printf '%s\n' "$o" | grep -v '^Unknown HZ value!'; return $r; }
ours(){ grep -q "oppo-dv-mkv boot wrapper" $U/bdpprog 2>/dev/null; }
overlay(){ grep -q "jb_overlay" $U/bdpprog 2>/dev/null; }   # jb_overlay mod (themes, ssh): we chain to it
# autoABC's launcher (standalone Blu-ray region mod): refused since v2.4.1; still recognised to give it back on uninstall
autoabc(){ grep -q "^# AUTOABC_MKV_" ${1:-$U/bdpprog} 2>/dev/null; }
# the mod a boot script belongs to (chain target): $1 = the file
modname(){ autoabc $1 && echo autoABC || echo jb_overlay; }
# the player program that is running now (the overlay runs its own copy, not /usr/local/bin/bdpprog.1)
running(){ [ -n "$OPPODV_RUNMD5" ] && { echo $OPPODV_RUNMD5; return; }; p=$(ps 2>/dev/null | awk '$4 ~ /(^|\/)bdpprog\.1$/{print $1; exit}'); [ -n "$p" ] && m5 /proc/$p/exe; }

# --- supported firmware: Oppo UDP-203, jailbreak built on Oppo's v65 firmware ---
# liblp.so is identical in every regional v65 firmware. The bdpdrv1 video driver is verified in memory by
# p7kel.sh check (module address, original instructions at every hook, entry words, the driver's data offset measured
# from pointers in its code, kernel symbols). Subtitles and the factory menu patch the player program, which differs
# per region: subs.sh / fpage.sh "check" look for a known layout (every regional v65 program, also jailbroken or run by
# jb_overlay) by fingerprints of the patched code in the running program. fpage.sh exits with 2 ("not needed") when the
# running program's own factory page code already takes normal remote keys (it names them): nothing to install.
LIBLP_MD5=e39b358c5b0948933f49fd3099f81114   # playback library (MKV hooks)
KCHECK=${OPPODV_KCHECK:-sh $S/oppo-dv-mkv/p7kel.sh check}
KDIAG=${OPPODV_KDIAG:-sh $S/oppo-dv-mkv/p7kel.sh diag}
BCHECK=${OPPODV_BCHECK:-sh $S/oppo-dv-mkv/bgfix.sh check}   # black letterbox bars (DV part; its own check at every boot)
HCHECK=${OPPODV_HCHECK:-sh $S/oppo-dv-mkv/hvccfix.sh check} # MKVs whose hvcC has no VPS/SPS/PPS (DV part; idem)
ACHECK=${OPPODV_ACHECK:-sh $S/oppo-dv-mkv/sarfix.sh check}  # non-square pixels stretched to ~16:9 (DV part; idem)
FCHECK=${OPPODV_FCHECK:-sh $S/oppo-dv-mkv/arflag.sh check}  # 4:3 / 16:9 flag of SD pictures in Source Direct (DV part; idem)
XCHECK=${OPPODV_XCHECK:-sh $S/oppo-dv-mkv/dvexit.sh check}  # Dolby Vision left on after playback, black menu (DV part; idem)
CCHECK=${OPPODV_CCHECK:-sh $S/oppo-dv-mkv/dvcm.sh check}    # TV-led Dolby Vision metadata, CM 2.9 / CM 4.0 (DV part; idem)
TCHECK=${OPPODV_TCHECK:-sh $S/oppo-dv-mkv/ftrfix.sh check}  # hang at the next file after an MP4 with audio was stopped (DV part; idem)
ECHECK=${OPPODV_ECHECK:-sh $S/oppo-dv-mkv/mp4elfix.sh check} # profile 7 MP4s that stop after a second (DV part; idem)
PCHECK=${OPPODV_PCHECK:-sh $S/oppo-dv-mkv/hdr10p.sh check}  # HDR10+ keyframes (DV part; its own check at every boot)
VCHECK=${OPPODV_VCHECK:-sh $S/oppo-dv-mkv/vidopt.sh check}  # video options: 25p/30p, menu refresh, default language (DV part; player program, own layouts)
SCHECK=${OPPODV_SCHECK:-sh $S/oppo-dv-mkv/subs.sh check}
ICHECK=${OPPODV_ICHECK:-sh $S/oppo-dv-mkv/dmrhook.sh check}  # DLNA disc images (DV part, only where the player program has the jailbreak's ISO player)
BMCHECK=${OPPODV_BMCHECK:-sh $S/oppo-dv-mkv/bootmsg.sh check} # boot message (every part; RU 65-0131 program family)
PGCHECK=${OPPODV_PGCHECK:-sh $S/oppo-dv-mkv/xtmenu.sh check}  # Setup > Extras page (DV part; RU 65-0131 program family)
BRCHECK=${OPPODV_BRCHECK:-sh $S/oppo-dv-mkv/bdregion.sh check} # Auto Region (option bd_region; only for the options warning)
UFCHECK=${OPPODV_UFCHECK:-sh $S/oppo-dv-mkv/uopfree.sh check}  # UOP Free (option uop_free; only for the options warning)
NCHECK=${OPPODV_NCHECK:-sh $S/oppo-dv-mkv/smbbr.sh check}   # SMB2/SMB3 in the Network menu (DV part; no player program code)
MCHECK=${OPPODV_MCHECK:-sh $S/oppo-dv-mkv/fpage.sh check}
RUN=$(running)
# boot hook: free, ours, or the jb_overlay launcher (chained); autoABC or anything else blocks every part
CHAIN=; HOOK=
if [ -e $U/bdpprog ] && ! ours; then
  if overlay; then CHAIN=1
  elif autoabc; then HOOK="$U/bdpprog is autoABC's boot script. oppo-dv-mkv has Auto Region and UOP Free built in (Setup > Extras) and no longer installs next to standalone autoABC / UOPfree: remove autoABC with its own uninstaller, unplug the player for 10 seconds, then run this installer again."
  else HOOK="$U/bdpprog already exists and belongs to another mod (custom firmware mods?). Not overwriting it."; fi
fi
ours && [ -f $PREV ] && CHAIN=1   # an install that already chains
# The version that is installed now may still be loading at this boot (until ~35-45 s); it starts its parts one by one
# from $D. Replacing them meanwhile mixed old patches and new scripts ("NOT loaded: hvcC" on screen after an update).
# Its last step in every release is "sleep 90" (then it marks the boot healthy): wait for that, at most 60 s.
PSARGS=${OPPODV_PSARGS:-ps ax -o pid,ppid,args}
loading(){ $PSARGS 2>/dev/null | awk '($3 == "sh" || $3 ~ /\/sh$/) && $4 ~ /\/oppo-dv-mkv\/dvmkv\.sh$/{d[$1] = 1; n = 1}
  $3 ~ /(^|\/)sleep$/ && $4 == "90"{s[$2] = 1} END{for (p in s) if (p in d) exit 1; exit !n}'; }
waitload(){ w=0
  while [ $w -lt ${OPPODV_WAIT:-60} ] && loading; do w=$((w+1)); sleep 1; done
  [ $w = 0 ] || echo "waited $w s for the installed version to finish loading, uptime $(cut -d' ' -f1 /proc/uptime)s"; }
# The compatibility report reads the same patch checks: while the installed version is still loading they gave
# half-loaded results ("compatible (off)" for parts it was about to load). Wait for it first, like an install does.
[ -e $S/CHECKONLY ] && waitload
# per-part checks: an empty *_WHY means the part can be installed safely
DV_WHY=; SUBS_WHY=; MENU_WHY=; DVK=
if [ "$(m5 $LIBLP)" != $LIBLP_MD5 ]; then
  DV_WHY="liblp.so md5 $(m5 $LIBLP) is not the Oppo v65 one ($LIBLP_MD5) - unsupported firmware"; SUBS_WHY=$DV_WHY
elif ! grep -q "^bdpdrv1 .* 0x7e8d3000 " $MODULES; then
  DV_WHY="bdpdrv1 kernel module not at 0x7e8d3000 - unsupported firmware"
elif ! DVK=$(ck $KCHECK); then
  DV_WHY="video driver check: $(echo $DVK) (a driver dump helps to add support for it, see the README)"
fi
SCK=; MCK=; ICK=; BMCK=; PGK=; NCK=
# DLNA disc images and the boot message patch the player program: where they are not supported they are left out
# (the rest of the parts is installed as usual)
[ -z "$DV_WHY" ] && [ -f $S/oppo-dv-mkv/dmrhook.sh ] && { ICK=$(ck $ICHECK) || ICK="no - $(echo $ICK)"; }
[ -f $S/oppo-dv-mkv/bootmsg.sh ] && { BMCK=$(ck $BMCHECK) || BMCK="no - $(echo $BMCK)"; }
[ -z "$DV_WHY" ] && [ -f $S/oppo-dv-mkv/xtmenu.sh ] && { PGK=$(ck $PGCHECK) || PGK="no - $(echo $PGK)"; }
[ -z "$DV_WHY" ] && [ -f $S/oppo-dv-mkv/smbbr.sh ] && { NCK=$(ck $NCHECK) || NCK="no - $(echo $NCK)"; }
[ -z "$SUBS_WHY" ] && [ -f $S/oppo-dv-mkv/subs.sh ] && { SCK=$(ck $SCHECK) || SUBS_WHY="$(echo $SCK) (a full dump helps to add support for it, see the README)"; }
MENU_NN=   # set to fpage.sh's "not needed: ..." message
if [ -f $S/oppo-dv-mkv/fpage.sh ]; then MCK=$(ck $MCHECK); case $? in
  0) ;; 2) MENU_NN="not needed - $(echo ${MCK#not needed: })";;
  *) MENU_WHY="$(echo $MCK) (a full dump helps to add support for it, see the README)";; esac
fi

if [ -e $S/CHECKONLY ]; then
  echo "--- compatibility report (nothing is installed or changed) ---"
  echo "uname:     $(uname -a)"
  echo "cmdline:   $(tr ' ' '\n' < /proc/cmdline | grep -E '^(BL_Ver|mem)=' | tr '\n' ' ')"
  echo "liblp.so:  $(m5 $LIBLP)  (needed $LIBLP_MD5)"
  echo "bdpdrv1:   $(ck $KCHECK | tr '\n' ' ')"
  [ -f $S/oppo-dv-mkv/bgfix.sh ] && echo "letterbox: $(ck $BCHECK | tr '\n' ' ')"
  [ -f $S/oppo-dv-mkv/sarfix.sh ] && echo "pixel AR:  $(ck $ACHECK | tr '\n' ' ')"
  [ -f $S/oppo-dv-mkv/arflag.sh ] && echo "SD flag:   $(ck $FCHECK | tr '\n' ' ')"
  [ -f $S/oppo-dv-mkv/dvexit.sh ] && echo "DV exit:   $(ck $XCHECK | tr '\n' ' ')"
  [ -f $S/oppo-dv-mkv/dvcm.sh ] && echo "DV metadata: $(ck $CCHECK | tr '\n' ' ')"
  [ -f $S/oppo-dv-mkv/hvccfix.sh ] && echo "hvcC:      $(ck $HCHECK | tr '\n' ' ')  (splitter: $(grep '^splitter ' $MODULES | cut -d' ' -f1,2,6))"
  [ -f $S/oppo-dv-mkv/ftrfix.sh ] && echo "MP4 stop:  $(ck $TCHECK | tr '\n' ' ')"
  [ -f $S/oppo-dv-mkv/mp4elfix.sh ] && echo "MP4 P7:    $(ck $ECHECK | tr '\n' ' ')"
  [ -f $S/oppo-dv-mkv/hdr10p.sh ] && echo "HDR10+:    $(ck $PCHECK | tr '\n' ' ')"
  [ -f $S/oppo-dv-mkv/alacdec.bin ] && echo "audio db:  $(m5 $DBORIG)  (ALAC decoder swap needs 0abee82b1ea7bc77d3db30907355376b)"
  [ -f $S/oppo-dv-mkv/vidopt.sh ] && echo "video options: $(ck $VCHECK | tr '\n' ' ')"
  [ -f $S/oppo-dv-mkv/isomusic.sh ] && echo "ISO under Music: $(sh $S/oppo-dv-mkv/isomusic.sh check 2>&1 | tr '\n' ' ')"
  echo "bdpprog.1: $(m5 $PLAYER)  (region player program, informative)"
  echo "running:   $RUN  (player program in use)"
  echo "subtitles: $(echo $SCK)"
  echo "menu:      $(echo $MCK)"
  [ -f $S/oppo-dv-mkv/dmrhook.sh ] && echo "DLNA ISO:  $(echo ${ICK:-no - needs the Dolby Vision MKV fix})"
  [ -f $S/oppo-dv-mkv/bootmsg.sh ] && echo "boot message: $(echo $BMCK)"
  [ -f $S/oppo-dv-mkv/xtmenu.sh ] && echo "Setup page: $(echo ${PGK:-no - needs the Dolby Vision MKV fix})"
  [ -f $S/oppo-dv-mkv/xtmenu.sh ] && [ -n "$DV_WHY" -o "$PGK" != supported ] && echo "  (without the Setup page: change options in oppo-dv-mkv-options.txt on the stick and run the installer)"
  [ -f $S/oppo-dv-mkv/bdregion.sh ] && echo "Auto Region: $(ck $BRCHECK | tr '\n' ' ')"
  [ -f $S/oppo-dv-mkv/uopfree.sh ] && echo "UOP Free:  $(ck $UFCHECK | tr '\n' ' ')"
  [ -f $S/oppo-dv-mkv/smbbr.sh ] && echo "SMB2/SMB3: $(echo ${NCK:-no - needs the Dolby Vision MKV fix})"
  echo "launcher:  $(m5 $LAUNCHER), starts /mnt/ubi_boot/bdpprog: $(grep -q /mnt/ubi_boot/bdpprog $LAUNCHER 2>/dev/null && echo yes || echo NO)"
  echo "module:    $(grep '^bdpdrv1 ' $MODULES)"
  if [ -e $U/bdpprog ]; then
    if ours; then echo "boot hook: oppo-dv-mkv installed"; elif overlay; then echo "boot hook: jb_overlay (oppo-dv-mkv would start first, then hand over to it)"
    elif autoabc; then echo "boot hook: autoABC - NOT supported any more: remove autoABC with its own uninstaller first"
    else echo "boot hook: /mnt/ubi_boot/bdpprog belongs to ANOTHER mod"; fi
  else echo "boot hook: free"; fi
  [ -n "$DV_WHY" ] && [ -f $S/oppo-dv-mkv/p7kel.sh ] && grep -q "^bdpdrv1 .* 0x7e8d3000 " $MODULES && $KDIAG 2>&1 | sed 's/^/driver:    /'   # details for porting
  BASE=
  grep -q "/mnt/ubi_boot/bdpprog" $LAUNCHER 2>/dev/null || BASE="the launcher does not start /mnt/ubi_boot/bdpprog - this jailbreak is not supported"
  [ -n "$HOOK" ] && BASE=$HOOK
  yn(){ [ -n "$BASE" ] && { echo "no - $BASE"; return; }; [ -z "$1" ] && echo yes || echo "no - $1"; }
  DV_R=$(yn "$DV_WHY"); SUBS_R=$(yn "$SUBS_WHY"); MENU_R=$(yn "$MENU_WHY")
  [ -n "$MENU_NN" ] && [ -z "$BASE" ] && MENU_R=$MENU_NN
  echo "Dolby Vision MKV fix:   $DV_R"; echo "Subtitle improvements:  $SUBS_R"; echo "Factory menu shortcut:  $MENU_R"
  if [ -n "$BASE" ] || [ -n "$DV_WHY" -a -n "$SUBS_WHY" -a -n "$MENU_WHY$MENU_NN" ]; then echo "VERDICT: NOT COMPATIBLE - the installer would refuse (see the lines above)."
    HEAD="compatibility check: NOT COMPATIBLE, the installer would install nothing (nothing was changed)"
  else echo "VERDICT: COMPATIBLE - the parts marked yes can be installed"
    HEAD="compatibility check (nothing was changed): the parts marked yes can be installed"; fi
  # logs for a bug report, next to the result file on the stick (read only on the player)
  LG=${R%/*}/oppo-dv-mkv-logs; rm -rf $LG
  if mkdir -p $LG; then
    for f in dvmkv.log dvmkv.log.1 wrapper.log boot.log boot.log.1 bootmon.log bootmon.log.1 options.txt languages.txt bootcount disable; do
      [ -f $D/$f ] && cp $D/$f $LG/; done
    { echo "oppo-dv-mkv $VERSION check, uptime $(cut -d' ' -f1 /proc/uptime)s"
      echo "--- ls -la $U"; ls -la $U 2>&1; echo "--- ls -la $D"; ls -la $D 2>&1
      echo "--- ls -la $U/jb_overlay/bin"; ls -la $U/jb_overlay/bin 2>&1
      echo "--- md5sum"; md5sum $U/bdpprog $PREV $D/* $PLAYER $LAUNCHER $LIBLP 2>/dev/null
      echo "--- ps"; ps 2>/dev/null; echo "--- modules"; cat $MODULES 2>&1; echo "--- mounts"; cat /proc/mounts 2>&1; } > $LG/state.txt
    sync; echo "logs for a bug report copied to the USB stick, folder oppo-dv-mkv-logs"
    HEAD="$HEAD; logs copied to the folder oppo-dv-mkv-logs"
  fi
  result; exit 0
fi

[ -n "$DV$SUBS$MENU" ] || fail "no oppo-dv-mkv parts on the stick (unzip the whole release)"
grep -q "/mnt/ubi_boot/bdpprog" $LAUNCHER 2>/dev/null || fail "launcher does not start /mnt/ubi_boot/bdpprog - this jailbreak is not supported"
[ -d $U ] && touch $U/.oppodv && rm -f $U/.oppodv || fail "$U is not writable"

# (loading / waitload: see above the per-part checks)

# After a successful install or uninstall: a big message on screen until the player is restarted (bigmsg.sh keep, from a
# copy in /tmp): remove the stick, unplug the player (a restart from software hangs in Oppo's shutdown while anything
# runs from /mnt/ubi_boot; the front panel button is only standby). Only where it can be shown; nothing is kept on the
# player, so it is gone after the restart.
bigwarn(){
  W=/tmp/oppo-dv-mkv-msg; rm -rf $W; mkdir $W || return 1
  cp $S/oppo-dv-mkv/bigmsg.sh $S/oppo-dv-mkv/bigmsg.bin $W/ 2>/dev/null || return 1
  for f in bigmsg.sh bigmsg.bin; do
    [ "$(m5 $W/$f)" = "$(grep " $f\$" $S/oppo-dv-mkv/MD5SUMS | cut -d' ' -f1)" ] || return 1
  done
  sh $W/bigmsg.sh check >/dev/null 2>&1 || return 1
  ( trap '' HUP; exec sh $W/bigmsg.sh keep "$1\n1. REMOVE THE USB STICK\n2. UNPLUG THE POWER CABLE FOR 10 SECONDS\n(THE POWER BUTTON IS NOT ENOUGH)" \
      </dev/null >$W/bigmsg.log 2>&1 ) &
  echo "  on screen until the player is restarted: remove the USB stick, unplug the power cable for 10 seconds"
}

# Since v2.4.3 the player restarts by itself after an install / uninstall. Oppo's own restart (/init -reboot) loops
# forever on "umount /mnt/ubi_boot" while anything runs from there; sysvinit's "shutdown -n" (method shared by a user
# on AVForums) goes down by itself instead: every process gets TERM, 1 s later KILL, then sync and restart. The boot
# wrapper is killed too, so it writes no exit line and no fail-safe file. AutoScript.TSS is renamed first
# (AutoScript.TSS.done): a stick left in the rear port must not install (and restart) again at the next boot; no
# restart when that fails. In the background: the player finishes starting and shows the message first.
# Safeguards before the restart: this installer has finished (its result file written, its log closed), the result
# says what was done, the installed files are in place (install: our boot wrapper; uninstall: the folder gone), and
# the stick is remounted read-only (so FAT is clean, like a safe removal; if it stays busy, everything is synced, which
# is no worse than pulling the plug). If any check fails, or the restart does not happen, the old message (unplug the
# power cable) is shown. Tests: only with OPPODV_SHUTDOWN (a fake); OPPODV_MOUNT / OPPODV_MOUNTS for the remount.
SD=${OPPODV_SHUTDOWN:-}; [ -z "$SD" ] && [ -z "$OPPODV_UBI" ] && SD=/sbin/shutdown
# the player's own MUTE key, pressed right before the restart: a restart soon after boot gave a loud buzz / beep on the
# TV or receiver; muted it is silent, and the next boot starts unmuted. Tests: OPPODV_CLIPROG (a fake).
CLI=${OPPODV_CLIPROG:-}; [ -z "$CLI" ] && [ -z "$OPPODV_UBI" ] && CLI=/usr/local/bin/cliprog
MOUNTS=${OPPODV_MOUNTS:-/proc/mounts}; MNT=${OPPODV_MOUNT:-mount}
# the stick's device and mount point ("/dev/sda1 /mnt/sda1"): the player's mount has no /etc/mtab, so a remount
# needs both (with the mount point alone it fails)
stickmnt(){ awk -v s="$S/" '$3 == "vfat" || $3 == "msdos" || $3 == "exfat" || $3 == "fuseblk" {m = $2 "/"; if (index(s, m) == 1 && length(m) > length(b)) {b = m; d = $1}}
  END{if (b != "") print d, substr(b, 1, length(b) - 1)}' $MOUNTS 2>/dev/null; }
done_ok(){   # $1 = installed | removed: the files on the player are what the result says
  case "$1" in
  installed) ours && [ "$(m5 $U/bdpprog)" = "$(m5 $S/oppo-dv-mkv/bdpprog)" ] && grep -q "^VERSION=$VERSION\$" $D/dvmkv.sh 2>/dev/null;;
  removed) [ ! -d $D ] && ! ours;;
  *) return 1;;
  esac; }
restart(){   # $1 = message title, $2 = installed | removed
  [ -n "$SD" ] && [ -x "$SD" ] || { echo "  no restart from software on this player (${SD:-shutdown} missing)"; return 1; }
  done_ok $2 || { echo "  the player's files do not match the result ($2): no restart from software"; return 1; }
  { [ -f $S/AutoScript.TSS ] && mv -f $S/AutoScript.TSS $S/AutoScript.TSS.done && sync && [ ! -e $S/AutoScript.TSS ]; } \
    || { echo "  AutoScript.TSS could not be renamed on the stick: no restart from software"; return 1; }
  echo "  AutoScript.TSS renamed to AutoScript.TSS.done (the stick does not run again at the next boot)"
  echo "  the player restarts by itself in a few seconds"
  MAIN=$$
  ( trap '' HUP
    nope(){ echo "  no restart from software: $*; unplug the power cable"; HEAD="$HEAD2"; result; bigwarn "$1"; exit 0; }
    W=/tmp/oppo-dv-mkv-msg; rm -rf $W; mkdir $W && cp $S/oppo-dv-mkv/bigmsg.sh $S/oppo-dv-mkv/bigmsg.bin $W/ 2>/dev/null \
      && [ "$(m5 $W/bigmsg.bin)" = "$(grep " bigmsg.bin\$" $S/oppo-dv-mkv/MD5SUMS | cut -d' ' -f1)" ] \
      && [ "$(m5 $W/bigmsg.sh)" = "$(grep " bigmsg.sh\$" $S/oppo-dv-mkv/MD5SUMS | cut -d' ' -f1)" ] \
      && sh $W/bigmsg.sh check >/dev/null 2>&1 && {
        n=0; while ps ax -o args 2>/dev/null | grep -v grep | grep -q "bootmsg\.sh show" && [ $n -lt 60 ]; do sleep 1; n=$((n+1)); done
        sh $W/bigmsg.sh show "$1\nTHE PLAYER RESTARTS BY ITSELF NOW\n(THE USB STICK CAN STAY IN)" 15000 2; }
    u=$(cut -d. -f1 /proc/uptime); [ "$u" -lt 30 ] 2>/dev/null && sleep $((30 - u))
    sleep ${OPPODV_RESTART_WAIT:-8}
    # the installer must have finished: result file written, nothing left writing to the stick
    n=0; while kill -0 $MAIN 2>/dev/null && [ $n -lt 60 ]; do sleep 1; n=$((n+1)); done
    kill -0 $MAIN 2>/dev/null && nope "the installer is still running" "$1"
    head -1 $R 2>/dev/null | grep -q " - $(echo $2 | tr a-z A-Z | sed 's/REMOVED/UNINSTALLED/'). The player restarts by itself" \
      || nope "the result file does not say $2" "$1"
    done_ok $2 || nope "the player's files changed" "$1"
    M=$(stickmnt)
    mute(){ [ -n "$CLI" ] && [ -x "$CLI" ] && printf "drv.ir.rx.sq 0x6f002\nquit\n" | $CLI >/dev/null 2>&1; }   # MUTE key (toggles)
    MU=; mute && MU=1 && sleep ${OPPODV_MUTE_WAIT:-3}   # the player takes the key a moment later: restarting at once still buzzed
    echo "  restart ($SD -n -r -t 1 now), uptime $(cut -d' ' -f1 /proc/uptime)s; ${MU:+player muted first; }stick ${M#* } read-only first"; sync
    exec >/dev/null 2>&1   # the log on the stick is closed from here on
    ro=0; if [ -n "$M" ]; then n=0
      while [ $n -lt 10 ]; do sync; $MNT -o remount,ro $M 2>/dev/null && { ro=1; break; }; sleep 1; n=$((n+1)); done
      [ $ro = 1 ] || { echo "  the stick stayed busy (not read-only), restart anyway (all synced)" >>$L; sync; }; fi
    sync
    $SD -n -r -t 1 now
    r=$?; [ $ro = 1 ] && $MNT -o remount,rw $M
    [ -n "$MU" ] && mute   # no restart: sound on again
    exec >>$L 2>&1
    echo "  restart from software did not happen (rc $r)"
    nope "shutdown returned" "$1"
  ) </dev/null &
}

# --- uninstall ---
if [ -e $S/UNINSTALL ]; then
  if [ -e $U/bdpprog ] && ! ours; then fail "$U/bdpprog belongs to another mod; not touching it"; fi
  waitload
  if [ -f $PREV ]; then   # give the boot hook back to the mod we chained to (jb_overlay or autoABC)
    PN=$(modname $PREV)
    cp $PREV $U/bdpprog.tmp && chmod 755 $U/bdpprog.tmp && sync && mv $U/bdpprog.tmp $U/bdpprog && sync && rm -f $PREV \
      || fail "restoring the $PN boot script"
    echo "  $PN boot script restored"
  else rm -f $U/bdpprog; fi
  sync; rm -rf $D; sync
  DV_R="removed"; SUBS_R="removed"; MENU_R="removed"
  HEAD2="UNINSTALLED. Remove the USB stick and unplug the player's power cable for 10 seconds (the POWER button is not enough): it is then back to its previous behaviour."
  HEAD="UNINSTALLED. The player restarts by itself and is then back to its previous behaviour (AutoScript.TSS on the stick was renamed to AutoScript.TSS.done, so it does not run again)."
  echo "UNINSTALLED."
  if restart "oppo-dv-mkv removed" removed; then result
  else HEAD=$HEAD2; echo "$HEAD2"; bigwarn "oppo-dv-mkv removed"; result; fi
  exit 0
fi

# --- install / update: the parts of this zip that passed their checks ---
[ -n "$HOOK" ] && fail "$HOOK"
# standalone autoABC / UOPfree: not supported next to oppo-dv-mkv any more (Auto Region and UOP Free are built in since
# v2.4.0; two mods patching the same places, each with its own version checks, is what broke players before)
ABC=; [ -d $U/autoABC ] && ABC="autoABC $(head -c 20 $U/autoABC/BUILD_ID 2>/dev/null | tr -cd '0-9A-Za-z._-')"
UOPF=; { [ -e $U/UOPfree ] || [ -L $U/UOPfree ] || [ -e $U/bluray_uop ] || [ -L $U/bluray_uop ]; } && UOPF="standalone UOPfree"
# autoABC also wraps jb_overlay's brick_monitor (original kept as brick_monitor.autoABC_real_*). An uninstaller that
# stopped half way can leave that wrapper active without the autoABC folder; only the renamed copy is harmless.
JB=$U/jb_overlay/bin; ABCR=$(ls -d $JB/brick_monitor.autoABC_real_* 2>/dev/null | head -n 1)
if [ -n "$ABCR" ]; then
  if grep -qi autoabc $JB/brick_monitor 2>/dev/null; then ABC=${ABC:-"autoABC (its early boot wrapper is still active: $JB/brick_monitor)"}
  else echo "note: ${ABCR#$U/} is left over from autoABC's uninstaller (jb_overlay's own brick_monitor is back): harmless"; fi
fi
if ours && autoabc $PREV; then
  fail "oppo-dv-mkv is installed on top of autoABC, which is not supported any more (Auto Region and UOP Free are built in, Setup > Extras). Run the oppo-dv-mkv uninstall zip first (it gives the boot hook back to autoABC), then autoABC's own uninstaller, unplug the player for 10 seconds, then run this installer again."
fi
[ -n "$ABC$UOPF" ] && fail "${ABC}${ABC:+${UOPF:+, }}$UOPF is installed. oppo-dv-mkv has Auto Region and UOP Free built in (Setup > Extras) and no longer installs next to standalone autoABC / UOPfree: remove it with its own uninstaller, unplug the player for 10 seconds, then run this installer again."
CN=; [ -n "$CHAIN" ] && { ours && CN=$(modname $PREV) || CN=$(modname $U/bdpprog); }
[ -n "$CHAIN" ] && ! ours && echo "$CN found: it keeps working, oppo-dv-mkv starts first and then hands over to it"
echo "firmware: bdpprog.1 md5 $(m5 $PLAYER), running player program ${RUN:-unknown}"
[ -n "$MENU" ] && [ -n "$MENU_NN" ] && { echo "  factory menu shortcut $MENU_NN"; MENU=; MENU_R=$MENU_NN; }
[ -n "$DV" ] && [ -z "$DV_WHY" ] && echo "video driver: $DVK" && echo "black letterbox bars: $(ck $BCHECK)" \
  && echo "non-square pixels (stretched to 16:9): $(ck $ACHECK)" \
  && echo "4:3 / 16:9 flag in Source Direct (SD): $(ck $FCHECK)" \
  && echo "Dolby Vision off after playback: $(ck $XCHECK)" \
  && echo "TV-led Dolby Vision metadata (CM 2.9 / CM 4.0): $(ck $CCHECK)" \
  && echo "MKVs without VPS/SPS/PPS in the hvcC: $(ck $HCHECK)" \
  && echo "next file after a stopped MP4 with audio: $(ck $TCHECK)" \
  && echo "profile 7 MP4s that stop after a second: $(ck $ECHECK)" \
  && echo "HDR10+: $(ck $PCHECK)" \
  && echo "video options: $(ck $VCHECK | tr '\n' ' ')"
[ -n "$SUBS" ] && [ -z "$SUBS_WHY" ] && echo "subtitles: $(echo $SCK)"
[ -n "$MENU" ] && [ -z "$MENU_WHY" ] && echo "factory menu: $(echo $MCK)"
ISO=; [ -n "$DV" ] && [ -z "$DV_WHY" ] && [ "$ICK" = supported ] && ISO=1
[ -n "$DV" ] && [ -z "$DV_WHY" ] && echo "DLNA disc images: $(echo ${ICK:-not in this zip})"
PAGE=; [ -n "$DV" ] && [ -z "$DV_WHY" ] && [ "$PGK" = supported ] && PAGE=1
[ -n "$DV" ] && [ -z "$DV_WHY" ] && echo "Setup > Extras page: $(echo ${PGK:-not in this zip})"
SMB=; [ -n "$DV" ] && [ -z "$DV_WHY" ] && [ "$NCK" = supported ] && SMB=1
[ -n "$DV" ] && [ -z "$DV_WHY" ] && echo "SMB2/SMB3 shares: $(echo ${NCK:-not in this zip})"
BMSG=; [ "$BMCK" = supported ] && BMSG=1
echo "boot message: $(echo ${BMCK:-not in this zip})"
for p in DV SUBS MENU; do
  eval "on=\$$p; why=\$${p}_WHY"
  [ -n "$on" ] || continue
  case $p in DV) n="Dolby Vision MKV fix";; SUBS) n="subtitle improvements";; MENU) n="factory menu shortcut";; esac
  if [ -n "$why" ]; then echo "  $n skipped: $why"; eval "$p=; ${p}_R=\"NOT installed - \$why\""
  else eval "${p}_R=installed"; fi
done
[ "$DV_R" = installed ] && { [ -n "$ISO" ] && DV_R="installed (with DLNA disc images" || DV_R="installed (DLNA disc images: not supported on this player program"
  [ -n "$PAGE" ] && DV_R="$DV_R; Setup > Extras page)" || DV_R="$DV_R; Setup > Extras page: not available on this player program)"; }
# without the page the options can only be changed from the stick: say how (log and result file)
[ -n "$DV" ] && [ -z "$PAGE" ] && { NOPAGE="Setup > Extras is not available on this player program. To change an option, edit oppo-dv-mkv-options.txt on the USB stick (next to the AutoScript folder) and run the installer again; the other options set on the player are kept."
  echo "  $NOPAGE"; }
# jb_overlay's dark theme brings its own menu images: the subtitle colour squares keep the theme's colours there
[ -n "$SUBS" ] && [ "$CN" = jb_overlay ] && SUBS_R="installed (with the jb_overlay dark theme the colour squares in the subtitle menu keep the theme's colours)"
if [ -z "$DV$SUBS$MENU" ] && [ -n "$MENU_NN" ] && [ -z "$IN_DV$IN_SUBS" ]; then
  echo "NOTHING TO INSTALL: this player does not need the factory menu shortcut (see above). Nothing was changed."
  HEAD="NOTHING TO INSTALL - this player does not need it. Nothing was changed."; result; exit 0
fi
[ -n "$DV$SUBS$MENU" ] || fail "none of the parts in this zip can be installed safely on this player"
FILES="dvmkv.sh${BMSG:+ bootmsg.sh bootmsg.bin}${DV:+ dvhook.sh p7kel.sh bgfix.sh sarfix.sh arflag.sh dvexit.sh dvcm.sh hvccfix.sh ftrfix.sh mp4elfix.sh hdr10p.sh audedid.sh uopfree.sh bdregion.sh bdhook.bin bdhook.sym bdregiond bdregion bdhdmv bdcallgraph alacdec.bin vidopt.sh isomusic.sh}${ISO:+ dlnaiso dlnaiso.sh dmrhook.sh dmrhook.bin}${SMB:+ smbbr smbbr.sh}${PAGE:+ xtmenu.sh xtload.bin xtmenu.bin extsub.sh extsub.bin extmulti.bin}${SUBS:+ subs.sh}${MENU:+ fpage.sh}"
for f in $FILES bdpprog ${SUBS:+$(for q in $SQUARES; do echo sq$q.png; done) font.bin.gz font_sub.patch}; do
  [ -f $S/oppo-dv-mkv/$f ] || fail "missing $f on the stick (unzip the whole release)"
  grep -q " $f\$" $S/oppo-dv-mkv/MD5SUMS && [ "$(m5 $S/oppo-dv-mkv/$f)" = "$(grep " $f\$" $S/oppo-dv-mkv/MD5SUMS | cut -d' ' -f1)" ] \
    || fail "$f on the stick is corrupt (md5 mismatch) - re-copy the release"
done
waitload
WROTE=1; mkdir -p $D || fail "cannot create $D"
[ -e $D/edid.sh ] && rm -f $D/edid.sh && echo "  $D/edid.sh removed (left over from a test build; nothing runs it)"
put(){  # atomic copy: $1 source, $2 destination
  [ "$(m5 $1)" = "$(m5 $2)" ] && { echo "  $2 up to date"; return 0; }
  cp $1 $2.tmp && chmod 755 $2.tmp && sync && [ "$(m5 $2.tmp)" = "$(m5 $1)" ] && mv $2.tmp $2 && sync || return 1
  echo "  $2 installed"
}
for f in $FILES; do put $S/oppo-dv-mkv/$f $D/$f || fail "writing $D/$f"; done
[ -z "$DV" ] && [ -e $D/p7kel.sh ] && rm -f $D/dvhook.sh $D/p7kel.sh $D/bgfix.sh $D/sarfix.sh $D/arflag.sh $D/dvexit.sh $D/dvcm.sh $D/hvccfix.sh $D/ftrfix.sh $D/mp4elfix.sh $D/hdr10p.sh $D/audedid.sh $D/alacdec.bin $D/bdpaudec.db $D/vidopt.sh $D/isomusic.sh && echo "  Dolby Vision MKV fix not installed now: older copy removed"
[ -z "$ISO" ] && [ -e $D/dmrhook.sh ] && rm -f $D/dlnaiso $D/dlnaiso.sh $D/dmrhook.sh $D/dmrhook.bin && echo "  DLNA disc images not installed now: older copy removed"
[ -z "$SMB" ] && [ -e $D/smbbr.sh ] && rm -f $D/smbbr $D/smbbr.sh && echo "  SMB2/SMB3 shares not installed now: older copy removed"
[ -z "$BMSG" ] && [ -e $D/bootmsg.sh ] && rm -f $D/bootmsg.sh $D/bootmsg.bin && echo "  boot message not installed now: older copy removed"
[ -z "$PAGE" ] && [ -e $D/xtmenu.sh ] && rm -f $D/xtmenu.sh $D/xtload.bin $D/xtmenu.bin && echo "  Setup > Extras page not installed now: older copy removed"
if [ -n "$DV" ]; then
  # audio DSP decoders: the player's own file, with the ALAC decoder of firmware 56/60 appended and its entry (index 28,
  # offset field at byte 1276) pointed at it. 65's ALAC decoder is too slow for some 192 kHz files (crackling).
  if [ "$(m5 $DBORIG)" != 0abee82b1ea7bc77d3db30907355376b ]; then rm -f $D/bdpaudec.db; echo "  audio decoder file: unexpected original file (skipped)"
  elif [ "$(m5 $D/bdpaudec.db)" = 31b1901fc4114ea4911ff04757959651 ]; then echo "  $D/bdpaudec.db up to date"
  else
    I=$D/bdpaudec.db.tmp
    cat $DBORIG $D/alacdec.bin > $I && printf '\010\173\023\000' | dd of=$I bs=1 seek=1276 conv=notrunc 2>/dev/null
    sync; [ "$(m5 $I)" = 31b1901fc4114ea4911ff04757959651 ] && mv $I $D/bdpaudec.db && sync \
      && echo "  $D/bdpaudec.db built" || { rm -f $I; echo "  audio decoder file could not be built (skipped)"; }
  fi
fi
if [ -n "$DV" ]; then   # MP4 audio/subtitle language list: oppo-dv-mkv-languages.txt next to the AutoScript folder
  # Keep the player's list: the stick file replaces it only when it lists other languages than the file as shipped
  # (languages.default, compared by the codes, so line ends and comments do not count), or when the player has no list
  # yet. A line NONE in the stick file clears the list (the file as shipped is installed).
  LS=${S%/*}/oppo-dv-mkv-languages.txt; LD=$S/oppo-dv-mkv/languages.default
  lst(){ [ -f "$1" ] && echo $(tr -d '\r' < $1 | grep -v '^[[:space:]]*#' | awk 'NF{print $1}'); }
  codes(){ lst "$1" | tr a-z A-Z; }
  if [ -f $LS ]; then
    lc=$(codes $LS); dc=$(codes $LD)
    case " $lc " in
      *" NONE "*)
        if [ -f $LD ]; then put $LD $D/languages.txt || fail "writing $D/languages.txt"; else rm -f $D/languages.txt; fi
        echo "  language list (MP4, MKV): cleared (NONE in oppo-dv-mkv-languages.txt)";;
      *)
        if [ "$lc" = "$dc" ] && [ -f $D/languages.txt ]; then
          l=$(lst $D/languages.txt); echo "  language list (MP4, MKV): ${l:-none} kept from the player (oppo-dv-mkv-languages.txt on the stick lists no other languages)"
        else put $LS $D/languages.txt || fail "writing $D/languages.txt"
          echo "  language list (MP4, MKV): $(l=$(lst $LS); echo "${l:-none (the player keeps the first tracks)}")"; fi;;
    esac
  elif [ -f $D/languages.txt ]; then echo "  $D/languages.txt kept (no oppo-dv-mkv-languages.txt on the stick)"; fi
fi
# options: video options (vidopt.sh), DV MKV / L5, DLNA disc images, the boot message and the Setup page (dvmkv.sh),
# read at every boot; Setup > Extras changes the installed copy.
# Keep the player's settings: a line of the stick file that still has the release's value (options.default, the same
# file as shipped) gets the installed value; a line the user changed on the stick wins. New options come with the
# stick file; installed lines the stick file does not have are kept at the end.
OS=${S%/*}/oppo-dv-mkv-options.txt; OD=$S/oppo-dv-mkv/options.default
if [ -f $OS ]; then
  if [ -f $D/options.txt ] && [ -f $OD ]; then
    OPN=$D/options.txt.new; OPR=$D/options.txt.rep; rm -f $OPN $OPR
    awk -v F=$OD -v I=$D/options.txt -v R=$OPR '
      function key(s) { if (!match(s, /^[ \t]*[A-Za-z0-9_]+[ \t]*=/)) return ""; s = substr(s, 1, RLENGTH - 1); gsub(/[ \t]/, "", s); return s }
      function val(s) { sub(/^[ \t]*[A-Za-z0-9_]+[ \t]*=[ \t]*/, "", s); match(s, /^[A-Za-z0-9_-]*/); return tolower(substr(s, 1, RLENGTH)) }
      BEGIN { while ((getline l < F) > 0) { sub(/\r$/, "", l); if (l !~ /^[ \t]*#/ && (k = key(l)) != "") d[k] = val(l) }
              while ((getline l < I) > 0) { sub(/\r$/, "", l); if (l !~ /^[ \t]*#/ && (k = key(l)) != "") { i[k] = val(l); il[k] = l } } }
      { sub(/\r$/, ""); k = ($0 ~ /^[ \t]*#/) ? "" : key($0)
        if (k == "") { print; next }
        seen[k] = 1
        if ((k in d) && (k in i) && val($0) == d[k] && i[k] != d[k]) { print k " = " i[k]; print "kept " k " " i[k] > R; next }
        if ((k in i) && val($0) != i[k]) print "changed " k " " val($0) > R
        print }
      END { for (k in il) if (!(k in seen)) { print il[k]; print "kept " k " " i[k] > R } }' $OS > $OPN \
      && [ -s $OPN ] && put $OPN $D/options.txt || { rm -f $OPN $OPR; fail "writing $D/options.txt"; }
    rm -f $OPN
    # $OPR exists only when an option was kept or changed: the player's gawk aborts on a missing file (bash then
    # prints a bare "Aborted" line), so it is read only when it is there
    OPK=; OPC=
    [ -s $OPR ] && OPK=$(awk '$1 == "kept" {printf "%s%s %s", n++ ? ", " : "", $2, $3}' $OPR 2>/dev/null)
    [ -s $OPR ] && OPC=$(awk '$1 == "changed" {printf "%s%s %s", n++ ? ", " : "", $2, $3}' $OPR 2>/dev/null); rm -f $OPR
    [ -n "$OPK$OPC" ] && echo "  options: ${OPK:+kept from the player: $OPK}${OPK:+${OPC:+; }}${OPC:+changed by the stick file: $OPC}"
  else put $OS $D/options.txt || fail "writing $D/options.txt"; fi
  v(){ x=$(tr -d '\r' < $D/options.txt | grep -v '^[[:space:]]*#' | sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*\([A-Za-z0-9_-]*\).*/\1/p" | sed -n '$p' | tr A-Z a-z); echo ${x:-${2:-stock}}; }
  echo "  options: dv_mkv $(v dv_mkv on), dv_l5 $(v dv_l5 on), forced_subs $(v forced_subs off), native_25p $(v native_25p), menu_refresh $(v menu_refresh), default_language $(v default_language), dlna_iso $(v dlna_iso on), hdr10plus $(v hdr10plus on), dynamic_hdr $(v dynamic_hdr dv), audio_edid_override $(v audio_edid_override off), smb23 $(v smb23 on), boot_message $(v boot_message on), setup_extras $(v setup_extras on), uop_free $(v uop_free off), bd_region $(v bd_region off), ext_subs $(v ext_subs on)"
elif [ -f $D/options.txt ]; then echo "  $D/options.txt kept (no oppo-dv-mkv-options.txt on the stick)"; fi
# options that are on while their part cannot run on this player program: say so (log and result file)
if [ -n "$DV" ] && [ -f $D/options.txt ]; then
  ov(){ tr -d '\r' < $D/options.txt | grep -v '^[[:space:]]*#' | sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*\([A-Za-z0-9_-]*\).*/\1/p" | sed -n '$p' | tr A-Z a-z; }
  noeff(){ NOEFF="$NOEFF${NOEFF:+, }$1"; }
  VCK=$(ck $VCHECK)
  [ "$(ov bd_region)" = on ] && ! ck $BRCHECK >/dev/null && noeff "bd_region (Auto Region)"
  [ "$(ov uop_free)" = on ] && ! ck $UFCHECK >/dev/null && noeff "uop_free (UOP Free)"
  [ "$(ov native_25p)" = on ] && echo "$VCK" | grep -q "^25p/30p: not supported" && noeff "native_25p"
  case $(ov menu_refresh) in ''|stock) ;; *) echo "$VCK" | grep -q "^menu refresh: not supported" && noeff "menu_refresh";; esac
  case $(ov default_language) in ''|stock) ;; *) echo "$VCK" | grep -q "^default language: not supported" && noeff "default_language";; esac
  [ -z "$ISO" ] && [ "$(ov dlna_iso)" != off ] && noeff "dlna_iso (DLNA disc images)"
  [ -z "$SMB" ] && [ "$(ov smb23)" != off ] && noeff "smb23 (SMB2/SMB3)"
  [ -z "$BMSG" ] && [ "$(ov boot_message)" != off ] && noeff "boot_message"
  [ -z "$PAGE" ] && [ "$(ov ext_subs)" != off ] && noeff "ext_subs (external subtitles)"
  [ -n "$NOEFF" ] && echo "  options with no effect on this player program (their part cannot run here): $NOEFF"
fi
[ -z "$MENU" ] && [ -e $D/fpage.sh ] && rm -f $D/fpage.sh && echo "  factory menu shortcut not installed now: older copy removed"
if [ -n "$SUBS" ]; then
  # subtitle menu squares: rebuild image_bdp83.bin from the player's own file + our 8 colour squares
  if [ "$(m5 $RESORIG)" != 463cec5560b62e5c60fe584b6d14e20b ]; then echo "  subtitle menu image: unexpected original file (skipped)"
  elif [ "$(m5 $D/image_bdp83.bin)" = 44bedb87bacfc5217ec22cffd2b18295 ]; then echo "  $D/image_bdp83.bin up to date"
  else
    I=$D/image_bdp83.bin.tmp; cp $RESORIG $I || fail "copying image_bdp83.bin"
    for e in 09:4516:865358:2837:113 11:4556:871032:2837:113 18:4696:890888:2838:113 19:4716:893726:2838:113 \
             20:4736:896564:2838:113 21:4756:899402:2837:112 22:4776:902239:2838:113 23:4796:905077:2838:113; do
      IFS=: read q tab off old new <<EOT
$e
EOT
      dd if=$S/oppo-dv-mkv/sq$q.png of=$I bs=1 seek=$off conv=notrunc 2>/dev/null
      dd if=/dev/zero of=$I bs=1 seek=$((off + new)) count=$((old - new)) conv=notrunc 2>/dev/null
      printf "\\$(printf %o $new)\\000\\000\\000" | dd of=$I bs=1 seek=$tab conv=notrunc 2>/dev/null
    done
    sync; [ "$(m5 $I)" = 44bedb87bacfc5217ec22cffd2b18295 ] && mv $I $D/image_bdp83.bin && sync \
      && echo "  $D/image_bdp83.bin built" || { rm -f $I; echo "  subtitle menu image could not be built (skipped)"; }
  fi
  # subtitle font: the player's font with the letters subtitles need added (Hungarian double acute, Romanian comma
  # below, Traditional Chinese); used from the next boot when the menu language uses the main font
  if [ "$(m5 $FONTORIG)" != dbc31c6c4979ef4e86d7723c18bf4eed ]; then rm -f $D/font.bin; echo "  subtitle font: unexpected original file (skipped)"
  elif [ "$(m5 $D/font.bin)" = 6b363141da37336f88009ace6dd9a9be ]; then echo "  $D/font.bin up to date"
  else
    I=$D/font.bin.tmp
    gunzip -c $S/oppo-dv-mkv/font.bin.gz > $I; sync
    [ "$(m5 $I)" = 6b363141da37336f88009ace6dd9a9be ] && mv $I $D/font.bin && sync \
      && echo "  $D/font.bin installed" || { rm -f $I; echo "  subtitle font could not be installed (skipped)"; }
  fi
  # Chinese menu font: the player's font_sub.bin without the stray line the player draws under U+6838 and right of U+735B (a
  # contour with no area in each); used from the next boot when the menu language is Chinese. Each range = new bytes
  # from font_sub.patch (src/subtitles/mkfontsub.py), in this order
  if [ "$(m5 $FONTSUBORIG)" != f67fafbadd186fd7fd7f4b7420267c03 ]; then rm -f $D/font_sub.bin; echo "  Chinese menu font: unexpected original file (skipped)"
  elif [ "$(m5 $D/font_sub.bin)" = d9bb82591d142f9e8344b290a6673500 ]; then echo "  $D/font_sub.bin up to date"
  else
    I=$D/font_sub.bin.tmp; PO=0
    if cp $FONTSUBORIG $I; then
      for e in 2200800:340 3203944:480 156:4 336:4; do
        dd if=$S/oppo-dv-mkv/font_sub.patch of=$I bs=1 skip=$PO seek=${e%:*} count=${e#*:} conv=notrunc 2>/dev/null; PO=$((PO + ${e#*:}))
      done
    fi
    sync; [ "$(m5 $I)" = d9bb82591d142f9e8344b290a6673500 ] && mv $I $D/font_sub.bin && sync \
      && echo "  $D/font_sub.bin built" || { rm -f $I; echo "  Chinese menu font could not be built (skipped)"; }
  fi
elif [ -e $D/subs.sh ] || [ -e $D/image_bdp83.bin ] || [ -e $D/font.bin ] || [ -e $D/font_sub.bin ]; then
  rm -f $D/subs.sh $D/image_bdp83.bin $D/font.bin $D/font_sub.bin; echo "  subtitle improvements not installed now: older copy removed"
fi
rm -f $D/disable $D/bootcount
if [ -n "$CHAIN" ] && ! ours; then   # keep the jb_overlay boot script; our wrapper runs it instead of the player
  put $U/bdpprog $PREV || fail "saving the $CN boot script"
fi
put $S/oppo-dv-mkv/bdpprog $U/bdpprog || fail "writing $U/bdpprog"   # wrapper last: only active once all files are in
sync
WHAT=; [ -n "$DV" ] && WHAT="Dolby Vision MKV fix"; [ -n "$SUBS" ] && WHAT="${WHAT:+$WHAT + }subtitle improvements"
[ -n "$MENU" ] && WHAT="${WHAT:+$WHAT + }factory menu shortcut"
SKIP=; case "$DV_R$SUBS_R$MENU_R" in *NOT*) SKIP=1;; esac
echo "INSTALLED $VERSION ($WHAT$([ -n "$CHAIN" ] && echo ", chained to $CN"))$([ -n "$SKIP" ] && echo "; some parts were skipped, see oppo-dv-mkv-result.txt")."
echo "After the restart it is active at every boot; its log is $D/dvmkv.log on the player."
HEAD2="INSTALLED. Remove the USB stick and unplug the player's power cable for 10 seconds (the POWER button is not enough)."
HEAD="INSTALLED. The player restarts by itself; then it is active (AutoScript.TSS on the stick was renamed to AutoScript.TSS.done, so it does not install again: to install again, copy the zip to the stick again)."
if restart "oppo-dv-mkv $VERSION installed" installed; then result
else HEAD=$HEAD2; echo "$HEAD2"; bigwarn "oppo-dv-mkv $VERSION installed"; result; fi
