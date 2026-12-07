#!/bin/sh
# oppo-dv-mkv: HDR10+ in HEVC streams whose SEI comes before the stream headers (bdpdrv1 kernel RAM patch, part of the
# Dolby Vision MKV fix). usage: on|off|status|check
# The driver marks a picture as HDR10+ when it reads the ST 2094-40 SEI. Two other places marked the stream as HDR10
# again, also when the HDR10+ SEI of the same picture came first (usual in web releases):
# 1. every SPS with a PQ transfer (AUD, SEI, VPS, SPS, PPS);
# 2. every mastering display SEI with a PQ transfer that comes after the HDR10+ SEI (AUD, HDR10+ SEI, mastering SEI, ...).
# Such a keyframe went out as HDR10: the driver switched HDR10+ off and on again every 2-3 seconds, and the TV
# stuttered. 1: one instruction of i4VDecH265SPSPsr, "not Dolby Vision" becomes "SDR or HDR10" (type < 2). 2: four
# instructions of i4VDecH265SEIPsr (mastering display branch) run only for SDR or HDR10 (type < 2, flags of the type
# check just before). A stream that is HDR10+ stays HDR10+. The same code in every known v65 driver; checked by its bytes.
export PATH=/bin:/sbin:/usr/bin:/usr/sbin:/usr/local/bin
grep -q "^bdpdrv1 .* 0x7e8d3000 " ${OPPODV_MODULES:-/proc/modules} || { echo "bdpdrv1 not at 0x7e8d3000 (unsupported firmware)"; exit 1; }
u32(){ dd if=/dev/mem bs=4 skip=$(( $1 / 4 )) count=1 2>/dev/null | hexdump -v -e '1/4 "%u"'; }
pa(){ l1=$(u32 $((0x4000 + ($1 >> 20) * 4))); [ $((l1 & 3)) = 2 ] && { echo $(( (l1 & 0xfff00000) | ($1 & 0xfffff) )); return; }
      pte=$(u32 $(( (l1 & 0xfffffc00) + (($1 >> 12) & 0xff) * 4 ))); echo $(( (pte & 0xfffff000) | ($1 & 0xfff) )); }
rdm(){ dd if=/dev/mem bs=1 skip=$(pa $1) count=$2 2>/dev/null | hexdump -v -e "$2/1 \"%02x\""; }   # within one page
wrm(){ printf "$(echo $2 | sed 's/../\\x&/g')" | dd of=/dev/mem bs=1 seek=$(pa $1) conv=notrunc 2>/dev/null; }   # hex string
S=0x7eb22ea4; O=03208b17; N=03208b37                     # 1: strne r2, [fp, r3] -> strlo
M=0x7eb26564                                             # 2: ldr/ldr/bic/cmp (transfer = PQ?) -> ldrlo/ldrlo/biclo/cmplo
MO=88239fe5022094e70220c2e3100052e3; MN=88239f35022094370220c23310005233
state(){
  a=$(rdm 0x7eb22e7c 40); [ "$a" = 1c109de5a42591e50220c2e3100052e31100001a020053e3d8329fe5e4129f050120a0e30400a0e3 ] || { echo "unexpected code at 0x7eb22e7c"; return 1; }
  a=$(rdm 0x7eb22ea8 8); [ "$a" = 0120cb07d4229fe5 ] || { echo "unexpected code at 0x7eb22ea8"; return 1; }
  a=$(rdm 0x7eb2650c 24); [ "$a" = d0339fe5032094e7030052e3d300000a020052e30f00001a ] || { echo "unexpected code at 0x7eb2650c"; return 1; }
  a=$(rdm 0x7eb26574 12); [ "$a" = 0120a0030320840774239fe5 ] || { echo "unexpected code at 0x7eb26574"; return 1; }
  c=$(rdm $S 4); case $c in $O) s1=off;; $N) s1=on;; *) echo "unexpected $c at $S"; return 1;; esac
  c=$(rdm $M 16); case $c in $MO) s2=off;; $MN) s2=on;; *) echo "unexpected $c at $M"; return 1;; esac
  [ $s1 = $s2 ] && echo $s1 || echo partial; }        # partial: an older hdr10p.sh (only 1) is on
s=$(state) || { echo "$s, nothing written"; exit 1; }
case "$1" in
check) echo "compatible ($s)";;
on)  [ $s = on ] && { echo "already on"; exit 0; }
     wrm $M $MN; wrm $S $N; s=$(state); echo "on ($s)"; [ "$s" = on ] || exit 1;;
off) [ $s = off ] && { echo "already off"; exit 0; }
     wrm $S $O; wrm $M $MO; s=$(state); echo "off ($s)"; [ "$s" = off ] || exit 1;;
*)   echo $s;;
esac
