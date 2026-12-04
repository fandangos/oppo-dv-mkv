#!/bin/sh
# build.sh [update] : edid.S for the three driver builds -> build/edid-<cave>.{bin,txt}, then build/edid.sh (player-side
# installer), compared with ../edid.sh (update: copied there). Run by ../build.sh.
# nix shell nixpkgs#zig nixpkgs#lld nixpkgs#llvm -c sh src/kernel/edid/build.sh
# stock_*_<cave>.hex = the 312 original bytes of _SetUserAudDecEdid + _SetUserPcmEdid in each driver build (dumps)
set -e; cd "$(dirname "$0")"; mkdir -p build
zig cc -target arm-freestanding-eabi -mcpu=cortex_a9 -marm -c ../edid.S -o build/edid.o
for C in 7ebd6d38 7ebd6d68 7ebd6d3c; do
  ld.lld -static -Ttext=0x$C --defsym i4GetEdidStatus=0x7ebb0848 --defsym AVD_GetEdid=0x7eb89a74 \
    --defsym vParserCEADataBlock=0x7ebb6f7c build/edid.o -o build/edid-$C.elf
  llvm-objcopy -O binary -j .text build/edid-$C.elf build/edid-$C.bin
  H=$(llvm-nm build/edid-$C.elf | awk '$3=="hook"{print $1}')
  W=$(printf '%08x' $(( 0xeb000000 | (((0x$H - 0x7ebb8bb8 - 8) / 4) & 0xffffff) )))
  BL=$(echo $W | sed 's/\(..\)\(..\)\(..\)\(..\)/\4\3\2\1/')
  echo "$C hook=$H bl=$BL size=$(stat -c %s build/edid-$C.bin) $(xxd -p build/edid-$C.bin | tr -d '\n')" > build/edid-$C.txt
done
[ $(stat -c %s build/edid-7ebd6d38.bin) = 312 ] || { echo "edid.S is not 312 bytes (the cave)"; exit 1; }
python3 -I mkedidsh.py . build > build/edid.sh
[ "$1" = update ] && cp build/edid.sh ../edid.sh
cmp -s build/edid.sh ../edid.sh || { echo "edid.sh does not match edid.S (sh src/kernel/edid/build.sh update)"; exit 1; }
echo "edid.sh matches edid.S"
