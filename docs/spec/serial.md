# Spec 14: USB serial

Status: **draft for review**

The USB serial link connects the computer to a PC through a small FT232H USB module plugged onto the KS3's accelerator port, or over Wi-Fi through the Next's Raspberry Pi Zero in the same place (section 2.1). It carries the console (text in and out), program and file uploads, and debug commands. On the PC it appears as an ordinary serial port, so any terminal program works.

## 1. Summary

| Item | Value |
|------|-------|
| Hardware | An **FT232H USB module** (e.g. FTDI UM232H-B or an FT232H breakout board) on the KS3's accelerator port (`accel_io`, 3.3 V), wired to the FPGA as an 8-bit parallel FIFO. The module is powered from its own USB cable. Or the Next's **Raspberry Pi Zero** on the same pins, reached over Wi-Fi: every build picks one or the other from PI# (section 2.1) |
| On the PC | A normal serial port (e.g. `/dev/ttyUSB1` or `COM5`). The baud rate setting is ignored |
| Speed | Several MB/s each way (the FT232H's asynchronous FIFO mode allows up to about 8 MB/s; the PC side usually sets the real limit) |
| Flow control | Automatic in hardware, both ways: no data is ever lost and no XON/XOFF or RTS/CTS is needed |
| Buffers | 2 KB receive and 2 KB transmit FIFOs in the FPGA, plus the FT232H's own 1 KB each way |
| CPU access | A data register for bytes, status with counts, interrupts on thresholds and a timeout |
| Low delay | The FPGA tells the FT232H to send at once when the transmit FIFO empties, so console text appears without the usual 16 ms USB delay |
| Control commands | A 3-byte command from the PC (`C0 c ~c`, with the PC's other bytes SLIP-escaped) triggers NMI (break into the debugger), reset, or reset into the upload loader, even when the 68000 has hung |

## 2. How the FIFO link works

The FT232H runs in **asynchronous 245 FIFO mode**. Its EEPROM must be set for this once, with FTDI's free FT_Prog tool (open point U1). The module plugs onto the accelerator port (the Raspberry Pi header, 28 GPIO pins at 3.3 V); which `accel_io` pins carry which signal is still to be decided (open point U6). It uses 13 signals plus ground:

| Signal | Direction | Meaning |
|--------|-----------|---------|
| D7–D0 | Both | Data byte |
| RXF# | FTDI → FPGA | Low: the FT232H has a byte from the PC waiting |
| RD# | FPGA → FTDI | Pulse low to read that byte |
| TXE# | FTDI → FPGA | Low: the FT232H has room for a byte to the PC |
| WR# | FPGA → FTDI | Pulse high-to-low to write a byte |
| SIWU# | FPGA → FTDI | "Send immediate": send what it holds to the PC now |

**Flow control comes for free:**

- **PC to computer:** the FPGA only reads from the FT232H while its receive FIFO has room. When the FIFO is full, the FT232H's buffer fills, and USB then holds the PC back. Nothing is dropped, however fast the PC sends or however slowly software reads.
- **Computer to PC:** the FPGA only writes when TXE# says there is room. If the PC isn't reading, the FT232H's buffer and then the transmit FIFO fill up (section 4.3).

**Low delay:** the FT232H normally waits up to 16 ms (its latency timer) before sending a small amount of data. When the FPGA's transmit FIFO becomes empty after sending, it pulses SIWU#, so short console messages reach the PC straight away.

**Later, faster:** the FT232H also has a **synchronous 245 FIFO mode**, up to about 40 MB/s. It needs two more signals, the module's 60 MHz clock output (CLKOUT) and OE#. The accelerator port has pins to spare, so this can be added later without new hardware (open point U5).

**Without the module:** the KS3's ESP8266 WiFi module is wired to the FPGA by a UART. It could carry a slow console (a few hundred KB/s at most) if no FT232H is fitted. Not planned for version 1.

### 2.1 The Pi link: a second front end

> **Shared with retro-z80**, through retro-hw's `link_port` (its `docs/spec/link_port.md`, from retro-spectrum's Pi link, which has run on a KS3 over Wi-Fi).

The Next's **Raspberry Pi Zero** can sit in the accelerator socket instead of the FT232H, on the same pins. The Pi joins the user's Wi-Fi and relays a TCP connection to the FPGA. The PC then reaches the computer over the network, with the case closed: console, uploads, the debug monitor.

| Item | Value |
|------|-------|
| Choice | Automatic, in every build: `link_port` reads PI# (`accel_io[13]`, held low by a Pi, pulled up otherwise) and, once it has been steady for 2^18 clocks (2.6 ms), puts the FT232H's interface or the Pi's on the pins. Everything behind is the same: the 2 KB FIFOs, the escapes and control commands (section 3), the registers |
| After power-on | Neither front end works for those 2.6 ms; the pins are at an idle FT232H's levels. A change of pick later empties both FIFOs |
| Wiring | The FT232H's pins: D7–D0 on `accel_io[7:0]`; from the Pi DIR (`[8]`, 1: the Pi writes) and REQ (`[9]`); to the Pi ACK (`[10]`), HAVE (`[11]`, a byte waits for the Pi) and ROOM (`[12]`, a byte from the Pi can be taken) |
| Handshake | Four-phase, led by the Pi, a byte at a time each way: the data is on the pins 4 clocks (40 ns) before ACK rises, and HAVE and ROOM are steady 4 clocks before ACK falls. About 2 MB/s at most; the Pi and its network are slower |
| Power | From the accelerator port's 5 V pins (open point U9) |
| On the PC | `rlink.py` and the bridge connect with `tcp:HOST:PORT` instead of a serial port. The Pi passes bytes through unchanged; the PC escapes as usual |
| Rescue pin | Pi GPIO 4 (`accel_io[4]`), held low by the Pi, restarts the FPGA from the flash even when the link has stopped working (spec 7, section 7.3) |
| Resets | The link, `link_port` included, is reset only at power-on, so the pick survives every other reset (section 4) |

## 3. Control commands from the PC

The link has no separate "break" signal in FIFO mode, so the PC sends commands in the data stream. While recognition is on (CTLEN or CTLLOCK set), the bytes from the PC are SLIP-style. Two byte values are kept for the link:

| Bytes from the PC | Reach the FIFO as | Meaning |
|-------------------|-------------------|---------|
| `C0 c ~c` | Nothing | A control command (table below) |
| `DB DC` | `C0` | An escaped data byte |
| `DB DD` | `DB` | An escaped data byte |
| `DB` then any other byte | That byte | Not sent by the PC tools; passed on |
| Any other byte | Itself, at once | Data |

| c | ~c | Command | Effect |
|---|----|---------|--------|
| `0x01` | `0xFE` | BREAK | NMI (spec 13, NMISTAT.USB), to enter a debug monitor. Only while CTLEN is set |
| `0x02` | `0xFD` | RESET | Reset the computer (RESETWHY.USB) |
| `0x03` | `0xFC` | UPLOAD | Reset the computer with RESETWHY.UPLOAD set, so the boot ROM's loader waits for a program over the link (the shared spec "Monitor and upload protocol", [`monitor.md`](monitor.md), section 6). This is the only way into UPLOAD: a long press of the reset button is a plain reset |

- The commands and escapes are handled in hardware, so commands work even when the 68000 has crashed or runs with interrupts off.
- The command's 3 bytes and the escape bytes are removed from the stream; software sees only the data, in order.
- **No data byte waits for the next one.** Only a `DB` or a command's bytes are held, and the PC always sends what completes them at once: a `C0` with nothing after it would wait, but the PC tools never send one. (An earlier 16-byte sequence, `00 FF "R68K-CTL" FF 00 A5 5A c ~c`, held back any bytes that might start it, so a message ending in `0x00`, such as a frame whose CRC ends in `0x00`, was seen only when the next byte came. The retro-z80 session found it on its board; this design is shared with it.)
- The decoder's state (in an escape, in a command) is cleared at power-on only, like the FT232H interface, so the link survives other resets. A reset cannot come in the middle of a command: the command itself causes it.
- **Terminals:** a plain terminal program sends its bytes unescaped. That is fine for ASCII. In UTF-8, `C0` never appears, but `DB` is a lead byte (U+06C0–U+06FF), so such a character would be decoded wrongly. For binary or non-ASCII text use `rlink.py term`, which escapes.
- A broken command (a wrong inverse, or a code other than 1–3) is dropped. A `C0` always starts a command again, even inside another one.
- The PC tools escape every byte they send except the commands. Random data grows by about 0.8 %.
- With CTLEN and CTLLOCK both clear, every byte goes to the FIFO as it is, `C0` and `DB` too: a program can then run its own protocol on the link, and the PC must not escape.
- **SERCON.CTLEN** turns recognition off (it is on after reset, so a hung machine can always be reached). With **SERCON.CTLLOCK** set, RESET and UPLOAD still work when CTLEN is off. Once set, CTLLOCK cannot be cleared by software; a reset clears it.

The PC tool `tools/rlink.py`, shared with retro-z80, sends the commands and uploads programs with the upload protocol of [`monitor.md`](monitor.md) (sections 6 and 8).

## 4. Using the link from the CPU

### 4.1 Reading and writing bytes

- **Receive:** reading the low byte of SERDATA takes the next byte from the receive FIFO. SERSTAT.RXCOUNT says how many are waiting. Reading when the FIFO is empty returns SERDATA.EMPTY set and no byte.
- **Send:** writing the low byte of SERDATA puts a byte in the transmit FIFO. SERSTAT.TXSPACE says how much room there is.
- The CPU never waits on a full or empty FIFO; it checks the counts or uses interrupts.

### 4.2 Interrupts

The link is source SERIAL (15) in the interrupt controller (spec 13). It can interrupt when:

| Flag | When |
|------|------|
| RXREADY | At least RXLEVEL bytes are waiting |
| RXTIMEOUT | At least one byte has waited longer than RXTIME microseconds without reaching RXLEVEL. This catches the end of a message without polling |
| TXREADY | At least TXLEVEL bytes of room are free |
| TXOVF | A byte was written while the transmit FIFO was full, and was lost |

A typical console driver sets RXLEVEL = 1 (interrupt on every key) or a larger level plus a short timeout for bulk data.

### 4.3 When nothing is reading on the PC

If no program on the PC has the port open, sent data piles up: first in the FT232H, then in the transmit FIFO. Software can treat a full FIFO as "nobody listening". With **SERCON.TXDROP** set, the oldest bytes are dropped to make room instead, so debug output never holds a program up. Dropped bytes are counted in SERDROP.

### 4.4 Bulk transfers

The CPU moves every byte through SERDATA. (Version 1's DMA engine could copy between this link and Chip RAM, as its port 1; that went with the engine's port jobs, spec 11. A FIFO mover may come back: spec 11, open point D4.)

## 5. Registers

In the system area at `0xF00000`. Spec 3 sets the final addresses. All registers are 32-bit and follow the 16-bit-halves rule (spec 3, section 2).

| Offset | Name | Bits | Description |
|--------|------|------|-------------|
| `0x200` | SERCON | EN (0), CTLEN (1), CTLLOCK (2), TXDROP (3) | Link on; recognise control commands (on after reset); keep RESET and UPLOAD working when CTLEN is off; drop old data instead of filling up |
| `0x204` | SERSTAT | RXCOUNT 27–16, TXSPACE 11–0 | Bytes waiting; room to send (0–2048) |
| `0x208` | SERDATA | Read: EMPTY (8), byte 7–0. Write: byte 7–0 | Reading the low half takes one byte (a MOVE.L, high half then low, takes one; the high half alone takes nothing); writing the low byte sends one byte |
| `0x20C` | SERLEVEL | RXLEVEL 27–16, TXLEVEL 11–0 | Interrupt thresholds |
| `0x210` | SERTIME | 15–0 | RXTIMEOUT time, in microseconds |
| `0x214` | SERIRQ | RXREADY (0), RXTIMEOUT (1), TXREADY (2), TXOVF (3) | Flags. RXREADY and TXREADY follow the FIFO levels; RXTIMEOUT and TXOVF are sticky, write 1 to clear |
| `0x218` | SERIRQEN | Same layout as SERIRQ | Interrupt enables |
| `0x21C` | SERDROP | 15–0 | Read: bytes dropped by TXDROP since last read (reading the low half clears it) |

## 6. FPGA resources

| Item | Resource |
|------|----------|
| Receive and transmit FIFOs, 2 KB each | 2 block RAMs (in the design plan's budget) |
| FIFO interface, control-sequence matcher, timers, registers | Estimate 250–400 LUTs |
| Pins | 13 on the accelerator port (15 with synchronous mode later) |

## 7. Open points

| # | Item |
|---|------|
| U1 | Set the FT232H module's EEPROM to 245 FIFO mode with FT_Prog (once, before first use) |
| U2 | Measure real throughput with Linux and Windows drivers |
| U3 | Settled: the upload protocol is in the shared spec `monitor.md`, and the control commands and escapes (section 3) are agreed with retro-z80 |
| U4 | Should the link offer several logical channels (e.g. console and debugger at once)? For now software can share the one stream |
| U5 | Synchronous 245 FIFO mode (up to about 40 MB/s): needs the FT232H's 60 MHz CLKOUT and OE# on two more accelerator-port pins |
| U7 | Closed: no UART. The Pi uses the FT232H's 8-bit pins with retro-spectrum's handshake (section 2.1) |
| U8 | Settled: `accel_io[n]` is Pi GPIO n; the Pi link on 0–13 (PI# on 13) and the rescue pin on 4, agreed with retro-z80 |
| U9 | Whether the accelerator port's 5 V is enough for the Pi with its Wi-Fi busy (the Next powers its own Pi from it) |
| U6 | Which `accel_io` pins carry the 13 signals, and which FT232H module to recommend (pin order, how it plugs onto the Pi header). Provisional in the KS3 build: `accel_io[7:0]` D7–D0, `[8]` RXF#, `[9]` TXE#, `[10]` RD#, `[11]` WR#, `[12]` SIWU# |

## 8. Tests

- **Loopback:** a PC test sends megabytes of random data; the computer echoes it back; check it arrives complete and in order, with software reading slowly and quickly.
- **Flow control:** stop reading on the computer for seconds while the PC sends; nothing is lost.
- **No listener:** with the PC port closed, sends fill up; with TXDROP, old bytes drop and are counted.
- **Control commands and escapes** (`make serial`, and the `+serial` boot test): a frame ending in `0x00` reaches the FIFO at once; `DB DC` and `DB DD` give `C0` and `DB`; BREAK gives one NMI; RESET and UPLOAD reset with the right RESETWHY; none of a command's bytes reach the FIFO; broken commands are dropped; CTLLOCK alone keeps RESET and UPLOAD; with CTLEN and CTLLOCK clear every byte goes on raw.
- **Interrupts:** RXREADY, RXTIMEOUT, TXREADY and TXOVF at their thresholds.
- **Latency:** a single byte sent by the computer reaches the PC in well under 16 ms.
- **Pi link:** retro-hw's `test/link_port` (a Pi model with random waits, both ways, against the FIFOs; the FT232H path identical to `ft232h_if`). Here, the machine's tests with PI# high (the FT232H picked). On the board, the console and an upload through the Pi relay over Wi-Fi.
