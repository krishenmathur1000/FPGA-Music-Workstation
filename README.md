# FPGA Multi-Instrument Music Workstation

**ECE 385: Digital Systems Laboratory | University of Illinois Urbana-Champaign | Fall 2026**

**Team:** krishen2 and arhamj3  
**Platform:** Real Digital Urbana FPGA (Spartan-7)  
**Status:** Integrated keyboard, audio and HDMI workstation verified on hardware; 10/10 hardware acceptance tests passed. Demo-ready baseline.  
**Last updated:** December 9, 2026

An FPGA-based music workstation inspired by GarageBand, designed to turn keyboard input into playable musical notes using real-time digital synthesis and a graphical HDMI interface. All audio synthesis and mixing are implemented in SystemVerilog RTL.

## Table of contents

1. [Overview and objectives](#1-overview-and-objectives)
2. [System specifications](#2-system-specifications)
3. [System architecture](#3-system-architecture)
4. [RTL design and theory of operation](#4-rtl-design-and-theory-of-operation)
5. [Research: alias-suppressed synthesis](#5-research-alias-suppressed-synthesis)
6. [Module interfaces](#6-module-interfaces)
7. [Verification and spectral analysis](#7-verification-and-spectral-analysis)
8. [Implementation results](#8-implementation-results)
9. [Hardware testing](#9-hardware-testing)
10. [Development history and engineering decisions](#10-development-history-and-engineering-decisions)
11. [Repository and reproduction](#11-repository-and-reproduction)
12. [Integration status and remaining work](#12-integration-status-and-remaining-work)
13. [References](#13-references)

## 1. Overview and objectives

The project implements a two-voice, multi-instrument digital music workstation on the Urbana FPGA. A USB keyboard plays musical notes while the HDMI interface displays key activity, instrument, voice levels and waveform. The audio core supports additive piano, Karplus-Strong guitar, synthesized percussion, and a hybrid DPW sawtooth synthesizer. Each voice accepts independent note, instrument and gate inputs.

The primary engineering objectives are:

- Generate accurate musical pitches over the 88-note piano range using fixed-point arithmetic.
- Produce distinct, musically useful instrument timbres rather than relying only on elementary waveforms.
- Investigate anti-aliasing using differentiated polynomial waveform synthesis.
- Support two simultaneous voices with predictable gain and overflow behavior.
- Meet the 100 MHz FPGA timing requirement using pipelined datapaths and sample-valid synchronization.
- Integrate keyboard controls and live HDMI visualization with the verified audio core.
- Validate the design through reproducible simulation, spectral analysis, implementation reports and hardware listening tests.

## 2. System specifications

| Parameter | Value |
|---|---|
| FPGA | Xilinx Spartan-7 `xc7s50csga324-1` |
| System clock | 100 MHz |
| Clock period | 10 ns |
| Audio sample rate | 50 kHz (configured) |
| Sample-enable interval | 2,000 core clocks / 20 us |
| Sample representation | Signed 16-bit two's complement |
| DDS phase / tuning word | Unsigned 32-bit |
| Note range | A0 through C8, indices 0–87 |
| Independent audio voices | 2 |
| Mixer intermediate | Signed 17-bit |
| Audio output | 10-bit PWM; same mono mix on both channels |
| PWM carrier | 97.65625 kHz nominal |
| Manual controls | Onboard switches and reset |
| Final user interface | USB HID keyboard, 640 × 480 HDMI, SW15 manual fallback |
| RTL language | SystemVerilog |
| Development tools | Vivado 2022.2, Vitis, XSim, VS Code, Python, Git/GitHub |

### Instrument modes and output gains

| Mode (`waveform_sel`) | Instrument | Synthesis technique | Final relative gain |
|---|---|---|---:|
| `00` | Piano | Six-harmonic additive synthesis | 1.0 |
| `01` | Guitar | Fractional-delay Karplus-Strong | 1.0 |
| `10` | Drums | Damped DDS and filtered pseudorandom noise | 2.0 (+6.02 dB) |
| `11` | Sawtooth synthesizer | Hybrid DPW2/DPW4 with ADSR | 0.5 (-6.02 dB) |

The mode encoding applies to the integrated `synth_voice` interface. The lower-level conventional `waveform_generator` retains its separate sine/square/triangle/sawtooth encoding for oscillator development and testing.

## 3. System architecture

### 3.1 Integrated workstation

```mermaid
flowchart TD
    KB["USB HID keyboard"] --> USB["MAX3421E USB host / SPI"]
    USB --> MB["MicroBlaze / Embedded C / GPIO"]
    MB --> CTRL["Key mapping and voice allocation"]
    SW["Manual switch controls"] --> CTRL
    CTRL --> LUT["88-note tuning-word LUTs"]
    CTRL --> V1["Instrument voice 1"]
    CTRL --> V2["Instrument voice 2"]
    LUT --> V1
    LUT --> V2
    CLK["100 MHz clock / reset"] --> EN["50 kHz sample enable"]
    EN --> V1
    EN --> V2
    V1 --> MIX["17-bit sum and divide by two"]
    V2 --> MIX
    MIX --> PWM["10-bit PWM"]
    PWM --> JACK["Stereo audio jack / speakers"]
    MIX --> VIS["Waveform and status display"]
    CTRL --> VIS
    VIS --> HDMI["HDMI monitor"]
```

The final `urbana_workstation_top` integrates the verified audio core with MicroBlaze USB host firmware, six HID keycodes over GPIO, RTL key mapping and two-voice allocation. SW15 selects a manual switch-controlled fallback.

### 3.2 Audio voice datapath

```mermaid
flowchart LR
    IN["Note, tuning word, gate, mode"] --> P["Additive piano"]
    IN --> G["Karplus-Strong guitar"]
    IN --> D["Percussion engines"]
    IN --> S["Hybrid DPW + ADSR"]
    P --> M["Valid-synchronized mode selection and gain"]
    G --> M
    D --> M
    S --> M
    M --> OUT["Signed 16-bit voice sample"]
```

Two identical instances of `synth_voice` share the periodic sample enable generated by `synth_top`. The sample enable is a clock enable, not a separate fabric-generated clock. Computation is scheduled across core-clock cycles between audio samples. Instrument engines provide individual valid signals to coordinate output selection. Their latencies must be respected when sampling audio for graphics.

The graphics subsystem uses separate pixel and serializer clocks. The workstation captures settled audio near the end of each 2,000-clock sample interval, with an eight-clock margin before the next sample. The workstation simulation checks all instrument latencies; the documented slowest engine settled in 105 core clocks. The display and audio paths were also exercised on hardware.

## 4. RTL design and theory of operation

### 4.1 Sample timing and direct digital synthesis

The sample-enable generator emits a one-core-clock pulse every 2,000 cycles. At 100 MHz this yields 50 kHz, with 20 us between updates. The unsigned phase accumulator advances only on an enabled sample and wraps naturally modulo 2^32.

```math
P[n]=(P[n-1]+\Delta P)\bmod 2^{32}
```

```math
f_{out}=\frac{\Delta P}{2^{32}}f_s,\qquad
\Delta P=\operatorname{round}\left(\frac{f_{out}}{f_s}2^{32}\right)
```

The nominal frequency resolution at 50 kHz is about 11.64 microhertz. The 88-entry `note_lut` provides tuning words for the configured sample rate. A4 is index 48 (440 Hz), C4 is index 39, and C8 is index 87. The 256-entry sine LUT uses the upper eight bits of phase for amplitude lookup.

### 4.2 Additive piano

The piano uses six independently weighted harmonic components with time-varying amplitude envelopes. Harmonic gains are independently controlled to create a more piano-like timbre and decay than a single oscillator.

```math
x[n]=\sum_{h=1}^{6} A_h[n]\sin(h\phi[n])
```

Frequency-dependent harmonic suppression prevents a harmonic at or above the Nyquist boundary from being intentionally generated. For example, the sixth harmonic of C8 exceeds 25 kHz and is disabled. The oscillator is pipelined and its unit test verifies the 24-cycle output latency. Independent attack and release behavior has been verified in the two-voice piano test.

Relevant modules: `piano_oscillator`, `piano_harmonic_lut`, `piano_envelope`, `piano_voice`.

### 4.3 Karplus-Strong guitar

The guitar uses a feedback delay line to approximate a vibrating string. The delay length depends on the selected note, and fractional interpolation improves pitch accuracy when the desired period is not an integer number of samples. Low-pass feedback and damping progressively remove energy from the loop.

- 2,048 x 16-bit delay memory per voice.
- 12-bit fractional-delay interpolation.
- Combined sinusoidal and LFSR excitation.
- Low-pass feedback, note-dependent damping and first-order digital DC blocking.
- Pipelined fixed-point arithmetic and note-dependent initialization.

The revised guitar engine improves fundamental strength, sustain and digital headroom relative to the initial noise-excited implementation. Its note-range and integrated behavior are covered by the guitar and multi-instrument testbenches.

Relevant modules: `guitar_delay_lut`, `guitar_voice`.

### 4.4 Percussion

| Drum | Note | Index | Synthesis method |
|---|---|---:|---|
| Kick | C4 | 39 | DDS pitch sweep from approximately 150 Hz toward 48 Hz |
| Snare | D4 | 41 | 180 Hz resonance and high-pass filtered LFSR noise |
| Hi-hat | E4 | 43 | High-pass FIR filtered LFSR noise |

Each engine implements independent exponential amplitude decay. The RTL uses shift-and-subtract updates of the form `env - (env >> k) - 1`, avoiding an envelope multiplier for the decay coefficient itself.

| Envelope | Shift | Approximate time constant at 50 kHz |
|---|---:|---:|
| Kick amplitude | 11 | 40.96 ms |
| Snare noise | 11 | 40.96 ms |
| Snare tone | 10 | 20.48 ms |
| Hi-hat amplitude | 9 | 10.24 ms |

These are approximate exponential time constants, not the total time until the engine reaches zero. The original decay settings were retained after listening tests.

The percussion controller triggers a drum once on a new gate or a change to a supported note while the gate is held. It prevents continuous retriggering of a held note and allows different drum tails to overlap. The three engine outputs are collected using a valid mask, summed in signed 18-bit arithmetic, scaled by approximately 0.375 and saturated to the range -16,384 through +16,383 before voice-level gain balancing.

Relevant modules: `drum_kick`, `drum_snare`, `drum_hihat`, `drum_voice`.

### 4.5 Sawtooth envelope and instrument gain balancing

The DPW sawtooth path uses a five-state ADSR FSM: IDLE, ATTACK, DECAY, SUSTAIN and RELEASE. The nominal unsigned gain format uses 32,768 for unity and 16,384 for sustain. The default attack/decay/release steps are 64/16/16 per sample, giving nominal full attack of 10.24 ms and decay/release from the specified levels of approximately 20.48 ms, excluding transition overhead.

The signed oscillator sample and zero-extended gain are multiplied into a signed 33-bit registered product. The original output used `product >>> 15`; the final sawtooth output uses `product >>> 16`, providing an additional factor of one half.

Hardware listening initially identified the sawtooth as the loudest mode and percussion as the quietest. The final instrument multiplexer retains unity gain for piano and guitar, doubles the percussion output using `drum_sample <<< 1`, and halves the DPW output. Doubling the bounded percussion sample produces a signed result within -32,768 through +32,766. No additional DSP multipliers are required. Internal percussion saturation can still occur during overlapping hits; the outer gain does not undo that saturation.

### 4.6 Two-voice mixer and PWM output

The mixer sign-extends both 16-bit voice samples, adds them in signed 17-bit arithmetic, then performs an arithmetic right shift by one:

```math
y[n]=\left\lfloor\frac{x_1[n]+x_2[n]}{2}\right\rfloor
```

This fixed averaging architecture guarantees the final mixer result remains in the signed 16-bit range for any representable pair of voice inputs. It also attenuates a single active voice by approximately 6 dB. This prevents overflow at the two-voice addition stage; it does not prove that upstream arithmetic is free of clipping.

`audio_pwm` adds `16'h8000` to the signed sample to convert to offset binary. The ten most significant bits set the PWM duty cycle at the carrier counter boundary. A 10-bit counter running at 100 MHz produces a nominal 97.65625 kHz PWM carrier. The same PWM signal is driven to the left and right audio outputs.

## 5. Research: alias-suppressed synthesis

The research extension follows Välimäki, Nam, Smith and Abel's 2010 paper on alias-suppressed oscillators. Conventional sawtooth discontinuities generate high-frequency harmonics that can fold into the audible band when sampled. Differentiated polynomial waveform methods reduce aliasing by differentiating a periodic polynomial waveform.

The DPW2 path uses a first finite difference of a second-order polynomial; DPW4 uses a third finite difference of a fourth-order polynomial:

```math
D_2[n]=p_2[n]-p_2[n-1]
```

```math
D_4[n]=p_4[n]-3p_4[n-1]+3p_4[n-2]-p_4[n-3]
```

Frequency-dependent gain LUTs provide normalization. The hybrid approach uses the lower-order path at lower notes and the higher-order path at higher notes, balancing spectral quality against fixed-point precision and hardware cost. The DPW4 and hybrid datapaths were pipelined to support the 100 MHz design clock.

```mermaid
flowchart LR
    PH["DDS phase"] --> P2["DPW2 polynomial / first difference"]
    PH --> P4["DPW4 polynomial / third difference"]
    P2 --> N2["DPW2 normalization"]
    P4 --> N4["DPW4 normalization"]
    N2 --> H["Hybrid selection"]
    N4 --> H
    H --> S["Signed audio sample"]
```

Source modules: `dpw2_saw.sv`, `dpw4_saw.sv`, `hybrid_dpw_saw.sv` and their gain LUTs. Verification includes normalization tests, low/middle/high note captures, Blackman-window spectral comparisons and hybrid regression. The hybrid tests passed and audible sawtooth playback was confirmed. No numerical aggregate alias-reduction figure is asserted here without the corresponding archived comparison data.

## 6. Module interfaces

All core paths use the 100 MHz clock and active-high reset. Note indices and tuning words should be updated coherently by the control layer.

### 6.1 `synth_top` integration contract

| Port / parameter | Direction | Width | Purpose |
|---|---|---|---|
| `CYCLES_PER_SAMPLE` | Parameter | Integer | Default 2000 |
| `clk`, `rst` | Input | 1 each | System clock and reset |
| `gate1`, `gate2` | Input | 1 each | Independent voice gates |
| `note_sel1`, `note_sel2` | Input | 7 each | Independent musical note indices |
| `phase_inc1`, `phase_inc2` | Input | 32 each | DDS tuning words |
| `waveform_sel1`, `waveform_sel2` | Input | 2 each | Instrument selection |
| `sample_en` | Output | 1 | Periodic audio update enable |
| `voice1_sample`, `voice2_sample` | Output | Signed 16 each | Instrument voice samples after gain |
| `mixed_sample` | Output | Signed 16 | Averaged audio output |

`sample_en` starts computation; it does not indicate that every instrument has produced its new sample on the same edge. The integration layer must allow the selected instrument paths to settle before capturing the new mix. Each voice supports a different instrument, although the manual wrapper uses a shared instrument selection.

### 6.2 Source modules

All paths below are relative to `FPGA_Synthesizer/`.

| Module(s) | Responsibility |
|---|---|
| `rtl/sample_enable_generator.sv` | Periodic sample enable |
| `rtl/note_lut.sv`, `rtl/phase_accumulator.sv` | Note tuning words and DDS phase |
| `rtl/sine_lut.sv`, `rtl/waveform_generator.sv`, `rtl/dds_oscillator.sv` | Basic oscillators and DDS integration |
| `rtl/dpw2_saw.sv`, `rtl/dpw4_saw.sv`, `rtl/hybrid_dpw_saw.sv` | Alias-suppressed oscillators |
| `rtl/dpw2_gain_lut.sv`, `rtl/dpw4_gain_lut.sv` | Frequency-dependent normalization |
| `rtl/piano_*.sv` | Piano harmonic synthesis and envelopes |
| `rtl/guitar_delay_lut.sv`, `rtl/guitar_voice.sv` | Guitar physical modeling |
| `rtl/drum_*.sv` | Kick, snare, hi-hat and percussion mixing |
| `rtl/adsr_envelope.sv` | Sawtooth amplitude envelope |
| `rtl/synth_voice.sv` | Instrument selection and gain balancing |
| `rtl/synth_top.sv`, `rtl/audio_mixer.sv` | Two-voice audio core and mixing |
| `rtl/audio_pwm.sv` | PWM conversion |
| `rtl/manual_controls.sv`, `rtl/manual_synth_top.sv` | Switch synchronization, debouncing and bench control |
| `rtl/urbana_audio_top.sv` | Standalone board-level audio wrapper |
| `rtl/hdmi/` | Display rendering, status crossing, waveform capture and HDMI wrapper |
| `constraints/urbana_audio.xdc` | Standalone board pin and clock constraints |
| `constraints/hdmi_pins.xdc` | HDMI pin constraints and pixel reset synchronizer exception |
| `rtl/urbana_workstation_top.sv` | Final keyboard/audio/HDMI board top |
| `rtl/keyboard/` | HID mapping, voice allocation and hex display |
| `rtl/hdmi/voice_meter.sv` | Per-voice level and stage visualization |
| `constraints/keyboard_pins.xdc` | USB, UART and seven-segment pins |
| `bd/mb_block.tcl` | Reproducible MicroBlaze block design |
| `sw/keyboard/` | Embedded C USB host firmware |

## 7. Verification and spectral analysis

### 7.1 Verification strategy

Verification is staged from deterministic unit simulations to multi-instrument regression, spectral analysis, post-implementation timing and hardware listening. Accelerated unit simulations are useful for verifying logic but must not be interpreted as physical audio frequency measurements. The integrated instrument switching and multi-instrument regression tests use the actual 2,000-clock sample interval.

| Test / subsystem | Result |
|---|---|
| Phase accumulator, sample enable, conventional waveform generator and DDS | Baseline passes |
| Note LUT, manual controls and ADSR | Baseline passes |
| Original audio mixer and PWM | Historical unit passes (12/12 mixer, 5/5 PWM) |
| DPW2 / DPW4 / hybrid DPW | Hybrid regression passed |
| `piano_oscillator_tb` | 19,584 samples; all tests passed |
| `piano_envelope_tb`, `piano_voice_tb`, `piano_polyphony_tb` | Passed |
| `guitar_voice_tb` | Passed |
| `drum_engines_tb`, `drum_voice_tb` | Passed |
| `instrument_switching_tb` | Passed before and after final gain changes |
| `multi_instrument_tb` | All 28 tests passed before gain changes; rerun passed after gain changes |

The original `synth_top_tb` represents an earlier DDS-only interface and is not the current integrated regression. Likewise, early mixer tests were performed against the former saturating-addition design, not the current averaging implementation. Use the multi-instrument testbench for current mixer arithmetic verification.

### 7.2 Piano spectral characterization (December 3)

The oscillator behavioral test covered all 88 notes, zero gain, gain snapshot/clamping, independent harmonic gains, 24-cycle latency and C8 sixth-harmonic suppression. XSim samples were interpreted at 50 kHz and analyzed using a Blackman window, coherent-gain correction and zero-padding to 262,144 FFT points. Zero-padding interpolates the spectrum; it does not increase underlying frequency resolution.

| Note | Samples | Nominal pitch (Hz) | FFT peak (Hz) | Peak magnitude (counts) | Headroom (dB) |
|---|---:|---:|---:|---:|---:|
| A0 | 8192 | 27.50 | 27.47 | 21445 | 3.68 |
| A4 | 4096 | 440.00 | 440.03 | 21445 | 3.68 |
| C8 | 4096 | 4186.01 | 4186.06 | 21773 | 3.55 |

| Harmonic | Target counts | A0 | A4 | C8 |
|---|---:|---:|---:|---:|
| H1 | 15000 | 14999.25 | 14998.61 | 14999.33 |
| H2 | 8000 | 7999.63 | 7999.34 | 7999.57 |
| H3 | 4000 | 3999.89 | 3998.66 | 3999.72 |
| H4 | 2200 | 2199.70 | 2200.12 | 2200.31 |
| H5 | 1200 | 1200.15 | 1199.60 | 1200.52 |
| H6 | 700 | 699.86 | 699.35 | Suppressed |

C8 H6 would fold from approximately 25,116 Hz to 24,884 Hz. The residual at that alias frequency was approximately -84.24 dBc in the simulation capture. No clipping was observed in these single-oscillator captures. These are digital simulation results, not analog measurements.

#### A0

![A0 Blackman-window FFT](FPGA_Synthesizer/docs/results/piano_dsp/piano_A0_fft.svg)

#### A4

![A4 Blackman-window FFT](FPGA_Synthesizer/docs/results/piano_dsp/piano_A4_fft.svg)

#### C8

![C8 Blackman-window FFT](FPGA_Synthesizer/docs/results/piano_dsp/piano_C8_fft.svg)

The SVG figures are vector replots of the actual spectra, peak-pooled into 600 display bins and quantized to approximately 1.67 dB per display step. The tables use full-resolution numerical measurements.

See [piano DSP bring-up documentation](FPGA_Synthesizer/docs/piano_dsp.md) and the [piano envelope demonstration WAV](docs/dsp/piano_envelope_demo.wav).

### 7.3 Guitar and percussion characterization (December 5)

| Parameter | Simulation result |
|---|---:|
| Guitar V1 peak | 16,347 counts |
| Guitar V2 peak | 12,691 counts |
| Guitar V2 headroom | 8.24 dB |
| Kick engine peak | 13,433 counts |
| Snare engine peak | 8,713 counts |
| Hi-hat engine peak | 7,401 counts |
| Percussion mixer peak | 7,077 counts |
| Percussion mixer headroom | 13.31 dB |
| Overlapping percussion samples | 4,050 |
| Integrated single-voice peak (before balancing) | 30,630 counts |

These values represent the December 5 test configurations, before the final instrument output gain changes. Blackman-window FFT analysis was used to evaluate frequency content and decay.

### 7.4 Dual-voice regression (December 6, before gain balancing)

All 16 ordered combinations of the four instruments passed at the actual audio sample rate. The testbench checks reset silence, inactive voice silence, simultaneous output activity, unknown values, signed mixer arithmetic and rail hits.

The following matrix records peak absolute mixed-sample magnitudes in counts. Voice 1 uses A4 and voice 2 uses E5 for melodic modes; percussion uses kick and snare respectively. The measurement includes the single-voice lead-in.

| Voice 1 / Voice 2 | Piano | Guitar | Drums | DPW |
|---|---:|---:|---:|---:|
| Piano | 20,168 | 14,950 | 11,714 | 18,333 |
| Guitar | 14,781 | 9,045 | 5,988 | 19,389 |
| Drums | 12,516 | 8,175 | 3,890 | 15,934 |
| DPW | 17,207 | 17,254 | 16,188 | 28,562 |

All 16 combinations passed with zero errors and zero observed full-scale rail hits. The largest peak in this matrix was 28,562 counts (1.19 dB headroom).

### 7.5 Representative coherent-input stress tests (December 6, before gain balancing)

Twelve additional tests triggered both voices simultaneously using the same instrument and note. Melodic instruments were tested at A0, A4 and C8; percussion was tested at its three assigned notes. Captures used 4,096 samples for A0 and 2,048 samples for the other cases.

| Instrument | Note | Mixed peak (counts) | Headroom (dB) | Result |
|---|---|---:|---:|---|
| Piano | A0 | 21,097 | 3.82 | PASS |
| Piano | A4 | 20,970 | 3.88 | PASS |
| Piano | C8 | 21,343 | 3.72 | PASS |
| Guitar | A0 | 12,691 | 8.24 | PASS |
| Guitar | A4 | 11,910 | 8.79 | PASS |
| Guitar | C8 | 11,483 | 9.11 | PASS |
| Drums | C4 / Kick | 5,037 | 16.27 | PASS |
| Drums | D4 / Snare | 3,255 | 20.06 | PASS |
| Drums | E4 / Hi-hat | 2,697 | 21.69 | PASS |
| DPW | A0 | 16,276 | 6.08 | PASS |
| DPW | A4 | 30,223 | 0.70 | PASS |
| DPW | C8 | 25,166 | 2.29 | PASS |

Headroom is calculated as `20 * log10(32768 / peak)` dB. These are representative stress cases, not an exhaustive sweep of every note, overlap pattern or internal arithmetic stage.

**Combined pre-balancing regression:** 28/28 passed, zero errors, zero observed rail hits, global peak 30,223 counts, minimum observed headroom 0.70 dB. The reported simulated duration was approximately 844.694 ms and XSim elapsed run time was 5 min 22 s.

### 7.6 Final gain balancing regression

Following the 2x drum and 0.5x DPW gain changes, both `instrument_switching_tb` and `multi_instrument_tb` were rerun and reported passing. The updated switching test verifies the new mode-dependent scaling. The multi-instrument regression includes all 28 cases and treats full-scale rail hits as a test failure.

The final pass status is operator-confirmed. The detailed numerical post-balancing console transcript has not yet been archived, so the peak and headroom tables above remain explicitly labeled as pre-balancing results. Exact final peak amplitudes and final measured headroom are not inferred from those earlier numbers.

## 8. Implementation results

**Design top:** `urbana_audio_top`  
**Target:** `xc7s50csga324-1`  
**Clock constraint:** 10.000 ns (100 MHz)  
**Configuration:** Standalone multi-instrument audio, after gain balancing, December 6.

The following standalone results (8.1–8.4) are historical. The final integrated routed results appear in 8.5.

### 8.1 Post-implementation timing

| Metric | December 5 | December 6 |
|---|---:|---:|
| Worst setup slack (WNS) | +0.316 ns | +0.463 ns |
| Worst hold slack (WHS) | +0.013 ns | +0.029 ns |
| Worst pulse width slack (WPWS) | +4.500 ns | +4.500 ns |
| Total negative setup slack (TNS) | 0 ns | 0 ns |
| Total negative hold slack (THS) | 0 ns | 0 ns |
| Total pulse width negative slack | 0 ns | 0 ns |
| Failing setup / hold / pulse width endpoints | 0 | 0 |

The December 6 report covers 18,403 setup endpoints, 18,403 hold endpoints and 5,764 pulse-width endpoints. All user-specified timing constraints are met. Hold slack remains positive but tight (29 ps), so timing must be rechecked after integrating the keyboard and video logic.

### 8.2 Resource utilization

| Resource | Used | Available | Utilization |
|---|---:|---:|---:|
| Slice LUTs | 5,974 | 32,600 | 18.33% |
| Slice registers / flip-flops | 5,765 | 65,200 | 8.84% |
| DSP48E1 | 40 | 120 | 33.33% |
| Block RAM tiles | 5.5 | 75 | 7.33% |
| Bonded IOB | 15 | 210 | 7.14% |
| BUFGCTRL | 1 | 32 | 3.13% |

The report shows 0 latches, 2 RAMB36E1 blocks and 7 RAMB18E1 blocks. The gain-balancing revision does not increase DSP or BRAM use.

| Development stage | LUTs | Flip-flops | DSP blocks | BRAM tiles |
|---|---:|---:|---:|---:|
| Before percussion integration | 4,537 | 4,772 | 32 | 4.5 |
| December 5, percussion integrated | 5,723 | 5,719 | 40 | 5.5 |
| December 6, final audio revision | 5,974 | 5,765 | 40 | 5.5 |

The resource figures come from the supplied Vivado utilization reports. The latest utilization report header identifying its netlist stage was not included in the screenshots; retain the full post-route report for final reproducibility. These counts describe the standalone audio build, not the completed workstation.

### 8.3 Estimated on-chip power

| Metric | Vivado estimate |
|---|---:|
| Total on-chip power | 0.184 W |
| Dynamic power | 0.111 W (61%) |
| Device static power | 0.072 W (39%) |
| Estimated junction temperature | 25.9 C |
| Thermal margin | 59.1 C |
| Effective thermal resistance | 4.9 C/W |
| Confidence level | Low |

| Dynamic power category | Estimated power |
|---|---:|
| DSP | 38 mW |
| Signals | 27 mW |
| Logic | 24 mW |
| Clocks | 15 mW |
| BRAM | 6 mW |
| I/O | <1 mW |

Numbers may not sum exactly because Vivado rounds the displayed values. These are low-confidence estimates derived from the implemented netlist and available activity assumptions, not measured board power. A representative switching-activity file or physical measurement would be needed for a stronger power claim.

### 8.4 Methodology review

The latest methodology report contains 19 `TIMING-18` warnings and no other violation type shown.

| Warning group | Count | Engineering interpretation |
|---|---:|---|
| Missing input delay for reset | 1 | Asynchronous pushbutton; two-stage synchronization |
| Missing input delay for `sw_i[15:0]` | 16 | Asynchronous controls; used inputs are synchronized, with note/mode debouncing |
| Missing output delay for `audio_l` / `audio_r` | 2 | PWM drives analog audio circuitry, not an externally clocked digital receiver |

These external timing-model warnings are distinct from internal setup or hold failures. No arbitrary synchronous I/O delays were added to silence the warnings. The warnings remain documented, not fixed or waived in the tool. Synchronizer paths, unused inputs and the final board-level constraints must be reviewed again during full-system integration.

### 8.5 Final integrated workstation (December 9)

**Top:** `urbana_workstation_top` | **Device:** `xc7s50csga324-1` | **Tool:** Vivado 2022.2 | **State:** Routed

| Timing metric | Final result |
|---|---:|
| WNS | +0.452 ns |
| TNS | 0.000 ns |
| WHS | +0.020 ns |
| THS | 0.000 ns |
| WPWS | +3.000 ns |
| Failing endpoints | 0 |

| Resource | Used | Available | Utilization |
|---|---:|---:|---:|
| Slice LUTs | 9,970 | 32,600 | 30.58% |
| Flip-flops | 9,227 | 65,200 | 14.15% |
| DSP48E1 | 44 | 120 | 36.67% |
| BRAM tiles | 15 | 75 | 20.00% |
| Physical slices | 3,470 | 8,150 | 42.58% |
| Bonded IOB | 56 | 210 | 26.67% |
| Global clock buffers | 8 | 32 | 25.00% |
| MMCM | 2 | 5 | 40.00% |

No latches or black boxes were reported. The integrated design meets the specified setup and hold constraints. The final hold margin is positive but tight (20 ps).

The first integrated implementation had approximately -7 ns setup slack. Timing closure was achieved using a three-stage registered voice allocator, a registered absolute-value stage in the voice meter, reset fanout management (`MAX_FANOUT = 200`), and a targeted pixel reset synchronizer false path.

`check_timing -verbose` reported zero missing register clocks, zero unconstrained internal endpoints, zero generated-clock issues and zero combinational loops. The 49 notices consist of 16 inputs and 33 outputs without external delay constraints. Manual controls and PWM audio are not synchronous external digital interfaces; SPI and HDMI external timing are not fully established by this report. No blanket false paths or invented I/O delays were added to suppress these notices. Final integrated power, DRC/methodology reports and a dedicated external-interface timing analysis are not archived here.

## 9. Hardware testing

### 9.1 Standalone manual operation

Program `urbana_audio_top` and connect compatible headphones or powered speakers to the Urbana audio jack, beginning with a low listening volume.

| Switch | Function |
|---|---|
| SW0–6 | Note index (values above 87 clamped to C8) |
| SW8–7 | Instrument selection |
| SW9 | Voice 1 gate |
| SW10 | Voice 2 gate |
| SW11–15 | Unused in standalone audio wrapper |

The manual wrapper assigns voice 2 one octave above voice 1, capped at C8, and uses the same instrument selection for both voices. Independent instruments and pitches are available at the `synth_top` interface for the final keyboard controller. In percussion mode, unsupported note indices do not trigger a drum; use voice 1 for the manual drum tests.

With SW10 off and all unspecified switches off, select the note and instrument, allow the switch debouncer to settle, then toggle SW9 on:

| Test sound | Switches ON (including gate) |
|---|---|
| Piano A4 | 4, 5, 9 |
| Guitar A4 | 4, 5, 7, 9 |
| Kick | 0, 1, 2, 5, 8, 9 |
| Snare | 0, 3, 5, 8, 9 |
| Hi-hat | 0, 1, 3, 5, 8, 9 |
| DPW A4 | 4, 5, 7, 8, 9 |

### 9.2 December 6 listening results

- All four instrument modes were audible on the FPGA, including the kick, snare and hi-hat.
- The initial sawtooth was perceived as the loudest mode and percussion as the quietest.
- After the gain adjustments, the operator confirmed that the instruments sounded approximately equal in volume.
- Note release and instrument transitions were subjectively acceptable; the abrupt transition was considered suitable for the intended application. No additional transition processing was introduced.
- The original drum decay settings were retained.

These are qualitative hardware listening results. No objective loudness, analog clipping, THD+N, acoustic frequency-response or end-to-end latency measurements are claimed. The 50 kHz rate is derived from the implemented clock divider rather than a physical measurement.

### 9.3 Integrated workstation acceptance (December 9)

All ten checks were operator-confirmed on the physical board.

| Test | Result |
|---|---|
| Piano keyboard playback | PASS |
| Guitar keyboard playback | PASS |
| Kick, snare and hi-hat | PASS |
| DPW synth playback | PASS |
| Two voices and third-note replacement | PASS |
| Octave controls | PASS |
| Sustain controls | PASS |
| SW15 manual fallback | PASS |
| Five-minute continuous playback | PASS |
| Power cycle and firmware rerun | PASS |

**Keyboard controls:** all switches down for keyboard mode; SW15 up for manual. Notes: `A W S E D F T G Y H U J K O L P ;`. Z/X change octave; 1–4 select piano/guitar/drums/synth; space sustains; in drum mode A/S/D trigger kick/snare/hi-hat.

The existing `workstation_tb.sv` exercises simulated HID reports, all four instrument modes, tuning, polyphony, release, HDMI pixels, octave changes and manual fallback. Its pass is based on the team handoff, not a newly executed regression. The old `bringup_top_tb.sv` targets the previous sine/ADSR display assumptions and was removed from the active local simulation project; it is retained as historical source.

## 10. Development history and engineering decisions

| Date | Milestone |
|---|---|
| Nov 10–14 | Phase accumulator, sample-enable generator, conventional DDS, 88-note LUT and manual controls developed and tested. |
| Nov 15 | Dual voices, ADSR, PWM and board-level audio established. First audible playback demonstrated. |
| Nov 22–23 | Mixer headroom management and DPW2 implementation/normalization testing. |
| Nov 28–Dec 3 | DPW4 and hybrid datapath pipelining, spectral testing and hybrid regression; HDMI bring-up demonstrated. |
| Dec 3–5 | Six-harmonic piano, Karplus-Strong guitar and three percussion engines integrated; isolated and switching tests passed. |
| Dec 6 | 28-case dual-voice regression, physical instrument testing, gain balancing, regression rerun, implementation and methodology review. |
| Dec 9 | MicroBlaze USB host, keyboard control and HDMI integrated; timing closure, routed utilization and 10/10 board acceptance verified. |

### Key engineering decisions

| Decision | Rationale |
|---|---|
| Audio-first development | Isolate DSP correctness and establish a reliable manual fallback before full integration. |
| Single core clock and periodic sample enable | Simplify clocking and exploit the available cycles between audio samples. |
| Registered multiplication | Initial post-route WNS improved from -1.769 ns to +1.936 ns on the early DDS design, with one additional 10 ns pipeline cycle. The clock requirement was not relaxed. |
| Hybrid DPW architecture | Use higher-order differentiation where useful while managing fixed-point precision and resource cost. |
| Fixed two-voice averaging | Bound the mixer output without requiring a limiter or dynamic gain control. |
| Shift-based instrument gain | Improve subjective balance without extra DSP blocks. |
| Retain verified percussion decay and transition behavior | Avoid unnecessary changes close to demonstration. |
| Freeze standalone DSP | Limit subsequent modifications to integration requirements and demonstrated bugs. |

## 11. Repository and reproduction

```text
README.md
FPGA_Synthesizer/
  FPGA_Synthesizer.xpr
  rtl/                  Audio DSP and board wrappers
    hdmi/               Graphics, waveform and status display
    keyboard/           Key mapping, voice allocation and hex display
  tb/                   SystemVerilog testbenches and analysis helpers
  constraints/          Audio, HDMI and keyboard pin/clock assignments
  bd/                   MicroBlaze block-design Tcl
  sw/keyboard/          USB host firmware
  docs/                 Piano DSP documentation and FFT figures
    results/piano_dsp/
docs/
  dsp/                  Piano envelope audio example
  hdmi/                 HDMI architecture and rendering evidence
  simulations/          Historical simulation screenshots
```

The active integrated branch is `piano-dsp`. See [workstation build and debug guide](docs/WORKSTATION.md) for the integration architecture and source layout. The December 9 hardware results in this README supersede earlier simulation-only status statements in that guide.

### 11.1 Behavioral simulation

1. Open `FPGA_Synthesizer/FPGA_Synthesizer.xpr` in Vivado 2022.2, targeting `xc7s50csga324-1`.
2. Confirm RTL and testbench references point to the active workspace edited in VS Code. Add the new testbench to Simulation Sources if necessary.
3. Select the desired simulation top; use `instrument_switching_tb` and `multi_instrument_tb` for the final audio regression.
4. Update compile order, run Behavioral Simulation and select Run All.
5. Record the pass/fail summary and numerical results from the Tcl console.

Example Tcl for a project with the relevant files already added and no simulation currently running:

```tcl
set_property top multi_instrument_tb [get_filesets sim_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1
launch_simulation
run all
```

### 11.2 Hardware build and report export

For the final workstation, set `urbana_workstation_top` as top and use `urbana_audio.xdc`, `hdmi_pins.xdc` and `keyboard_pins.xdc`. Keep the pixel reset synchronizer exception. Recreate the MicroBlaze block design from `bd/mb_block.tcl` as needed and generate IP output products. Run synthesis, implementation, review reports and generate the bitstream. Export hardware including bitstream, update the Vitis platform hardware specification, build the platform, clean/build the app and Run. After every power cycle or FPGA reprogram, Run the firmware again because it resides in on-chip RAM. For C-only changes, build and Run the app without rebuilding Vivado.

For standalone audio regression only, use `urbana_audio_top` and the standalone audio constraints.

With the implemented design open, export the full evidence reports to a local directory (adjust the path to the actual workspace):

```tcl
set report_dir {C:/ECE385/FPGA_Synthesizer/docs/reports}
file mkdir $report_dir
report_timing_summary -file [file join $report_dir workstation_final_timing.rpt]
report_utilization -file [file join $report_dir workstation_final_utilization.rpt]
report_methodology -file [file join $report_dir workstation_final_methodology.rpt]
report_power -file [file join $report_dir workstation_final_power.rpt]
report_drc -file [file join $report_dir workstation_final_drc.rpt]
```

### 11.3 Evidence and collaboration

- [Phase accumulator simulation](docs/simulations/phase_accumulator.png)
- [Sample-enable simulation](docs/simulations/sample_enable_generator.png)
- [DDS simulation](docs/simulations/dds_oscillator.png)
- [ADSR simulation](docs/simulations/adsr_envelope.png)
- [PWM simulation](docs/simulations/audio_pwm.png)
- [HDMI architecture](docs/hdmi/ARCHITECTURE.md)
- [HDMI rendered frame simulation](docs/hdmi/frame_render_sim.png)

These are existing repository evidence files, some from earlier revisions. Preserve the final console logs, implementation reports and hardware demo recordings separately with their source revision and test configuration.

Develop audio changes on `piano-dsp`, coordinate the graphics and keyboard integration with the teammate, and merge into `main` after reviewing integration changes. Keep generated Vivado caches and large simulation databases out of source control. Preserve source RTL, testbenches, constraints, necessary IP configuration and reproducible analysis scripts. Respect course rules on code sharing, reused IP and attribution.

## 12. Integration status and remaining work

### Standalone DSP sign-off

- [x] DDS and hybrid DPW waveform synthesis
- [x] Additive piano and independent piano voice verification
- [x] Karplus-Strong guitar synthesis
- [x] Kick, snare and hi-hat synthesis and overlap handling
- [x] All 16 instrument combinations and 12 representative stress tests
- [x] Final gain balancing and simulation rerun
- [x] Physical audio playback and subjective sound-quality checks
- [x] 100 MHz standalone timing closure
- [x] Resource, power and methodology review

### Full workstation integration

- [x] USB keyboard, key mapping and voice allocation
- [x] Independent note, phase increment, instrument and gate controls
- [x] Keyboard note-off, polyphony and voice reassignment
- [x] HDMI and audio integration
- [x] Instrument pipeline latency checks in workstation simulation
- [x] Combined board top timing and routed utilization
- [x] Ten hardware acceptance tests, including cold boot
- [x] Retire outdated bring-up testbench from active local simulation
- [ ] Archive final report files and known-good BIT/XSA/ELF locally
- [ ] Rehearse the performance and complete final course report/demo
- [ ] Preserve final DRC and methodology evidence and document external timing limitations

### Known limitations

The workstation supports two voices, not unrestricted chord polyphony or a full digital audio workstation. Both audio channels carry the same mono PWM signal. Firmware must be rerun after power cycling or reprogramming. The final hold margin is small. External SPI/HDMI timing is not fully verified by internal timing closure alone. Power estimates above describe the standalone audio design and are low confidence. Representative simulations and listening do not establish exhaustive clipping freedom or objective analog fidelity. Post-balancing numerical capture results remain to be archived.

**Current conclusion:** The integrated workstation passed the reported internal timing checks and all ten hardware acceptance tests. Freeze the known-good RTL and constraints for demo preparation unless a reproducible issue requires a change.

## 13. References

1. V. Välimäki, J. Nam, J. O. Smith, and J. S. Abel, “Alias-Suppressed Oscillators Based on Differentiated Polynomial Waveforms,” *IEEE Transactions on Audio, Speech, and Language Processing*, 2010. [Reference paper](https://mac.kaist.ac.kr/pubs/ValimakiNamSmithAbel-taslp2010.pdf).
2. Real Digital, *Urbana Board Reference Manual*. [Board documentation](https://www.realdigital.org/doc/496fed57c6b275735fe24c85de5718c2).
3. University of Illinois Urbana-Champaign, ECE 385 final project instructions and applicable HDMI lab materials, Fall 2026.
4. AMD/Xilinx, *Vivado Design Suite 2022.2 documentation*. [Documentation portal](https://docs.amd.com/).
