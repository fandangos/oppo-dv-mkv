#!/usr/bin/env python3
# mkedidsh.py STOCKDIR BUILDDIR > edid.sh : writes the player-side installer for edid.S (three driver builds)
import sys, glob, os
stockdir, builddir = sys.argv[1], sys.argv[2]
builds = []
for c in ("7ebd6d38", "7ebd6d68", "7ebd6d3c"):
    st = open(glob.glob(os.path.join(stockdir, "stock_*_%s.hex" % c))[0]).read().split()
    st = "".join(st)
    f = open(os.path.join(builddir, "edid-%s.txt" % c)).read().split()
    bl = f[2].split("=")[1]; k = f[4]
    assert len(st) == 624 and len(k) == 624, c
    builds.append((c, st, k, bl))
print(r'''#!/bin/sh
# oppo-dv-mkv: EDID overrides (bdpdrv1 kernel RAM patch, part of the Dolby Vision MKV fix). Source: edid.S
# usage: audio on|off | video on|off | status | check
#   audio (option audio_edid_override): the driver also parses a built-in audio + speaker block (7.1 PCM to 192 kHz,
#         DD, DD+ Atmos, DTS, DTS-HD, DTS:X, TrueHD Atmos), so these formats are there whatever the EDID says.
#         "on" also adds them to the EDID read before (debug console command hdmi.auddecedid; AVD_GetEdid).
#   video (option video_edid_sdr): the driver no longer sees the HDR10 / HLG, HDR10+ and Dolby Vision blocks of the
#         EDID, so the player works as with an SDR-only TV (Dolby Vision is tone-mapped to SDR by the player's Dolby
#         engine). Only from the next EDID read: switch on before the player reads the TV (boot), or switch the TV /
#         receiver input once. Never forces an EDID read (that broke the read before).
# One hook (fgParserExtEDID's bl vParserCEADataBlock) over two unused debug functions (_SetUserAudDecEdid +
# _SetUserPcmEdid, 312 bytes, at one of three addresses); the flags word at +0x9c says which part is on.
export PATH=/bin:/sbin:/usr/bin:/usr/sbin:/usr/local/bin
grep -q "^bdpdrv1 .* 0x7e8d3000 " ${OPPODV_MODULES:-/proc/modules} || { echo "bdpdrv1 not at 0x7e8d3000 (unsupported firmware)"; exit 1; }
u32(){ dd if=/dev/mem bs=4 skip=$(( $1 / 4 )) count=1 2>/dev/null | hexdump -v -e '1/4 "%u"'; }
pa(){ l1=$(u32 $((0x4000 + ($1 >> 20) * 4))); [ $((l1 & 3)) = 2 ] && { echo $(( (l1 & 0xfff00000) | ($1 & 0xfffff) )); return; }
      pte=$(u32 $(( (l1 & 0xfffffc00) + (($1 >> 12) & 0xff) * 4 ))); echo $(( (pte & 0xfffff000) | ($1 & 0xfff) )); }
rdm(){ dd if=/dev/mem bs=1 skip=$(pa $1) count=$2 2>/dev/null | hexdump -v -e "$2/1 \"%02x\""; }   # within one page
wrm(){ printf "$(echo $2 | sed 's/../\\x&/g')" | dd of=/dev/mem bs=1 seek=$(pa $1) conv=notrunc 2>/dev/null; }   # hex string
SITE=0x7ebb8bb8; O=eff8ffeb                                # fgParserExtEDID: bl vParserCEADataBlock''')
for c, st, k, bl in builds:
    print("S_%s=%s" % (c, st))
    print("K_%s=%s" % (c, k))
    print("B_%s=%s" % (c, bl))
print(r'''mask(){ echo $1 | cut -c1-312; echo $1 | cut -c321-624; }   # all but the flags word (+0x9c)
state(){
  a=$(rdm 0x7ebb8bac 12); [ "$a" = 041048e2040084e27110efe6 ] || { echo "unexpected code at 0x7ebb8bac"; return 1; }
  a=$(rdm 0x7ebb8bbc 12); [ "$a" = 0100a0e31cd08de2f08fbde8 ] || { echo "unexpected code at 0x7ebb8bbc"; return 1; }
  a=$(rdm 0x7ebb6f7c 24); [ "$a" = f04f2de90030a0e384bf9fe50040a0e10350a0e124d04de2 ] || { echo "unexpected code at 0x7ebb6f7c"; return 1; }
  a=$(rdm 0x7ebb0848 8); [ "$a" = 0400a0e35a0d00ea ] || { echo "unexpected code at 0x7ebb0848"; return 1; }
  a=$(rdm 0x7eb89a74 16); [ "$a" = 13402de90110a0e30400a0e304108de5 ] || { echo "unexpected code at 0x7eb89a74"; return 1; }
  site=$(rdm $SITE 4)
  for c in 7ebd6d38 7ebd6d68 7ebd6d3c; do
    eval "s=\$S_$c; k=\$K_$c; b=\$B_$c"; a=$(rdm 0x$c 312)
    if [ "$a" = $s ]; then [ $site = $O ] && { echo "stock $c 0"; return 0; }; echo "unexpected $site at $SITE"; return 1; fi
    if [ "$(mask $a)" = "$(mask $k)" ]; then
      f=$(( 0x$(echo $a | cut -c313-320 | sed 's/\(..\)\(..\)\(..\)\(..\)/\4\3\2\1/') ))
      case $site in $O) echo "off $c $f"; return 0;; $b) echo "on $c $f"; return 0;; esac
      echo "unexpected $site at $SITE"; return 1
    fi
  done; echo "unexpected code at the cave (an older audio EDID patch is active until the next restart?)"; return 1; }
show(){ case $1 in stock|off) f=0;; *) f=$2;; esac
  echo "audio $([ $((f & 1)) = 1 ] && echo on || echo off), video SDR only $([ $((f & 2)) = 2 ] && echo on || echo off)"; }
s=$(state) || { echo "$s, nothing written"; exit 1; }
set -- "$1" "$2" $s      # $3 stock|off|on $4 cave $5 flags
st=$3; C=0x$4; F=$5; [ $st = on ] || F=0
eval "k=\$K_$4; b=\$B_$4"
setf(){ n=$1
  if [ $st = stock ]; then wrm $C $k; [ "$(rdm $C 312)" = $k ] || { echo "cave write failed"; exit 1; }; fi
  v=$(printf '%08x' $n | sed 's/\(..\)\(..\)\(..\)\(..\)/\4\3\2\1/'); wrm $((C + 0x9c)) $v
  [ "$(rdm $((C + 0x9c)) 4)" = $v ] || { echo "flags write failed"; exit 1; }
  if [ $n = 0 ]; then wrm $SITE $O; [ "$(rdm $SITE 4)" = $O ] || { echo "hook write failed"; exit 1; }
  else wrm $SITE $b; [ "$(rdm $SITE 4)" = $b ] || { echo "hook write failed"; exit 1; }; fi; }
case "$1 $2" in
"check "*) echo "compatible ($st)";;
"audio on") [ $((F & 1)) = 1 ] && { echo "audio already on"; exit 0; }
     setf $((F | 1)); printf "hdmi.auddecedid 1\nquit\n" | cliprog >/dev/null 2>&1; echo "audio on";;
"audio off") [ $((F & 1)) = 0 ] && { echo "audio already off"; exit 0; }
     setf $((F & ~1)); echo "audio off (from the next EDID read on)";;
"video on") [ $((F & 2)) = 2 ] && { echo "video SDR only already on"; exit 0; }
     setf $((F | 2)); echo "video SDR only on (from the next EDID read on)";;
"video off") [ $((F & 2)) = 0 ] && { echo "video SDR only already off"; exit 0; }
     setf $((F & ~2)); echo "video SDR only off (from the next EDID read on)";;
"status "*) show $st $F;;
*) echo "usage: edid.sh audio on|off | video on|off | status | check"; exit 2;;
esac''')
