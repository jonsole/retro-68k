; SD card read test ROM (spec 15) for the board: built in place of the
; boot ROM, not run in simulation. It only reads: the card's start-up, then
; block 0, checked for the boot signature $55,$AA at bytes 510 and 511 (an
; MBR or a FAT boot sector has it). It tries the card on SDCON.CS0, and if
; that gives no answer to CMD0, on CS1 (the KS3's internal slot).
;
; The background colour says how far it got:
;
;   grey     running
;   green    CS0: block 0 read, and it ends in $55,$AA
;   blue     CS0: block 0 read, but no signature (the card is not formatted?)
;   cyan     CS1: block 0 read, and it ends in $55,$AA
;   violet   CS1: block 0 read, but no signature
;   red      CMD0: no answer on either select line
;   orange   CMD8: not a version 2 card
;   magenta  ACMD41: the card never became ready
;   yellow   reading block 0: no answer or no data
;
; The same goes to the serial link as text, with the first 16 bytes of the
; block and the card's OCR.

            include "hw.inc"

BUF         equ     $090000             ; a block
SLOW        equ     SDCON_EN_M|(125<<SDCON_CLKDIV_B)        ; 400 kHz
FAST        equ     SDCON_EN_M|(2<<SDCON_CLKDIV_B)          ; 25 MHz
GREY        equ     $606060
GREEN       equ     $00A000
BLUE        equ     $0030C0
RED         equ     $C00000
ORANGE      equ     $E07000
MAGENTA     equ     $C000C0
YELLOW      equ     $C0C000
CYAN        equ     $00A0A0
VIOLET      equ     $6000C0

            org ROM
            dc.l    $010000             ; stack
            dc.l    start
            dcb.l   254,hang

start:      move.w  #$2700,sr
            lea     SYSTEM,a5
            lea     CUSTOM,a4
            move.l  #VIDCON_EN_M|VIDCON_BLANKALL_M,VIDCON(a4)     ; the background colour only
            move.l  #GREY,BGCOLOR(a4)
            move.l  #SERCON_EN_M|SERCON_TXDROP_M,SERCON(a5)
            lea     s_hello(pc),a0
            bsr     puts

            move.l  #SDCON_CS0_M,a2                     ; the select line tried
try:        move.l  #SLOW,SDCON(a5)
            moveq   #10-1,d4                            ; 80 clocks, deselected
.clk:       moveq   #-1,d0
            bsr     spi
            dbra    d4,.clk
            move.l  a2,d0
            or.l    #SLOW,d0
            move.l  d0,SDCON(a5)

            move.l  #RED,d7
            lea     s_cmd0(pc),a0
            moveq   #0,d1                               ; CMD0: idle
            moveq   #0,d2
            move.b  #$95,d3
            bsr     cmd
            cmp.b   #$01,d0
            beq.s   .cmd8
            cmp.l   #SDCON_CS1_M,a2
            beq     failed
            move.l  #SDCON_CS1_M,a2                     ; no answer on CS0: try CS1
            bra     try
.cmd8:      lea     s_cs0(pc),a0
            cmp.l   #SDCON_CS1_M,a2
            bne.s   .say
            lea     s_cs1(pc),a0
.say:       bsr     puts

            move.l  #ORANGE,d7
            lea     s_cmd8(pc),a0
            moveq   #8,d1                               ; CMD8: voltage check
            move.l  #$1AA,d2
            move.b  #$87,d3
            bsr     cmd
            cmp.b   #$01,d0
            bne     failed
            bsr     get4
            cmp.l   #$000001AA,d0
            bne     failed

            move.l  #MAGENTA,d7
            lea     s_acmd41(pc),a0
            move.w  #5000,d4                            ; well over a second
.acmd:      moveq   #55,d1                              ; CMD55, ACMD41 until ready
            moveq   #0,d2
            moveq   #-1,d3
            bsr     cmd
            moveq   #41,d1
            move.l  #$40000000,d2
            moveq   #-1,d3
            bsr     cmd
            tst.b   d0
            beq.s   .ready
            subq.w  #1,d4
            bne.s   .acmd
            bra     failed
.ready:
            moveq   #58,d1                              ; CMD58: the OCR, for the report
            moveq   #0,d2
            moveq   #-1,d3
            bsr     cmd
            bsr     get4
            move.l  d0,d6
            lea     s_ocr(pc),a0
            bsr     puts
            move.l  d6,d0
            moveq   #8-1,d2
            bsr     hexn
            bsr     crlf
            move.l  a2,d0
            or.l    #FAST,d0
            move.l  d0,SDCON(a5)

            ; block 0 into BUF (address 0 on standard and high capacity cards alike)
            move.l  #YELLOW,d7
            lea     s_rd(pc),a0
            moveq   #17,d1
            moveq   #0,d2
            moveq   #-1,d3
            bsr     cmd
            tst.b   d0
            bne     failed
            bsr     token
            lea     BUF,a1
            move.w  #512-1,d2
.rd:        moveq   #-1,d0
            bsr     spi
            move.b  d0,(a1)+
            dbra    d2,.rd
            moveq   #-1,d0                              ; the CRC bytes
            bsr     spi
            moveq   #-1,d0
            bsr     spi
            move.l  #SLOW,SDCON(a5)                     ; deselected

            lea     s_bytes(pc),a0                      ; the first 16 bytes
            bsr     puts
            lea     BUF,a1
            moveq   #16-1,d3
.dump:      move.b  (a1)+,d0
            moveq   #2-1,d2
            bsr     hexn
            moveq   #' ',d0
            bsr     putc
            dbra    d3,.dump
            bsr     crlf

            lea     BUF+510,a1
            cmp.b   #$55,(a1)+
            bne.s   .nosig
            cmp.b   #$AA,(a1)
            bne.s   .nosig
            move.l  #GREEN,d0
            cmp.l   #SDCON_CS1_M,a2
            bne.s   .ok
            move.l  #CYAN,d0
.ok:        move.l  d0,BGCOLOR(a4)
            lea     s_pass(pc),a0
            bsr     puts
            bra.s   hang
.nosig:     move.l  #BLUE,d0
            cmp.l   #SDCON_CS1_M,a2
            bne.s   .nos
            move.l  #VIOLET,d0
.nos:       move.l  d0,BGCOLOR(a4)
            lea     s_nosig(pc),a0
            bsr     puts
hang:       bra.s   hang

; a0 = the message, d7 = the colour
failed:     move.l  d7,BGCOLOR(a4)
            move.l  #SLOW,SDCON(a5)                     ; deselected
            bsr     puts
            bra.s   hang

; ---------------------------------------------------------------- SD helpers
; spi: send d0.b, return the byte received in d0
spi:        and.l   #$FF,d0
            move.l  d0,SDDATA(a5)
.w:         move.l  SDDATA(a5),d0
            btst    #SDDATA_BUSY_B,d0
            bne.s   .w
            and.l   #$FF,d0
            rts
; cmd: command d1 with argument d2 and CRC byte d3; d0 = R1 ($FF: no answer)
cmd:        moveq   #-1,d0                              ; a byte between commands
            bsr     spi
            move.l  d1,d0
            or.b    #$40,d0
            bsr     spi
            moveq   #4-1,d5
.arg:       rol.l   #8,d2
            move.l  d2,d0
            bsr     spi
            dbra    d5,.arg
            move.l  d3,d0
            bsr     spi
            moveq   #10,d5
.r1:        moveq   #-1,d0
            bsr     spi
            btst    #7,d0
            beq.s   .got
            subq.l  #1,d5
            bne.s   .r1
.got:       rts
; get4: the 4 bytes after an R3 or R7, in d0
get4:       moveq   #0,d6
            moveq   #4-1,d5
.g:         moveq   #-1,d0
            bsr     spi
            lsl.l   #8,d6
            or.b    d0,d6
            dbra    d5,.g
            move.l  d6,d0
            rts
; token: wait for a data block's start token 0xFE (fail on an error token)
token:      move.l  #100000,d5                          ; up to a few hundred ms
.t:         moveq   #-1,d0
            bsr     spi
            cmp.b   #$FE,d0
            beq.s   .ok
            cmp.b   #$FF,d0
            bne     failed
            subq.l  #1,d5
            bne.s   .t
            bra     failed
.ok:        rts

; ---------------------------------------------------------------- serial text
puts:       move.b  (a0)+,d0
            beq.s   .done
            bsr.s   putc
            bra.s   puts
.done:      rts
putc:       move.w  SERSTAT+2(a5),d1
            and.w   #SERSTAT_TXSPACE_M,d1
            beq.s   putc
            move.b  d0,SERDATA+3(a5)
            rts
crlf:       moveq   #13,d0
            bsr.s   putc
            moveq   #10,d0
            bra.s   putc
; hexn: d0 in hex, d2 + 1 digits (low digits of d0)
hexn:       move.l  d0,d4
            moveq   #7,d5
            sub.l   d2,d5
            lsl.l   #2,d5
            lsl.l   d5,d4               ; the top digit wanted into bits 31-28
.h:         rol.l   #4,d4
            move.l  d4,d0
            and.l   #$F,d0
            move.b  hexd(pc,d0.l),d0
            bsr.s   putc
            dbra    d2,.h
            rts
hexd:       dc.b    "0123456789ABCDEF"

s_hello:    dc.b    13,10,"SD card read test",13,10,0
s_ocr:      dc.b    "OCR ",0
s_bytes:    dc.b    "block 0: ",0
s_pass:     dc.b    "block 0 ends in 55 AA: PASS",13,10,0
s_nosig:    dc.b    "block 0 has no 55 AA signature",13,10,0
s_cmd0:     dc.b    "FAIL: CMD0 on CS0 and CS1 (no card?)",13,10,0
s_cs0:      dc.b    "card on CS0",13,10,0
s_cs1:      dc.b    "card on CS1",13,10,0
s_cmd8:     dc.b    "FAIL: CMD8",13,10,0
s_acmd41:   dc.b    "FAIL: ACMD41",13,10,0
s_rd:       dc.b    "FAIL: reading block 0",13,10,0
            even
