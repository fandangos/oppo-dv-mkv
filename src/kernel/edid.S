@ oppo-dv-mkv: EDID overrides in the bdpdrv1 driver (kernel RAM patch, edid.sh). One hook for two options:
@   flags bit 0 (audio_edid_override): parse a built-in audio + speaker block after the TV's / receiver's blocks
@   flags bit 1 (video_edid_sdr): before parsing, hide the HDR static (ext tag 6) / dynamic (7) metadata blocks and
@           the Dolby Vision (OUI 00-D0-46) and HDR10+ (90-84-8B) vendor video blocks: the player sees an SDR-only TV
@ Site: fgParserExtEDID's `bl vParserCEADataBlock` (0x7ebb8bb8) -> hook. Cave: _SetUserAudDecEdid + _SetUserPcmEdid
@ (debug console commands "hdmi.auddecedid" / "hdmi.pcmedid", used by nothing else; 312 contiguous bytes, at one of
@ three addresses depending on the driver build). +0 = hdmi.auddecedid = "apply the audio blocks now";
@ +0x98 = hdmi.pcmedid = returns at once; +0x9c = flags word (edid.sh writes it).
    .syntax unified
    .arm
    .text
    .global _start
_start:                         @ hdmi.auddecedid: add the audio blocks to the EDID read already, refresh the driver's copy
    push {r4, lr}
    ldr  r0, flags
    tst  r0, #1
    beq  1f
    bl   i4GetEdidStatus
    cmp  r0, #1                 @ no EDID (nothing connected): the hook adds them when it is read
    bne  1f
    bl   extra
    mov  r0, #0
    bl   AVD_GetEdid
1:  mov  r0, #0
    pop  {r4, pc}
hook:                           @ fgParserExtEDID: bl vParserCEADataBlock -> here (r0 = data blocks, r1 = length)
    push {r4, r5, r6, lr}
    mov  r4, r0
    mov  r5, r1
    ldr  r6, flags
    tst  r6, #2
    blne hide
    mov  r0, r4
    mov  r1, r5
    bl   vParserCEADataBlock    @ what the TV or receiver reports
    tst  r6, #1
    blne extra
    pop  {r4, r5, r6, pc}
extra:
    adr  r0, blob
    mov  r1, #26
    b    vParserCEADataBlock
blob:
    .byte 0x35                  @ audio data block, 7 descriptors
    .byte 0x0f, 0x7f, 0x07      @ PCM, 8 channels, 32-192 kHz, 16/20/24 bit
    .byte 0x15, 0x07, 0x50      @ AC-3
    .byte 0x3d, 0x1e, 0xc0      @ DTS
    .byte 0x57, 0x06, 0x03      @ E-AC-3 with Atmos
    .byte 0x5f, 0x7e, 0x01      @ DTS-HD
    .byte 0x5f, 0x7e, 0x03      @ DTS-HD, DTS:X
    .byte 0x67, 0x7e, 0x03      @ TrueHD with Atmos
    .byte 0x83, 0x5f, 0x00, 0x00 @ speakers
    .balign 4
    .org 0x98
pcm:                            @ hdmi.pcmedid (its old entry point): nothing
    bx   lr
flags:
    .word 0                     @ +0x9c
hide:                           @ r4 = data blocks, r5 = length; renames the blocks above to the unused ext tag 0xF0
    add  r3, r4, r5             @ end (in the driver's own EDID copy)
    mov  r2, r4
1:  cmp  r2, r3
    bxhs lr
    ldrb r0, [r2]
    and  r1, r0, #0x1f          @ payload length
    lsr  r0, r0, #5             @ tag
    cmp  r0, #7                 @ extended tag block with at least the extended tag byte
    bne  8f
    cmp  r1, #1
    blo  8f
    ldrb r0, [r2, #1]           @ extended tag
    sub  r12, r0, #6
    cmp  r12, #1
    bls  5f                     @ 6 or 7: HDR static / dynamic metadata
    cmp  r0, #1                 @ vendor video block: OUI low byte 0x46 Dolby, 0x8B HDR10+
    bne  8f
    cmp  r1, #4
    blo  8f
    ldrb r0, [r2, #2]
    cmp  r0, #0x46
    cmpne r0, #0x8b
    bne  8f
5:  mov  r0, #0xf0
    strb r0, [r2, #1]
8:  add  r2, r2, r1
    add  r2, r2, #1
    b    1b
    .org 0x138                  @ end of the cave (312 bytes)
