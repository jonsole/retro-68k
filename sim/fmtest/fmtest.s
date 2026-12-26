; FM synthesiser test (spec 18). Checks the core's words through both
; halves of a register and through byte writes, FMGATE, FMWTA and its step
; on a write to FMWTD, and a word the core sets at start-up; then plays the
; guide's single note (retro-hw docs/guide/fm_synth.md, Listing 1) for
; about 2 ms. The testbench (built with FM) counts the samples heard on the
; mixer's output and checks they are the synthesiser's. Prints PASS, or
; FAIL and the number of the first check that went wrong.

            include "hw.inc"

            org ROM
            dc.l    $010000             ; stack
            dc.l    start
            dcb.l   254,hang

; check: (source & mask) = expected, else FAIL with the number
EXPECT         macro
            moveq   #\4,d0
            move.l  \1,d1
            and.l   #\2,d1
            cmp.l   #\3,d1
            bne     failed
            endm

start:      move.w  #$2700,sr
            lea     SYSTEM,a5
            lea     CUSTOM,a4
            move.l  #SERCON_EN_M|SERCON_TXDROP_M,SERCON(a5)

            ; the core's words: word w at 0x800 + 2w, the even one in the high half
            move.w  #$1234,FM_NOTE(a4)
            move.w  #$5678,FM_NOTE+2(a4)
            EXPECT     FM_NOTE(a4),$FFFFFFFF,$12345678,1
            move.b  #$AB,FM_NOTE+4(a4)          ; word 2, its high byte
            move.b  #$CD,FM_NOTE+7(a4)          ; word 3, its low byte
            EXPECT     FM_NOTE+4(a4),$FFFFFFFF,$AB0000CD,2
            EXPECT     FM_ENVON(a4),$FFFFFFFF,$FFFFFFFF,3    ; every envelope on, from start-up

            ; FMGATE: the keys, in the low half
            move.w  #$A5C3,FMGATE+2(a4)
            EXPECT     FMGATE(a4),$FFFFFFFF,$0000A5C3,4
            move.w  #$FFFF,FMGATE(a4)           ; the high half is not kept
            EXPECT     FMGATE(a4),$FFFFFFFF,$0000A5C3,5
            move.l  #0,FMGATE(a4)

            ; FMWTA, and its step on a write of FMWTD's high byte
            move.w  #$0123,FMWTA+2(a4)
            EXPECT     FMWTA(a4),$FFFFFFFF,$00000123,6
            move.w  #$7FFF,FMWTD+2(a4)
            EXPECT     FMWTA(a4),$FFFFFFFF,$00000124,7
            move.b  #$11,FMWTD+3(a4)            ; the low byte alone: no step
            EXPECT     FMWTA(a4),$FFFFFFFF,$00000124,8
            move.b  #$22,FMWTD+2(a4)            ; the high byte: stores $2211, steps
            EXPECT     FMWTA(a4),$FFFFFFFF,$00000125,9
            move.w  #$FFFF,FMWTA+2(a4)
            EXPECT     FMWTA(a4),$FFFFFFFF,$00000FFF,10

            ; Listing 1: a single note
            move.w  #$0020,FM_MVOL(a4)                  ; master volume 32
            move.l  #$58BF0002,FM_NOTE(a4)              ; note 0: 440 Hz (FREQ_LO, FREQ_HI)
            move.l  #$9A8D0000,FM_ENV(a4)               ; envelope 0: ADSR; ENOTE note 0
            move.w  #$0208,FM_GEN(a4)                   ; generator 0: GA sine, MULT 1, RESTART
            move.w  #$00FF,FM_GEN+4(a4)                 ; GC: level 255
            move.w  #$0200,FM_GEN+6(a4)                 ; GD: note 0, envelope 0, channel 0
            move.l  #$00004040,FM_CHAN(a4)              ; channel 0: CCTRL 0; VOL left 64, right 64
            move.w  #1,FMGATE+2(a4)                     ; note 0's key down
            EXPECT     FM_GEN+4(a4),$FFFFFFFF,$00FF0200,11

            move.w  #4000,d0                            ; about 2 ms
.wait:      nop
            dbra    d0,.wait

            move.w  #0,FMGATE+2(a4)
            lea     s_pass(pc),a0
            bsr     puts
hang:       bra.s   hang

failed:       move.l  d0,d6
            lea     s_fail(pc),a0
            bsr     puts
            move.b  d6,d2
            lsr.b   #4,d2
            bsr     hexd
            move.b  d6,d2
            bsr     hexd
            lea     s_nl(pc),a0
            bsr     puts
            bra.s   hang

hexd:       and.w   #15,d2
            move.b  hexs(pc,d2.w),d4
            bra.s   putc

puts:       move.b  (a0)+,d4
            beq.s   .done
            bsr.s   putc
            bra.s   puts
.done:      rts

putc:       move.w  SERSTAT+2(a5),d1
            and.w   #SERSTAT_TXSPACE_M,d1
            beq.s   putc
            move.b  d4,SERDATA+3(a5)
            rts

hexs:       dc.b    "0123456789ABCDEF"
s_pass:     dc.b    "PASS",13,10,0
s_fail:     dc.b    "FAIL ",0
s_nl:       dc.b    13,10,0
            even
