# HDMI display bring-up: hand-off to Krishen

**From:** Arham · **Date:** Dec 3 · **Branch:** `hdmi-graphics` (not yet pushed)

**Goal:** get the new piano screen onto a real monitor using the synth that already works (switches, 2 voices), before any piano DSP exists. If this works, the whole display path (Vivado IP, pins, clocks, timing) is proven and we only swap the inputs later.

**Nothing in your existing files changes.** Everything is in a new top module, `urbana_hdmi_bringup_top`, which re-creates `manual_synth_top`'s wiring from your submodules and adds the display. `urbana_audio_top` stays as it is for audio-only builds.

![What the screen should look like](bringup_sim.png)

*Simulated frame from `bringup_top_tb`: your real synth, A4 on voice 1 and A5 on voice 2, both at sustain. Same picture expected on the monitor.*

---

## 1. Add the design sources

From `FPGA_Synthesizer/rtl/hdmi/` add **all** of these:

| File | What it is |
|---|---|
| `urbana_hdmi_bringup_top.sv` | **Set as top.** Board ports = `urbana_audio_top` + HDMI |
| `hdmi_display_top.sv` | Clock wizard + pixel reset + display + HDMI transmitter |
| `display_engine.sv` | Everything that draws the picture |
| `waveform_capture.sv`, `waveform_buffer.sv`, `waveform_renderer.sv` | Scope |
| `status_cdc.sv`, `sync_2ff.sv` | Clock-domain crossings (100 MHz → 25 MHz) |
| `status_text.sv`, `screen_text_rom.sv`, `note_text_rom.sv` | Text + level bars |
| `piano_keys.sv` | On-screen piano |
| `font_rom.sv`, `vga_controller.sv` | From Lab 7, unchanged |

Plus your existing `rtl/*.sv` (the bring-up top uses `manual_controls`, `note_lut`, `synth_top`, `audio_pwm` and everything under them). `manual_synth_top.sv` and `urbana_audio_top.sv` can stay in the project.

**Do not add:** anything in `tb/` (including `tb/hdmi/sim_models/*`, which are simulation stand-ins for the IP and the font), or `gen_text_roms.py`.

## 2. Add the two IP blocks (same as Lab 7)

Easiest: **copy the `.xci` files from Lab 7** and add them to the project (Add Sources → Add or create design sources → the `.xci`), then let Vivado upgrade/regenerate them:
- `lab_7.2/ip_repo/hdmi_text_controller_1_0/src/clk_wiz_0/clk_wiz_0.xci`
- `lab_7.2/ip_repo/hdmi_text_controller_1_0/src/hdmi_tx_0/hdmi_tx_0.xci`

For `hdmi_tx_0` Vivado also needs the RealDigital IP repo: **Settings → IP → Repository → add the `hdmi_tx_1.0` folder** (the one Lab 7 used).

If you generate them from scratch instead, these are the Lab 7 settings (read from those `.xci` files):

| IP | Name | Settings |
|---|---|---|
| Clocking Wizard | `clk_wiz_0` | MMCM; input 100 MHz, **source = No buffer**; `clk_out1` = 25 MHz, `clk_out2` = 125 MHz (both BUFG); reset **active high**; `locked` output on |
| RealDigital `hdmi_tx` 1.0 (`realdigital.org:realdigital:hdmi_tx:1.0`) | `hdmi_tx_0` | MODE = HDMI; red/green/blue width = 4/4/4 |

Keep **"No buffer"** on the clock wizard input: `clk` already goes through the normal input buffer to drive your synth, so the wizard must not add a second one.

The names must be exactly `clk_wiz_0` and `hdmi_tx_0` with Lab 7's port names; `hdmi_display_top.sv` instantiates them that way.

## 3. Constraints

Keep `constraints/urbana_audio.xdc` (clock, reset, switches, audio; port names are unchanged) and **add `constraints/hdmi_pins.xdc`**: the 8 HDMI lines, copied from Lab 7's `lab7_top.xdc` (checked identical).

## 4. Build and check

1. Set `urbana_hdmi_bringup_top` as top, run synthesis → implementation → bitstream.
2. **Timing:** WNS and WHS should both be ≥ 0. The 100 MHz and 25 MHz clocks come from the same MMCM, so Vivado also times the paths between them; our crossings are short, so I expect them to pass. If timing fails *only* on paths between `clk` and `clk_pix` (sources in `status_cdc`, `sync_2ff`, `waveform_capture`), send me the report. Don't add false-path constraints blindly.
3. The `aux*` and `ade` inputs of `hdmi_tx_0` are tied to 0 on purpose (no HDMI audio packets), the same as Lab 7.

## 5. On-board test (with a monitor on the HDMI port)

| # | Do | Expect |
|---|---|---|
| 1 | Program, press reset | Monitor locks at 640×480. Title `PIANO SYNTH`, `OCTAVE 4`, `VOICES 0/4`, empty voice rows (`---`), flat scope line, piano C4–C6 with no keys lit |
| 2 | SW0–6 = 48 → **SW4 and SW5 up**, SW7–8 down (sine), **SW9 up** | Sound as before. Row 1: `A4  440.00 Hz`, stage `ATTACK` briefly then `DECAY`, bar about half full. **A4 key (labelled H) green.** Steady sine on the scope. `VOICES 1/4` |
| 3 | **SW10 up** | Row 2: `A5  880.00 Hz`, second bar. A5 key lit (2nd octave). Scope shows the A4 + A5 mix |
| 4 | SW7–8 = 01 / 10 / 11 | Scope changes to square / triangle / saw; text unchanged |
| 5 | Change SW0–6 | Note, frequency and lit key follow. Notes outside C4–C6 still show in the rows but light no key (expected) |
| 6 | **SW11 up** | `SUSTAIN ON` in green (display only; no effect on sound) |
| 7 | SW9, SW10 down | Stage `RELEASE` for a moment, then `---`, bars empty, keys unlit, scope flat |

Stage and level here are **estimated from the voice output** (peak over ~20 ms), not read from the ADSR, because the ADSR state isn't a port yet. Sustain shows as `DECAY`, and `ATTACK`/`RELEASE` may only flash, since your attack and release are short (about 10 ms and 20 ms). That's fine for bring-up.

## 6. What to send back

- A photo of the monitor at step 3.
- Timing summary (WNS / WHS) and utilization (LUT, FF, BRAM, DSP).
- Any critical warnings.
- **If there's no picture:** whether the monitor says "no signal" or "out of range", and whether the audio still works (if audio works, the synth half is fine and the problem is clocks, IP or pins).

## 7. Things I noticed in simulation (for you)

- **Mixer clipping:** `audio_mixer` saturates the sum of the two voices. When voice 2 starts while voice 1 is playing, its attack peak (gain = unity) plus voice 1 exceeds full scale, and the scope shows flattened wave tops. Not a bug in the mixer itself, but the piano version, with up to 4 voices, will need headroom: scale each voice down before summing.
- **Sample timing:** the scope assumes the mixed sample is valid 2 clocks after `sample_en` (true for the current `synth_voice`). If the new piano voice has a different delay, tell me and I'll change `CAPTURE_DELAY`.

## 8. How this was checked (simulation only; nothing on hardware yet)

`tb/hdmi/bringup_top_tb.sv` runs this exact top with your real synth modules and simple stand-ins for the two IP blocks, sped up 100×. It switches SW9/SW10/SW11 as in the table above, checks the stage/level/key values at each step, renders one frame (the picture above) and checks pixels on the keys and bars. It passes, together with the other five display testbenches (see `ARCHITECTURE.md` §9).
