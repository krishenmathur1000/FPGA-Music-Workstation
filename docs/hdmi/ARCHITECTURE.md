# HDMI Graphics Subsystem: Architecture (v0.2, Dec 3: piano screen)

Owner: arhamj3. Integration and hardware: krishen2.
Status key: **REUSED** = ECE385 Lab 7 / RealDigital material. **PROPOSED** = agreed with nobody yet. **VERIFIED** = has a passing Icarus testbench. Nothing here has been through Vivado or the board yet.

> **Change from v0.1:** the project dropped EMG control and now plays piano-like notes from a keyboard. The screen changed from "note + waveform + gates" to a piano layout: active voices with envelope levels, the scope, and an on-screen piano. The checkpoint (Nov 20) version is superseded; the capture/scope/CDC/HDMI path is unchanged.

![Simulated frame](frame_render_sim.png)

*One full frame from `frame_render_tb` (Icarus), C-major chord held: C4, E4, G4.*

## 1. Goals and scope

| Phase | Resolution | Content | Status |
|---|---|---|---|
| Piano screen | 640 × 480 @ ~59.5 Hz (25 MHz pixel clock) | Title/octave/sustain, 4-voice table with envelope stage and level bars, mixed-output scope, keyboard help, 2-octave piano with pressed keys lit | VERIFIED in simulation |
| Later | 1280 × 720 @ 60 Hz (74.25 MHz) | Same layout, more room (e.g. spectrum view for the DSP comparison) | Not started |
| Investigation | 1920 × 1080 | Feasibility only (Section 7) | Not started |

Constraints: no processor rendering and **no full-screen framebuffer**. Every pixel is computed as the screen scans ("racing the beam") from a small waveform buffer and status registers.

## 2. Reused components

| Component | Source | Notes |
|---|---|---|
| `hdmi_tx_0` (RealDigital `hdmi_tx_1.0`) | RealDigital IP, Lab 6/7 | Inputs `pix_clk`, `pix_clkx5`, `pix_clk_locked`, `rst`, RGB, `hsync`, `vsync`, `vde`. TMDS encode + 10:1 OSERDESE2 (DDR). Lab 7 config: 4 bits per colour. |
| `clk_wiz_0` | Vivado Clocking Wizard, Lab 7 config | 100 MHz in; 25 MHz (`clk_out1`) and 125 MHz (`clk_out2`) out; `locked`. |
| `vga_controller` | ECE385 distribution | 640×480, 800 × 525 total, async reset. Copied unchanged. **Quirk (found by `vga_controller_tb`):** vsync low on lines 489–490, not 490–491 as its comment says. Still 2 lines; Lab 7 monitors locked with it. |
| `font_rom` | ECE385 Lab 7 | 8 × 16 glyphs, 128 codes, `addr = {code[6:0], row[3:0]}`, combinational. |
| HDMI pins | Lab 7 `lab7_top.xdc` | `TMDS_33`; clock pair U16 (p) / V17 (n), data pairs from the same file. Copy the lines, don't retype. |

## 3. Screen layout (640 × 480, text cells 8 × 16)

| Area | Pixels / text row | Drawn by |
|---|---|---|
| Title: `PIANO SYNTH`, `OCTAVE n`, `SUSTAIN ON/OFF`, `VOICES n/4` | row 1 | `status_text` |
| Voices table: `#  NOTE  FREQUENCY  STAGE  LEVEL` | rows 3–7 | `status_text` |
| Level bars (one per voice, width = level 0..255 px) | x 288..543, rows 4–7 | `status_text` |
| Scope caption | row 9 | `status_text` |
| Scope (mixed output, 12.8 ms) | y 168..311, centre y 240, ±64 px | `waveform_renderer` |
| Keyboard help (proposed mapping) | row 20 | `status_text` |
| Piano: 15 white + 10 black keys, C\<oct\> .. C\<oct+2\> | y 344..471 (black keys to y 423) | `piano_keys` |
| Key labels (`A S D F G H J K`, `W E T Y U`, `C4 C5 C6`) | rows 25, 27, 28 | `status_text`, coloured by the key underneath |

Compositor priority: text > trace > grid > scope background > level bar > piano > page.

## 4. Block diagram

```mermaid
flowchart LR
    subgraph SYS["100 MHz system domain (clk)"]
        SYN["synth (Krishen)<br/>sample_en, mixed_sample"]
        KB["keyboard + voice manager (Krishen)<br/>keys_down, octave, sustain,<br/>voice note/stage/level"]
        CAP["waveform_capture"]
        STW["status_cdc (send side)"]
    end
    subgraph PIX["Pixel domain (clk_pix 25 MHz)"]
        VGA["vga_controller"]
        RD["waveform_buffer read port"]
        WR["waveform_renderer"]
        TXT["status_text + font_rom"]
        PK["piano_keys"]
        CMP["compositor"]
    end
    SYN --> CAP --> |"dual-clock BRAM<br/>(ping-pong banks)"| RD
    KB --> STW --> |"toggle handshake, 97 bits"| TXT
    STW --> PK
    VGA --> RD --> WR --> CMP
    VGA --> TXT --> CMP
    VGA --> PK --> CMP
    CMP --> HDMI["hdmi_tx_0"]
    CLKW["clk_wiz_0"] --> PIX
    CLKW --> HDMI
```

## 5. Clock domains and CDC

| Domain | Clock | Source |
|---|---|---|
| System / audio | `clk`, 100 MHz | Board N15 |
| Pixel | `clk_pix`, 25 MHz | `clk_wiz_0.clk_out1` |
| Serializer | `clk_pix5`, 125 MHz | `clk_wiz_0.clk_out2`, only inside `hdmi_tx_0` |

**Crossings (complete list):**
1. **Waveform samples:** true dual-clock BRAM; each port on its own clock.
2. **Bank select:** `ready_bank` (system → pixel) and `disp_bank` (pixel → system), each a 1-bit level through `sync_2ff` (`ASYNC_REG`). The pixel side switches `disp_bank` only at the start of vertical blanking; the capture side only writes the bank that is not displayed. Checked by `waveform_capture_tb`.
3. **Status bus (97 bits):** `status_cdc` toggle handshake. The sender snapshots the whole bus, toggles `req`; the receiver synchronizes `req`, then latches the snapshot. All bits on screen come from the same snapshot. Fast-changing fields (envelope levels) are simply sampled once per round trip (a few clocks), which is far faster than the 60 Hz frame.
4. **Reset:** pixel reset asserts on `rst | ~locked`, releases through 2 flip-flops on `clk_pix`.

**Sample timing:** a fresh synth sample is readable on the 2nd clock after `sample_en`, so capture uses `CAPTURE_DELAY = 2` (checked against the old synth RTL). **If the new piano synth has different output timing, this parameter must be re-checked.**

## 6. Modules

### 6.1 `hdmi_display_top` / `display_engine`: VERIFIED (engine; Icarus)
`hdmi_display_top` = `clk_wiz_0` + pixel reset + `display_engine` + `hdmi_tx_0`. `display_engine` holds everything except the IP, so it can be simulated.

```systemverilog
module hdmi_display_top (
    input  logic               clk,            // 100 MHz
    input  logic               rst,            // active-high, sync to clk
    input  logic               sample_en,      // one pulse per audio sample (50 kHz)
    input  logic signed [15:0] mixed_sample,   // what goes to the speaker
    input  logic [24:0]        keys_down,      // bit k = k semitones above C<octave>
    input  logic [2:0]         octave,         // leftmost C on screen, 1..6
    input  logic               sustain,
    input  logic [3:0][6:0]    voice_note,     // note_lut index (0 = A0, 48 = A4, 87 = C8)
    input  logic [3:0][1:0]    voice_stage,    // 0 off, 1 attack, 2 decay, 3 release
    input  logic [3:0][7:0]    voice_level,    // envelope level 0..255 (e.g. gain[15:8])
    output logic               hdmi_tmds_clk_p, hdmi_tmds_clk_n,
    output logic [2:0]         hdmi_tmds_data_p, hdmi_tmds_data_n
);
```
All status inputs are in the `clk` domain and may change at any time. Every pixel-domain layer has `LATENCY = 2`; hsync/vsync/vde are delayed to match.

### 6.2 `waveform_capture` (system domain): VERIFIED
640 samples per capture, starting at a rising zero crossing (fallback after `TIMEOUT = 2048` samples). 640 samples at 50 kHz = 12.8 ms. Writes only the non-displayed bank.

### 6.3 `waveform_buffer`: VERIFIED
2048 × 16 dual-clock RAM (2 banks × 1024, 640 used), one RAMB36, 1-clock read latency.

### 6.4 `waveform_renderer` (pixel domain): VERIFIED
Parameters for the piano screen: `SCOPE_TOP = 168`, `SCOPE_BOT = 311`, `CENTER = 240`, `SHIFT = 9` (`y = 240 − (sample >>> 9)`, ±32768 → ±64 px), `GRID_STEP = 64`. Connected trace: a pixel is lit between the previous and current column's y (+1 px thickness).

### 6.5 `status_text` (pixel domain): VERIFIED
- 80 × 30 cells, character code is a combinational function of (row, col, status), font from `font_rom`. No VRAM.
- Static text from `screen_text_rom.sv`; note names + frequencies from `note_text_rom.sv`. Both are **generated** by `rtl/hdmi/gen_text_roms.py`; edit the script, not the outputs.
- Dynamic fields: octave digit (row 1 col 43), sustain (cols 56–58), voice count (col 70); per voice (rows 4–7): name cols 6–8, frequency cols 13–19, `Hz` 21–22, stage 25–31; idle voices show `---`; row 27 `C<oct>`, `C<oct+1>`, `C<oct+2>`.
- Level bars: track x 288..543, cell rows 3..12, filled for `x − 288 < level`; empty when the voice is idle.
- Notes above 87 are shown as A0, which is what `note_lut` plays for them.

### 6.6 `piano_keys` (pixel domain): VERIFIED (new)
- White key *i* (0..14): x = 5 + 42*i .. +40 (1-px gap), y 344..471. Black keys: 26 px wide, y 344..423, straddling the boundary after C, D, F, G, A.
- White-key index = `(xr * 1561) >> 16` instead of a divide by 42; exact for all 630 columns (checked exhaustively).
- `keys_down[k]` lights the key k semitones above the leftmost C (bit 0 = C, bit 24 = top C).
- Outputs `white_on`, `black_on`, `pressed_on`.

### 6.7 `status_cdc`: VERIFIED end to end (by `frame_render_tb` and the probe pixels)
Generic toggle-handshake bus synchronizer, `#(WIDTH)`; here `WIDTH = 97`.

## 7. Resolution and 1080p feasibility (preliminary, needs a datasheet check)

| Mode | Pixel clock | Serializer (×5, DDR) | Per lane | Assessment |
|---|---|---|---|---|
| 640×480 @ 60 | 25 MHz | 125 MHz | 250 Mb/s | Proven in Lab 7 |
| 1280×720 @ 60 | 74.25 MHz | 371.25 MHz | 742.5 Mb/s | Expected OK |
| 1920×1080 @ 30 | 74.25 MHz | 371.25 MHz | 742.5 Mb/s | Expected OK if the monitor accepts it |
| 1920×1080 @ 60 | 148.5 MHz | 742.5 MHz | 1485 Mb/s | **Expected not feasible** on −1 Spartan-7 (no transceivers; OSERDESE2/BUFIO limits) |

To verify in DS189 before claiming anything: OSERDESE2 max DDR rate and BUFG/BUFIO F_max for `xc7s50csga324-1`. 720p needs a parameterized timing generator (1650 × 750 totals) and a new clock config.

## 8. Resource estimate (preliminary, not Vivado results)

| Resource | Estimate | Basis |
|---|---|---|
| BRAM | 1 RAMB36 (waveform); font/text ROMs as LUT-ROM | 2048 × 16 = 32 Kb |
| LUTs | under ~2,000 | timing + renderers + 97-bit CDC + text muxing |
| DSP | 0–1 | `xr * 1561` in `piano_keys` may map to a DSP48 or LUTs |
| MMCM | 1 | `clk_wiz_0` |

## 9. Verification (Icarus Verilog 13, all PASS on Dec 3)

| TB | Checks | Result |
|---|---|---|
| `vga_controller_tb` | 800 × 525 period, hsync 656–751, vsync 2 lines, 640 × 480 active | PASS |
| `waveform_capture_tb` (+ `waveform_buffer`, `sync_2ff`) | Unrelated 100 / ~25.2 MHz clocks; never writes the displayed bank; no stale samples; 640 contiguous samples; index 0 is a rising zero crossing; DC completes via timeout; readback matches. Mutation-tested | PASS (12 captures, 12 readbacks) |
| `piano_keys_tb` (new) | Every pixel of y 330..479 × x 0..799 against an independent rectangle model, for 9 key patterns (none, all, single keys, chord, random); ~1.08 M pixels. Mutations (wrong reciprocal, black-key edge off by one, wrong black semitone) all fail it | PASS |
| `status_text_tb` | Whole-row strings for title/octave/sustain/voice count, voice rows (C4/E4/G4, C8, A0, out-of-range note, all stages, idle), C labels for octaves 1 and 4, static rows; level-bar widths 1/150/255 and idle; 2-cycle font pipeline bit for bit over rows 1–7 | PASS |
| `frame_render_tb` | Full frame of `display_engine` with a C-major chord → `frame.ppm`: 307,200 active pixels, trace at the expected row in all 640 columns, no trace outside the scope, no bank change mid-frame, 10 probe pixels (pressed/unpressed white and black keys, key gap, bar edges, idle bar) | PASS |

`hdmi_display_top` also elaborates in Icarus with empty stand-ins for the two IP blocks (port names match Lab 7). The IP itself is Vivado-only; monitor lock and image on hardware are untested.

## 10. Integration requests (PROPOSED, need Krishen's agreement)

1. **Signals the display needs from the synth side** (all in the 100 MHz domain): `sample_en`, `mixed_sample`, `keys_down[24:0]`, `octave[2:0]`, `sustain`, and per voice `note[6:0]`, `stage[1:0]`, `level[7:0]`. If the voice manager has a different number of voices or envelope stages, the widths change (easy on this side; tell me first).
2. **Keyboard input:** probably the Lab 6 USB keyboard path. The help line and key labels on screen assume `A`–`K` = white keys, `W E T Y U` = sharps, `Z/X` = octave, `Space` = sustain. These are text only; change them in `gen_text_roms.py` if the mapping differs.
3. **Board top:** instantiate `hdmi_display_top`, add the HDMI ports, and copy the HDMI pin lines from `lab7_top.xdc`.
4. **Vivado project:** add the RealDigital `hdmi_tx_1.0` IP repo, generate `hdmi_tx_0` (4/4/4 bits, MODE = HDMI) and `clk_wiz_0` (100 → 25 + 125 MHz), copying the Lab 7 `.xci` settings.
5. **Sample timing:** confirm the new synth's mixed output is valid 2 clocks after `sample_en`, or tell me the real delay (`CAPTURE_DELAY`).

## 11. Files

**Add to Vivado (design sources):** `rtl/hdmi/*.sv`:
- `hdmi_display_top`, `display_engine`
- `waveform_capture`, `waveform_buffer`, `waveform_renderer`
- `status_cdc`, `status_text`, `screen_text_rom`, `note_text_rom`, `piano_keys`
- `font_rom`, `vga_controller`, `sync_2ff`

Plus the IP `clk_wiz_0` and `hdmi_tx_0`. `gen_text_roms.py` is a generator, not a source.

**Simulation only (do not add to synthesis):** `tb/hdmi/*_tb.sv`, `tb/hdmi/sim_models/font_rom_sim.sv`, `font_rom.mem` (Icarus can't parse Lab 7's packed-array parameter, so this model loads the same bitmaps; Vivado sim can use the real `font_rom.sv`).

**Running the tests (Icarus 13), from `FPGA_Synthesizer/`:**
```bash
M=$PWD/tb/hdmi/sim_models/font_rom.mem
iverilog -g2012 -o /tmp/vga rtl/hdmi/vga_controller.sv tb/hdmi/vga_controller_tb.sv && vvp /tmp/vga
iverilog -g2012 -o /tmp/cap rtl/hdmi/sync_2ff.sv rtl/hdmi/waveform_buffer.sv rtl/hdmi/waveform_capture.sv tb/hdmi/waveform_capture_tb.sv && vvp /tmp/cap
iverilog -g2012 -o /tmp/pk  rtl/hdmi/piano_keys.sv tb/hdmi/piano_keys_tb.sv && vvp /tmp/pk
iverilog -g2012 -DFONT_MEM_PATH=\"$M\" -o /tmp/txt tb/hdmi/sim_models/font_rom_sim.sv rtl/hdmi/note_text_rom.sv rtl/hdmi/screen_text_rom.sv rtl/hdmi/status_text.sv tb/hdmi/status_text_tb.sv && vvp /tmp/txt
iverilog -g2012 -DFONT_MEM_PATH=\"$M\" -o /tmp/frm tb/hdmi/sim_models/font_rom_sim.sv rtl/hdmi/{note_text_rom,screen_text_rom,status_text,status_cdc,sync_2ff,waveform_buffer,waveform_capture,vga_controller,waveform_renderer,piano_keys,display_engine}.sv tb/hdmi/frame_render_tb.sv && vvp /tmp/frm +out=frame.ppm
```
Icarus prints harmless `sorry: constant selects in always_* processes` warnings. To view `frame.ppm`, open it in Preview or convert it with any image tool.
