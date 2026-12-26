# The FM Synthesiser

This chapter shows how to drive retro68k's FM synthesiser from 68000 code. The synthesiser itself (its notes, envelopes, generators, channels and amp, and what every register does) is described in retro-hw's **FM Synthesiser Hardware** guide, `fpga/retro-hw/docs/guide/fm_synth.md`. Its listings are in C and write 16-bit words through three functions the machine provides. This chapter covers:

- where the synthesiser's registers are, and how a 16-bit register sits in retro68k's 32-bit ones,
- the three functions the guide uses, in 68000 code,
- the guide's first listing, a single note, in 68000 code,
- what a reset does and does not clear.

Read "Working with the Hardware Registers" in the Introduction and System Control Hardware chapter first.

## The Registers

The synthesiser has 1,024 registers of 16 bits, numbered `0x000` to `0x3FF` in the guide. retro68k puts register r at **`0xE00800 + 2r`**. Two of them share each of retro68k's 32-bit registers, the even one in the high half:

```
  0xE00800            0xE00802            0xE00804            0xE00806
 +-------------------+-------------------+-------------------+-------------------+
 | register 0x000    | register 0x001    | register 0x002    | register 0x003    |
 | (note 0 FREQ_LO)  | (note 0 FREQ_HI)  | (note 1 FREQ_LO)  | (note 1 FREQ_HI)  |
 +-------------------+-------------------+-------------------+-------------------+
  bits 31-16           bits 15-0           bits 31-16          bits 15-0

          Figure 1: The Synthesiser's Registers in the Custom Block
```

So a `MOVE.W` writes one of the guide's registers, and a `MOVE.L` writes two neighbours at once: a note's frequency, an envelope's ADSR and ENOTE, or two of a generator's or channel's registers. Every register reads back as written.

`hw.inc` and `hw.h` give the first register of each kind of part as an offset from `CUSTOM`:

| The guide's | retro68k | Bytes to the next part |
|-------------|----------|------------------------|
| `NOTE(n)` | `FM_NOTE` | `FM_NOTE_SPAN` (4) |
| `ENV(e)` | `FM_ENV` | `FM_ENV_SPAN` (4) |
| `GEN(i)` | `FM_GEN` | `FM_GEN_SPAN` (16) |
| `CHAN(c)` | `FM_CHAN` | `FM_CHAN_SPAN` (16) |
| `BQ(k)` | `FM_BQ` | `FM_BQ_SPAN` (20) |
| `MVOL`, `MDIST`, `MCTRL`, `AMPVOL`, `FBAMT`, `FBDLY`, `FBSRC` | `FM_MVOL` and so on | |
| `ENVON_LO`, `GENON_LO`, `CHANON` | `FM_ENVON`, `FM_GENON`, `FM_CHANON` | |

A register r places into a part (the guide's `GA` is 0, `GB` 1, `GC` 2 and so on) is 2r bytes on. So generator 3's `GC` is at `FM_GEN + 3*FM_GEN_SPAN + 4`.

The keys and the wavetables have three registers of their own, in the low halves:

| Register | Use |
|----------|-----|
| FMGATE | The 16 keys: bit n is note n's key. Write it with `MOVE.W` to `FMGATE+2` |
| FMWTA | The wavetable sample to write next: table × 256 + sample |
| FMWTD | A `MOVE.W` to `FMWTD+2` stores a sample at FMWTA and moves FMWTA on by one |

The copper can write all of them, so a copper list can change a sound, or press a key, at a beam position.

## The Guide's Three Functions

```
; fm_write: d0.w = the guide's register number, d1.w = its value
fm_write:   lea     CUSTOM+FM_NOTE,a0      ; register 0
            add.w   d0,d0
            move.w  d1,(a0,d0.w)
            rts

; fm_keys: d0.w = the 16 keys
fm_keys:    move.w  d0,CUSTOM+FMGATE+2
            rts

; fm_table: fill wavetable d0.w (0-15) with the 256 words at a1
fm_table:   lea     CUSTOM,a0
            lsl.w   #8,d0
            move.w  d0,FMWTA+2(a0)         ; table x 256 + sample 0
            move.w  #255,d1
.next:      move.w  (a1)+,FMWTD+2(a0)      ; each store moves FMWTA on
            dbra    d1,.next
            rts
```

The guide's `fm_wave(index, value)` is the same as a `MOVE.W` to `FMWTA+2` followed by one to `FMWTD+2`; `fm_table` sets FMWTA once and lets it step.

## A Single Note

The guide's Listing 1, in 68000 code. The `MOVE.L`s write two registers at once:

```
            lea     CUSTOM,a4
            move.w  #$0020,FM_MVOL(a4)              ; master volume 32
            move.l  #$58BF0002,FM_NOTE(a4)          ; note 0: FREQ_LO, FREQ_HI = 440 Hz
            move.l  #$9A8D0000,FM_ENV(a4)           ; envelope 0: ADSR; ENOTE note 0
            move.w  #$0208,FM_GEN(a4)               ; generator 0: GA sine, MULT 1, RESTART
            move.l  #$00FF0200,FM_GEN+4(a4)         ; GC level 255; GD note 0, envelope 0, channel 0
            move.l  #$00004040,FM_CHAN(a4)          ; channel 0: CCTRL no effects; VOL left 64, right 64

            move.w  #$0001,FMGATE+2(a4)             ; note 0's key down: the note starts
            ; ... later ...
            move.w  #$0000,FMGATE+2(a4)             ; key up: it dies away
```

## Mixing with the Sample Channels

The synthesiser's output is added to the four sample channels' (the Audio Hardware chapter), and the sum is clipped once, to the jack and to HDMI. Its own volumes (each channel's `VOL`, `MVOL` and `AMPVOL`) set how loud it is against the samples. The synthesiser always runs at 48,008 samples a second, whatever AUDRATE is set to, and it uses no Chip RAM cycles.

Keep within the synthesiser's time for each sample: switch on only the parts in use (the guide's "Switching Parts On and Off"). Nothing tells you if a sample takes too long; the music slows down and drops in pitch.

## Reset

A reset releases every key, sets FMWTA to 0, stops the envelopes and silences the synthesiser. It does **not** clear the synthesiser's registers, the wavetables or the echo. So write `FBAMT` as 0 early in a program that uses the echo, or the sound from before the reset comes back as soon as the amp is on.
