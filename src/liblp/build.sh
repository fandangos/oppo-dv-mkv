#!/bin/sh
# Builds build/dvhook.bin (Dolby Vision; Thumb C + ARM shims) and mp4/build/mp4*.bin (MP4 languages + tx3g subtitles,
# subtitle fixes, progressive/interlaced, Dolby Atmos names; mp4j.bin: MP4 Dolby Digital Plus Atmos).
# Same toolchain as ../kernel/build.sh. mp4/iso639.h and installer/oppo-dv-mkv-languages.txt come from mp4/gen_iso639.py.
set -e
cd "$(dirname "$0")"; mkdir -p build mp4/build
F="-mcpu=cortex_a9 -Os -ffreestanding -fno-builtin -fno-pic -fno-unwind-tables -fno-asynchronous-unwind-tables"
zig cc -target thumb-freestanding-eabi $F -c dvhook.c -o build/dvhook.o
zig cc -target arm-freestanding-eabi $F -c shims.S -o build/shims.o
ld.lld -static -T link.ld build/shims.o build/dvhook.o -o build/dvhook.elf
llvm-objcopy -O binary build/dvhook.elf build/dvhook.bin
[ $(stat -c %s build/dvhook.bin) -le 1024 ] || { echo "blob does not fit the cave"; exit 1; }
zig cc -target thumb-freestanding-eabi $F -ffunction-sections -c mp4/mp4.c -o mp4/build/mp4.o
zig cc -target arm-freestanding-eabi $F -c mp4/shims.S -o mp4/build/shims.o
H0=$(llvm-nm build/dvhook.elf | awk '$3 == "h0_tracks" {print "0x" $1}')   # MKV Tracks hook: k_tracks ends there
ld.lld -static -T mp4/link.ld --defsym=h0_tracks=$H0 --defsym=h2_mmed=0x$(llvm-nm build/dvhook.elf | awk '$3 == "h2_mmed" {print $1}') mp4/build/shims.o mp4/build/mp4.o -o mp4/build/mp4.elf
llvm-objcopy -O binary -j .text mp4/build/mp4.elf mp4/build/mp4.bin
llvm-objcopy -O binary -j .cave3 mp4/build/mp4.elf mp4/build/mp4b.bin
llvm-objcopy -O binary -j .cave4 mp4/build/mp4.elf mp4/build/mp4c.bin
llvm-objcopy -O binary -j .cave5 mp4/build/mp4.elf mp4/build/mp4d.bin
llvm-objcopy -O binary -j .cave6 mp4/build/mp4.elf mp4/build/mp4e.bin
llvm-objcopy -O binary -j .cave7 mp4/build/mp4.elf mp4/build/mp4f.bin
llvm-objcopy -O binary -j .cave8 mp4/build/mp4.elf mp4/build/mp4g.bin
llvm-objcopy -O binary -j .cave9 mp4/build/mp4.elf mp4/build/mp4h.bin
llvm-objcopy -O binary -j .cave10 mp4/build/mp4.elf mp4/build/mp4i.bin
llvm-objcopy -O binary -j .cave11 mp4/build/mp4.elf mp4/build/mp4j.bin
[ $(stat -c %s mp4/build/mp4j.bin) -le 1828 ] || { echo "MP4 Atmos blob does not fit vMPCTestOperation6"; exit 1; }
[ $(stat -c %s mp4/build/mp4i.bin) -le 736 ] || { echo "HDR10+ blob does not fit vMPCTestPlayMpgThr"; exit 1; }
[ $(stat -c %s mp4/build/mp4h.bin) -le 1052 ] || { echo "Dolby Digital Plus blob does not fit vMPCTestPlayVcdThr"; exit 1; }
[ $(stat -c %s mp4/build/mp4.bin) -le 2792 ] || { echo "mp4 blob does not fit vMPCTestOperation4"; exit 1; }
[ $(stat -c %s mp4/build/mp4b.bin) -le 2532 ] || { echo "mp4 pre-scan blob does not fit vMPCTestDvdRwdSpeedThr"; exit 1; }
[ $(stat -c %s mp4/build/mp4c.bin) -le 2044 ] || { echo "subtitle blob does not fit vMPCTestOperation1"; exit 1; }
[ $(stat -c %s mp4/build/mp4d.bin) -le 2392 ] || { echo "scan-type blob does not fit vMPCTestDvdRwdThr"; exit 1; }
[ $(stat -c %s mp4/build/mp4e.bin) -le 2556 ] || { echo "text subtitle blob does not fit vMPCMpgFilePbTest"; exit 1; }
[ $(stat -c %s mp4/build/mp4f.bin) -le 2064 ] || { echo "tx3g style blob does not fit vMPCTestPauseWithAThr"; exit 1; }
[ $(stat -c %s mp4/build/mp4g.bin) -le 2200 ] || { echo "MKV language list blob does not fit vMPCTestSendSetFileInf2Pipe"; exit 1; }
# subtitle menu rows: the trampoline kept in the player program (rowstub.S, pc-relative, no link step)
zig cc -target arm-freestanding-eabi $F -c rowstub.S -o build/rowstub.o
[ -z "$(llvm-readelf -r build/rowstub.o | grep -i 'R_ARM')" ] || { echo "rowstub.S has relocations"; exit 1; }
llvm-objcopy -O binary -j .text build/rowstub.o build/rowstub.bin
[ $(stat -c %s build/rowstub.bin) -le 256 ] || { echo "rowstub does not fit its 256 bytes"; exit 1; }
# IP control audio names (QAT): Dolby TrueHD's name, kept in the player program (qatstub.S, pc-relative)
zig cc -target thumb-freestanding-eabi $F -c qatstub.S -o build/qatstub.o
[ -z "$(llvm-readelf -r build/qatstub.o | grep -i 'R_ARM')" ] || { echo "qatstub.S has relocations"; exit 1; }
llvm-objcopy -O binary -j .text build/qatstub.o build/qatstub.bin
[ $(stat -c %s build/qatstub.bin) -le 64 ] || { echo "qatstub does not fit its 64 bytes"; exit 1; }
md5sum build/qatstub.bin build/rowstub.bin mp4/build/mp4h.bin build/dvhook.bin mp4/build/mp4.bin mp4/build/mp4b.bin mp4/build/mp4c.bin mp4/build/mp4d.bin mp4/build/mp4e.bin mp4/build/mp4f.bin mp4/build/mp4g.bin mp4/build/mp4j.bin
