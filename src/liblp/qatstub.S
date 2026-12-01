@ IP control QAT (and the other users of the player program's short audio-name function, RU 0xa72b64...): that function's
@ switch on the audio code has no name for Dolby TrueHD at all (code 0x1a: MKV TrueHD since v2.2.0, and Blu-ray), so the
@ answer had an empty codec. dvhook.sh points code 0x1a's switch entry at the "MP3" case and makes that case jump here
@ (ldr.w pc through the case's own literal word, which then holds this entry): code 0x1a gets "TrueHD", every other code
@ the case's own string, then back to the strcat after the cases. Kept in the jailbreak's free .text1 (RWX), as the
@ program works with it while liblp is unloaded. No relocations: everything is pc-relative.
@ Entered with the function's registers and stack: r0 = the text buffer, the audio code at [sp, #12].
    .syntax unified
    .thumb
    .text
    .global qs_hdr
qs_hdr:
    .ascii "QATN"              @ +0  magic
qs_orig: .word 0               @ +4  the case's own string (RU: "MP3", 0xd60d6b)
qs_back: .word 0               @ +8  the strcat call after the cases (Thumb address | 1)
    .thumb_func
qs_entry:                      @ +12
    ldr r3, [sp, #12]
    cmp r3, #0x1a
    beq 1f
    ldr r1, qs_orig
    ldr pc, qs_back
1:  adr r1, qs_th
    ldr pc, qs_back
    .p2align 2
qs_th: .asciz "TrueHD"
