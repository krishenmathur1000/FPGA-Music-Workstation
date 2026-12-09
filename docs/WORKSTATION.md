# Keyboard workstation: build, play, and hand-off to Krishen

**From:** Arham · **Date:** Dec 9 · **Branch:** `piano-dsp` (not yet committed)

**What it is:** a USB keyboard plays your 2-voice synth (piano, guitar, drums, synth), with the HDMI screen showing the notes, the instrument, level bars and a scope. **None of your synth files change:** `synth_top`, the instrument engines, the mixer, `note_lut`, `manual_controls` and `audio_pwm` are used exactly as they are on `piano-dsp`.

**Status:** everything below works **in simulation only** (Icarus). Nothing has been through Vivado or on the board yet.

![Simulated screen](hdmi/workstation_sim.png)

*Frame from `workstation_tb`: A + D held on the keyboard, your real piano engine playing C4 + E4.*

---

## 1. Signal path

```
USB keyboard → MAX3421E → MicroBlaze (mb_block, Lab 6.2 C code)
   → 6 keycodes on GPIO → key_mapper → voice_allocator → note_lut ×2
   → synth_top (unchanged) → audio_pwm → audio_l / audio_r
                           └→ voice_meter ×2 + hdmi_display_top → HDMI
SW15 up: the switches (as in manual_synth_top) drive the synth instead.
```

## 2. How to play

| Key | Does |
|---|---|
| `A W S E D F T G Y H U J K O L P ;` | Notes C to E, one octave and a third (white keys on the home row, black keys above) |
| `Z` / `X` | Octave down / up (1 to 6, starts at 4) |
| `1` `2` `3` `4` | Piano / guitar / drums / synth |
| Space (hold) | Sustain: released notes keep playing until space is released |
| Drums | `A` kick, `S` snare, `D` hi-hat (always octave 4) |
| **SW15 up** | Manual mode: SW0–6 note, SW7–8 instrument, SW9 / SW10 gate voice 1 / voice 2 (one octave up); the keyboard is ignored |

Two voices: a third key takes over the voice held longest. The hex displays show the first four keycodes, as in Lab 6.2.

## 3. Files

| File | What it is |
|---|---|
| `rtl/urbana_workstation_top.sv` | **New top module** |
| `rtl/keyboard/key_mapper.sv` | Keycodes → held note keys, octave, instrument, sustain |
| `rtl/keyboard/voice_allocator.sv` | Held keys → gate / note / instrument for the 2 voices |
| `rtl/keyboard/hex_display.sv` | 7-segment driver (keycodes) |
| `rtl/hdmi/voice_meter.sv` | Level and stage measured from each voice's output |
| `rtl/hdmi/*` (changed) | Screen shows the instrument, 2 voices, drum names, new help line |
| `bd/mb_block.tcl` | Lab 6.2 MicroBlaze + USB block design (your `write_bd_tcl` export) |
| `constraints/keyboard_pins.xdc` | USB, UART and hex pins, copied unchanged from Lab 6.2's xdc |
| `sw/keyboard/` | Lab 6.2 USB C code, 2 edits (see §5) |
| `tb/keyboard/*` | Tests (simulation only, don't add to Vivado) |

`urbana_hdmi_bringup_top.sv` got one change (it passes the instrument to the screen) and still builds as before.

## 4. Vivado build

1. **Block design:** in your `piano-dsp` project (part xc7s50csga324-1, Vivado 2022.2), run **Tools → Run Tcl Script → `bd/mb_block.tcl`**. That creates `mb_block`. Generate Output Products. The top instantiates `mb_block` directly, with the wrapper's port names, so the wrapper must not be the top.
2. **Sources:** add the new files from §3 (not `tb/`). Your existing `rtl/*.sv` and the HDMI IP (`clk_wiz_0`, `hdmi_tx_0`) stay as they are for the bring-up top.
3. **Constraints:** `urbana_audio.xdc` + `hdmi_pins.xdc` + **`keyboard_pins.xdc`**. There are no pin clashes: the keyboard file only has USB, UART and hex pins.
4. **Set `urbana_workstation_top` as top**, then synthesise, implement and generate the bitstream. Then **File → Export Hardware (include bitstream)**.
5. **Vitis:** create a platform from the `.xsa` and an empty application, then add everything from `sw/keyboard/` (including `lw_usb/`). Build it and run it on the board as in Lab 6.2.

**Possible problem (proposed fix, not tested):** the block design's own clock wizard (`clk_wiz_1`) adds an input buffer on `clk`, while the rest of the design (and `clk_wiz_0`, set to No buffer) uses `clk` too. The same pairing worked in Lab 6.2. If Vivado complains about `clk` having more than one input buffer, open `mb_block`, set `clk_wiz_1`'s input source to **No buffer**, and rebuild.

## 5. C code changes (`sw/keyboard/lw_usb_main.c`)

- Keycodes 4–5 now go to GPIO channel 2 (Lab 6.2 had this as a TODO), so 6-key chords work.
- The `xil_printf(".")` on every loop is removed: each print waits on the 115200-baud UART and slows key reading.
- The keycode printout is kept but switched off; `#define PRINT_KEYCODES` turns it back on for debugging.

## 6. On-board test

| # | Do | Expect |
|---|---|---|
| 1 | Program, run the C code, press reset | Screen: `FPGA SYNTH PIANO`, `OCTAVE 4`, `VOICES 0/2`, flat scope. Hex `0000 0000` |
| 2 | Hold `A` | C4 piano. Hex shows `04`. Row 1: `C4 261.63 Hz`; the A key is lit; `VOICES 1/2` |
| 3 | Hold `A` + `D` | C4 + E4, two rows, both keys lit |
| 4 | Hold a third key | The first key's voice moves to the new note |
| 5 | `X`, then `A` | C5; `OCTAVE 5` |
| 6 | `2`, `3`, `4` | Guitar / drums (`A` kick, `S` snare, `D` hi-hat, names shown) / synth |
| 7 | Hold space, tap keys | Notes keep sounding until space is released; `SUSTAIN ON` |
| 8 | SW15 up, SW0–6 = 48, SW9 up | A4 from the switches; keyboard does nothing |

## 7. What to send back

- Timing (WNS / WHS) and utilisation (LUT, FF, BRAM, DSP) with the MicroBlaze added.
- Any critical warnings.
- A photo of the monitor at step 3.
- If keys do nothing: what the hex displays show. If they stay at `0000`, the USB/C side is the problem; if they change, the FPGA side is. Also send the UART output from the C code.

## 8. How it was checked (simulation only)

| Test | Result |
|---|---|
| `tb/keyboard/workstation_tb.sv`: this top with your real synth; a stand-in for `mb_block` writes keycodes as the C code would | **Passes.** All 4 instruments audible from keys; C4/E4/A4 tuning words within 3 counts of the ideal (under 0.001 cents); synth C5 measured 523.19 Hz from the output (523.25 expected); chord, release, octave, drums, SW15 fallback; frame rendered and pixels checked |
| Instrument latency (in the same test) | Slowest engine settles 105 clocks after `sample_en`; the screen samples 8 clocks before the next one (clock 1992 of 2000 on the board), so no instrument delay matters |
| `key_mapper_tb`, `voice_allocator_tb` | Pass |
| HDMI tests `vga_controller`, `waveform_capture`, `piano_keys`, `status_text`, `frame_render` | Pass |
| `tb/hdmi/hdmi/bringup_top_tb.sv` | **Fails, already on the committed code** before these changes: it still expects the old ADSR sine (attack stage, sustain level ~127). Your call: update it or retire it |

Not covered: the real MicroBlaze/USB path, `hex_display` (no test of its own), Vivado timing and resources.
