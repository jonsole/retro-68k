# Spec 18: FM synthesiser

Status: **draft for review**

retro68k has an FM synthesiser beside its four sample channels (spec 6): 16 notes, 32 envelopes, 32 tone generators, 8 channels with distortion, a filter and left/right volume, and one amp with tone filters and an echo. Software joins the parts into instruments. The synthesiser is retro-hw's `fm_synth`; this spec says how retro68k builds it in. **What the parts do, and every register's bits, are in retro-hw's programmer's guide, `docs/guide/fm_synth.md`**, which this spec does not repeat.

> **Shared with retro-z80**, which builds the same core at the same offsets (its spec 20). Its keys and wavetable registers are 16 bits wide in an 8-bit register page; here they are the low halves of 32-bit registers (section 3.2).

## 1. Summary

| Item | Value |
|------|-------|
| Core | retro-hw `fm_synth`, with read-back (RDBACK 1), 16 wavetables of 256 samples (NT 16), and the echo in block RAM (DLEN 14, DLMEM 0: 16,384 samples a side, about a third of a second) |
| Registers | The core's 1,024 16-bit words at `0xE00800`–`0xE00EFF`, two to a 32-bit register; FMGATE, FMWTA and FMWTD at `0xE00F00`–`0xE00F08` |
| Who can write | The CPU (supervisor) and the copper: the whole block is within the copper's reach |
| Sample rate | Fixed: one sample every 2,083 clocks of 100 MHz (48.008 kHz), whatever AUDRATE is |
| Output | Added to the sample channels' mix, and the sum clipped once to 16 bits: to the jack's DACs and to HDMI (spec 6, section 3) |
| Memory | None: the echo is in the core, so the synthesiser takes no memory cycles |
| Builds | The KS3 build (the only board). Simulation builds leave it out, except `make fmtest` |

## 2. Sound

Each sample, the synthesiser works the parts that are on and holds its stereo output until the next. The audio unit adds that output to the sample channels' (each held between its own samples, so the two rates need not match) and clips the sum to 16 bits once:

```
out = clip(channels + fm)
```

The sum goes to the sigma-delta DACs and, every 2,083 clocks, to HDMI. The synthesiser's own volumes (each channel's VOL, MVOL and AMPVOL) set its level in the mix; there is no other FM volume.

A sample's work must fit in its 2,083 clocks. Software makes sure of that by switching on only the parts in use (ENVON, GENON, CHANON): retro-hw's guide, "Switching Parts On and Off", gives each part's cost. With every part on and busy it does not fit; every sample then comes late and the music slows and drops in pitch. **Nothing reports an overrun** (open point F1).

## 3. Registers

### 3.1 The core's words

Word w of the core (the guide's register number, `0x000`–`0x3FF`) is at **`0xE00800 + 2w`**. So each 32-bit register holds two words, the even word in its high half, as the 68000 orders them:

| Address | Holds |
|---------|-------|
| `0xE00800 + 4k` | word 2k (bits 31–16 of the register) |
| `0xE00802 + 4k` | word 2k + 1 (bits 15–0) |

- A `MOVE.W` writes or reads one word. A `MOVE.L` writes or reads two in turn (the 68000 moves the high half first). A `MOVE.B` writes one byte of a word: the even address is its bits 15–8.
- The copper's MOVE writes one word (spec 10).
- Every word reads back as written. The core uses no word from `0x380` up; `0xE00F00`–`0xE00FFF` holds the registers of section 3.2 instead, and the words between `0x305` and `0x37F` are kept but not used.
- `fpga/regmap.def` names the parts' first words as offsets in the custom block (`FM_NOTE`, `FM_ENV`, `FM_GEN`, `FM_CHAN`, `FM_MVOL` and so on, with `_SPAN` for the bytes from one part to the next).

| Guide | retro68k offset |
|-------|-----------------|
| `NOTE(n)` | `FM_NOTE + n × 4` |
| `ENV(e)` | `FM_ENV + e × 4` |
| `GEN(i)` | `FM_GEN + i × 16` |
| `CHAN(c)` | `FM_CHAN + c × 16` |
| `BQ(k)` | `FM_BQ + k × 20` |
| A register r words into a part | its first word's offset + 2r |

`DLBASE_LO` and `DLBASE_HI` do nothing here: the echo is in the core.

### 3.2 Keys and wavetables

| Offset | Name | Access | Bits | Meaning |
|--------|------|--------|------|---------|
| `0xF00` | FMGATE | RW | KEYS (15–0) | Bit n: note n's key is down. 0 after reset |
| `0xF04` | FMWTA | RW | SAMPLE (7–0), TABLE (11–8) | The wavetable sample the next FMWTD write stores. 0 after reset |
| `0xF08` | FMWTD | W | VALUE (15–0) | A sample, signed. A write that includes bits 15–8 stores it at FMWTA and adds 1 to FMWTA (from `0xFFF` it wraps to 0). A write of bits 7–0 alone keeps them for the next |

- A `MOVE.W` to `FMWTD+2` stores one sample; a run of them fills a table. A `MOVE.B` to `FMWTD+3` then `FMWTD+2` does the same a byte at a time.
- The wavetables cannot be read back.
- The high halves of these registers read as 0 and ignore writes.

## 4. Reset

A reset of the devices (spec 7, section 2.4) clears FMGATE and FMWTA and resets the core: its envelopes stop, its output is silent and its filters are cleared. **The core's words, the wavetables and the echo's delay are kept.** So an echo with FBAMT set carries on through a reset: software that starts after one should clear FBAMT first, or the old sound comes back (the guide, "Reset"). After power-on every word is 0 except ENVON, GENON and CHANON, which have every part on.

## 5. Size

| Item | Size |
|------|------|
| `fm_synth` alone (retro-hw, xc7a35t-2, DLMEM 1) | 1,942 LUTs, 1,083 flip-flops, 3 DSP blocks, 7 RAMB36 and 10 RAMB18 |
| In retro68k (DLMEM 0, the echo in the core; Vivado 2026.1, 26 December 2026) | 1,919 LUTs, 997 flip-flops, 3 DSP blocks, 30 block RAM tiles. The whole KS3 build: 17,325 LUTs (83.3%), 41.5 of 50 block RAM tiles, worst setup slack +0.212 ns |

## 6. Open points

| # | Item |
|---|------|
| F1 | Whether to report a sample that overran its clocks (a sticky bit), if software ever turns on more than fits |
| F2 | Whether the echo should move to Chip RAM (DLMEM 1, a scheduler requester) to free its 16 block RAMs |

## 7. Tests

- **Simulation** (`make fmtest`): the machine built with the synthesiser; a test ROM writes and reads words through both halves of a register and by bytes, checks FMGATE, FMWTA and its step on FMWTD writes (by word and by byte), and a word set at power-on; then plays the guide's single note. The testbench checks that every HDMI sample is the synthesiser's (no channel plays) and that the note is heard.
- **The core** is tested in retro-hw, sample for sample against its Python model.
- **Board:** a tune through HDMI and the jack.
