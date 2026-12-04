#!/bin/sh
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
SITE=0x7ebb8bb8; O=eff8ffeb                                # fgParserExtEDID: bl vParserCEADataBlock
S_7ebd6d38=000051e30100501338402de90140a0e1020000da040091e5000050e30700001a58009fe580a5f0eb54009fe57ea5f0eb50009fe57ca5f0eb4c009fe50c0000ea07f4f0eb0050a0e1080094e504f4f0eb7000efe6020050e30400000a2c009fe571a5f0eb7500ffe6c077ffeb010000ea1c009fe56ca5f0eb0000a0e33880bde8eb13cc7eff13cc7e3514cc7e6914cc7e3c04cc7e4604cc7e030050e3f8402de9050000ca78009fe55fa5f0eb74009fe55da5f0eb70009fe5160000ea0140a0e1040091e5e6f3f0eb0070a0e1080094e5e3f3f0eb0060a0e10c0094e5e0f3f0eb0050a0e1100094e5ddf3f0eb7000efe6020050e30600000a30009fe54aa5f0eb7700efe67610efe67520efe68777ffeb010000ea18009fe543a5f0eb0000a0e3f880bde89b14cc7eab14cc7eed14cc7e3c04cc7e4604cc7e
K_7ebd6d38=10402de990009fe5010010e30500000abe66ffeb010050e30200001a0f0000eb0000a0e344cbfeeb0000a0e31080bde870402de90040a0e10150a0e158609fe5020016e31500001b0400a0e10510a0e17b80ffeb010016e30000001b7080bde804008fe21a10a0e37580ffea350f7f071507503d1ec05706035f7e015f7e03677e03835f00000000000000000000000000000000000000001eff2fe100000000053084e00420a0e1030052e11eff2f210000d2e51f1000e2a002a0e1070050e30f00001a010051e30d00003a0100d2e506c040e201005ce30700009a010050e30700001a040051e30500003a0200d2e5460050e38b0050130100001af000a0e30100c2e5012082e0012082e2e5ffffea00000000000000000000000000000000000000000000000000000000000000000000000000000000
B_7ebd6d38=6a7800eb
S_7ebd6d68=000051e30100501338402de90140a0e1020000da040091e5000050e30700001a58009fe574a5f0eb54009fe572a5f0eb50009fe570a5f0eb4c009fe50c0000eafbf3f0eb0050a0e1080094e5f8f3f0eb7000efe6020050e30400000a2c009fe565a5f0eb7500ffe6b477ffeb010000ea1c009fe560a5f0eb0000a0e33880bde88014cc7e9414cc7eca14cc7efe14cc7ed104cc7edb04cc7e030050e3f8402de9050000ca78009fe553a5f0eb74009fe551a5f0eb70009fe5160000ea0140a0e1040091e5daf3f0eb0070a0e1080094e5d7f3f0eb0060a0e10c0094e5d4f3f0eb0050a0e1100094e5d1f3f0eb7000efe6020050e30600000a30009fe53ea5f0eb7700efe67610efe67520efe67b77ffeb010000ea18009fe537a5f0eb0000a0e3f880bde83015cc7e4015cc7e8215cc7ed104cc7edb04cc7e
K_7ebd6d68=10402de990009fe5010010e30500000ab266ffeb010050e30200001a0f0000eb0000a0e338cbfeeb0000a0e31080bde870402de90040a0e10150a0e158609fe5020016e31500001b0400a0e10510a0e16f80ffeb010016e30000001b7080bde804008fe21a10a0e36980ffea350f7f071507503d1ec05706035f7e015f7e03677e03835f00000000000000000000000000000000000000001eff2fe100000000053084e00420a0e1030052e11eff2f210000d2e51f1000e2a002a0e1070050e30f00001a010051e30d00003a0100d2e506c040e201005ce30700009a010050e30700001a040051e30500003a0200d2e5460050e38b0050130100001af000a0e30100c2e5012082e0012082e2e5ffffea00000000000000000000000000000000000000000000000000000000000000000000000000000000
B_7ebd6d68=767800eb
S_7ebd6d3c=000051e30100501338402de90140a0e1020000da040091e5000050e30700001a58009fe57fa5f0eb54009fe57da5f0eb50009fe57ba5f0eb4c009fe50c0000ea06f4f0eb0050a0e1080094e503f4f0eb7000efe6020050e30400000a2c009fe570a5f0eb7500ffe6bf77ffeb010000ea1c009fe56ba5f0eb0000a0e33880bde8f313cc7e0714cc7e3d14cc7e7114cc7e4404cc7e4e04cc7e030050e3f8402de9050000ca78009fe55ea5f0eb74009fe55ca5f0eb70009fe5160000ea0140a0e1040091e5e5f3f0eb0070a0e1080094e5e2f3f0eb0060a0e10c0094e5dff3f0eb0050a0e1100094e5dcf3f0eb7000efe6020050e30600000a30009fe549a5f0eb7700efe67610efe67520efe68677ffeb010000ea18009fe542a5f0eb0000a0e3f880bde8a314cc7eb314cc7ef514cc7e4404cc7e4e04cc7e
K_7ebd6d3c=10402de990009fe5010010e30500000abd66ffeb010050e30200001a0f0000eb0000a0e343cbfeeb0000a0e31080bde870402de90040a0e10150a0e158609fe5020016e31500001b0400a0e10510a0e17a80ffeb010016e30000001b7080bde804008fe21a10a0e37480ffea350f7f071507503d1ec05706035f7e015f7e03677e03835f00000000000000000000000000000000000000001eff2fe100000000053084e00420a0e1030052e11eff2f210000d2e51f1000e2a002a0e1070050e30f00001a010051e30d00003a0100d2e506c040e201005ce30700009a010050e30700001a040051e30500003a0200d2e5460050e38b0050130100001af000a0e30100c2e5012082e0012082e2e5ffffea00000000000000000000000000000000000000000000000000000000000000000000000000000000
B_7ebd6d3c=6b7800eb
mask(){ echo $1 | cut -c1-312; echo $1 | cut -c321-624; }   # all but the flags word (+0x9c)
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
esac
