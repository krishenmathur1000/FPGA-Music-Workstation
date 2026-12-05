# FPGA Multi-Instrument Music Workstation

**ECE 385: Digital Systems Laboratory | University of Illinois Urbana-Champaign | Fall 2026**

**Team:** krishen2 and arhamj3  
**Development platform:** Real Digital Urbana FPGA (Spartan-7)  
**Status:** Multi-instrument audio RTL implemented, simulation verified and timing closed. Final hardware and keyboard integration pending.
**Last updated:** December 5, 2026

> This README is the project's living engineering report. It records the design rationale, RTL architecture, interfaces, verification, measured results, and development history. Planned features and performance targets are explicitly distinguished from demonstrated results. Update this document as each subsystem is implemented and verified.

**Current milestone:** [Multi-Instrument DSP Development](#multi-instrument-dsp-development-december-5-2026). EMG has been removed from scope with TA approval. Earlier sections are retained as historical documentation.

## Table of contents

1. [Abstract](#1-abstract)
2. [Introduction and objectives](#2-introduction-and-objectives)
3. [System specifications and features](#3-system-specifications-and-features)
4. [Hardware and development environment](#4-hardware-and-development-environment)
5. [System architecture](#5-system-architecture)
6. [RTL design and theory of operation](#6-rtl-design-and-theory-of-operation)
7. [Research extension: alias-suppressed waveform synthesis](#7-research-extension-alias-suppressed-waveform-synthesis)
8. [Module descriptions and interfaces](#8-module-descriptions-and-interfaces)
9. [Verification methodology and simulation results](#9-verification-methodology-and-simulation-results)
10. [FPGA implementation and design statistics](#10-fpga-implementation-and-design-statistics)
11. [Hardware testing and experimental results](#11-hardware-testing-and-experimental-results)
12. [Design challenges and engineering decisions](#12-design-challenges-and-engineering-decisions)
13. [Development progress and milestones](#13-development-progress-and-milestones)
14. [Repository organization and reproduction](#14-repository-organization-and-reproduction)
15. [Conclusion and future work](#15-conclusion-and-future-work)
16. [References](#16-references)

## 1. Abstract

This project develops an FPGA-based digital audio synthesizer controlled by human muscle activity measured using surface electromyography (EMG). The proposed system acquires muscle activity from a MyoWare sensor, digitizes the signal using an ADC (onboard XADC under evaluation, external ADC as fallback), processes it in custom SystemVerilog hardware, and converts muscle activation into musical control signals. The synthesizer uses direct digital synthesis (DDS), configurable waveform generation, two independently controlled voices, digital amplitude control, and mixing. An HDMI graphical interface is intended to display waveforms, active synthesizer settings, and muscle-control information in real time.

To investigate audio quality beyond conventional waveform synthesis, the project additionally explores differentiated polynomial waveform (DPW) oscillators, including a hybrid second- and fourth-order sawtooth generator based on published research. The implementation follows a staged verification strategy: establish a functional standalone synthesizer, integrate the mandatory graphical interface, and then introduce EMG control. Most computational operations are intended to execute in FPGA RTL rather than on a general-purpose processor. As of Day 5, the dual-voice DDS synthesizer, per-voice ADSR, saturating mixer and PWM output have passed behavioral verification. The implemented audio subsystem meets its 100 MHz internal timing constraint after inserting a multiplication pipeline register (post-route WNS +1.936 ns), and audible playback on the Urbana board has been demonstrated. HDMI, DPW, EMG integration and quantitative analog measurements remain pending.

## 2. Introduction and objectives

Conventional electronic synthesizers use buttons, keys, and other manual controls to generate and manipulate audio. An EMG-controlled synthesizer instead uses the electrical activity of skeletal muscles as an input, enabling a hands-free and expressive human-machine interface. The FPGA provides a deterministic platform for parallel signal processing, digital oscillator generation, audio processing, and visualization.

The primary engineering objective is to construct a reliable, interactive digital system with independently verifiable hardware modules. The synthesizer is developed first so that its audio functionality can be tested without a connected EMG sensor. This also provides a manual fallback mode for debugging and demonstration. The graphical interface is a core system requirement, not an optional enhancement. Muscle sensing is subsequently integrated as a control layer, allowing the audio datapath to remain largely unchanged.

The project investigates the following design problems:

- Generating stable, programmable audio frequencies using fixed-point DDS.
- Designing a sample-timed audio datapath within a 100 MHz FPGA clock domain.
- Implementing multiple waveforms, independent voices, and controlled mixing without arithmetic overflow.
- Suppressing aliasing in discontinuous waveforms using computationally efficient polynomial techniques.
- Processing noisy EMG data and translating muscle activity into repeatable musical behavior.
- Presenting useful real-time information through an FPGA-based HDMI interface.
- Validating correctness, resource usage, timing closure, and real-world system response.

## 3. System specifications and features

### 3.1 Design parameters

| Parameter | Design value / target | Status |
|---|---|---|
| FPGA | Spartan-7 `xc7s50csga324-1` | Confirmed in Vivado project |
| Board clock | 100 MHz | Confirmed platform specification; final constraints to verify |
| Core clock period | 10 ns | Derived |
| DDS phase accumulator | 32 bits, unsigned | Established design |
| Audio sample | 16 bits, signed two's complement | Established design |
| Voice count | 2 | Integrated; independently gated in simulation |
| Mixer intermediate width | 17 signed bits | Implemented; saturated to signed 16 bits |
| Waveforms | Sine, square, triangle, sawtooth | All four verified in unit and integrated behavioral simulation |
| Current sample-enable divider | 2,000 clock cycles | Baseline hardware configuration |
| Current audio sample rate | 50 kHz (100 MHz / 2,000) | Configured; physical measurement pending |
| Audio output interface | 10-bit PWM, onboard stereo jack | Audible bench playback demonstrated |
| EMG sensor | MyoWare 2.0, RAW and envelope outputs intended | Planned; safety and input range pending |
| ADC | Onboard XADC candidate; external ADC fallback | JSTICK access, conditioning and TA approval pending |
| User interface | Switch controls; HEX and HDMI planned | Temporary bench mapping implemented |
| EMG-to-audio latency | <20 ms | Target, not measured |
| FPGA LUT utilization | <60% | Initial audio synthesis 1.37%; full system pending |
| Core timing closure | 100 MHz | Audio baseline post-route timing passed |

### 3.2 Baseline features

| Feature | Description | Current state |
|---|---|---|
| DDS phase accumulator | Programmable phase increment and sample-enable gating | Verified for increment, wraparound, enable hold and reset |
| Sample timing generator | Produces periodic single-cycle audio sample enables | Verified with divider-4 unit test |
| Single-voice synthesizer | Combines sample timing, DDS and waveform generation | All four baseline waveforms verified in integrated behavioral simulation |
| Manual controls | 88-note LUT, debounced note/waveform switches, two synchronized gate switches | Implemented; exhaustive hardware verification pending |
| Dual-voice synthesis | Independently configurable DDS and ADSR | Integrated regression passed |
| Mixer and amplitude control | Per-voice ADSR and saturating addition | Mixer 12/12 tests passed |
| Physical audio output | 10-bit PWM and onboard reconstruction circuit | PWM 5/5 tests passed; audible hardware playback reported |
| HEX display feedback | Show selected synthesizer parameters | Planned |
| HDMI graphical interface | Real-time waveform and synthesizer state visualization | Required; planned |
| EMG acquisition and processing | ADC acquisition, conditioning, activation detection and control | Planned |
| Manual fallback mode | Operate synth independently of the sensor | Standalone audio demonstrated; full system fallback pending |

### 3.3 Research and optional features

The approved research extension is hybrid DPW2/DPW4 sawtooth synthesis with quantitative aliasing analysis. Per-voice attack, decay, sustain and release (ADSR) envelopes are implemented and verified. Additional filters/effects and more elaborate EMG mappings remain optional. The DPW path must not prevent use of the conventional oscillator as a fallback.

## 4. Hardware and development environment

### 4.1 Hardware

| Component | Purpose | Status |
|---|---|---|
| Real Digital Urbana | Main FPGA development platform | Available |
| MyoWare 2.0 | Surface EMG acquisition | Planned integration |
| ADC | Digitize sensor voltage | Onboard XADC under evaluation; external fallback TBD |
| Audio conversion/output stage | FPGA PWM and Urbana onboard filter/amplifier | Audible wired-headphone playback reported; output voltage and load characterization pending |
| HDMI monitor | Display live graphical interface | Required for demo |
| Oscilloscope, function generator, bench PSU | Independent electrical testing | Available lab equipment |
| Electrodes and leads | EMG acquisition | To be confirmed |

The board contains 16 switches, pushbuttons, LEDs, eight seven-segment digits and an HDMI interface. The FPGA target is explicitly `xc7s50csga324-1`; do not substitute a different part or use a constraint file from another board. Pin locations, I/O standards, supply voltages, ADC input range, and audio electrical requirements must be checked against the actual board and component documentation before integration.

**EMG electrical safety:** Validate the ADC and processing chain with a function generator or other non-body-connected source first. Before attaching electrodes, use a course-approved safe power and isolation arrangement. Do not connect body-attached electrodes to a mains-referenced bench instrument or non-isolated USB/power path. Obtain lab staff approval for the final wiring and test procedure.

### 4.2 Software and tools

- AMD/Xilinx Vivado 2022.2: SystemVerilog simulation (XSim), synthesis, implementation, timing analysis and FPGA programming.
- Visual Studio Code: RTL and testbench source editing.
- Git and GitHub: source control, task tracking, issue discussion and report development.
- Python or MATLAB: planned offline fixed-point reference models, FFT analysis and experimental plots.
- Vitis: available if needed for course-provided interface infrastructure; core signal processing remains RTL-based.

## 5. System architecture

### 5.1 Proposed full-system block diagram

```mermaid
flowchart LR
    EMG["MyoWare EMG sensor"] --> ADC["ADC: XADC candidate / external fallback"]
    ADC --> ACQ["ADC interface"]
    ACQ --> DSP["EMG conditioning / DSP"]
    DSP --> ACT["Activation and intensity detection"]
    ACT --> CTRL["Synth control / mode selection"]
    SW["Switches and buttons"] --> CTRL
    CLK["100 MHz clock / reset"] --> EN["Sample enable generator"]
    EN --> V1["DDS voice 1"]
    EN --> V2["DDS voice 2"]
    CTRL --> V1
    CTRL --> V2
    V1 --> G1["Voice amplitude control"]
    V2 --> G2["Voice amplitude control"]
    CTRL --> G1
    CTRL --> G2
    G1 --> MIX["Signed digital mixer"]
    G2 --> MIX
    MIX --> OUT["Audio output interface"]
    OUT --> SPK["Audio playback"]
    MIX --> VIS["Waveform buffer / graphical renderer"]
    DSP --> VIS
    CTRL --> VIS
    VIS --> HDMI["HDMI display"]
    CTRL --> HEX["HEX display feedback"]
```

*Figure 1. Proposed full-system architecture. The diagram describes intended functional partitioning, not a completed implementation or final pin-level schematic.*

### 5.2 Current dual-voice audio RTL architecture

```mermaid
flowchart TD
    SW["Switch synchronizers / manual_controls"] --> LUT["88-note note_lut"]
    SW --> G["Independent gate synchronizers"]
    LUT --> V1["DDS voice 1 + ADSR"]
    LUT --> V2["DDS voice 2 + ADSR"]
    G --> V1
    G --> V2
    CLK["100 MHz clock / reset"] --> SE["Sample enable: divide by 2000"]
    SE --> V1
    SE --> V2
    V1 --> R1["Registered amplitude product"]
    V2 --> R2["Registered amplitude product"]
    R1 --> MIX["17-bit sum / 16-bit saturation"]
    R2 --> MIX
    MIX --> PWM["10-bit PWM"]
    PWM --> JACK["Urbana audio jack L/R"]
```

*Figure 2. Day 5 audio subsystem. The board wrapper is `urbana_audio_top`; the internal core is `synth_top`. Both stereo channels carry the same mono mix.*

### 5.3 Data flow and clocking

The core audio path uses a single 100 MHz clock with a periodic sample-enable signal. The sample enable is a clock enable, not a new fabric-generated clock. DDS phase advances at audio sample instants while the FPGA continues operating at its system clock. This simplifies timing analysis and allows future audio arithmetic to be scheduled across system-clock cycles if required.

The HDMI subsystem may require separate pixel and serializer clocks according to the selected video infrastructure. These are not part of the single-clock audio-core assumption. Any audio-to-video or ADC-to-core clock-domain crossings must be explicitly designed and verified using appropriate synchronizers, handshakes or buffering.

## 6. RTL design and theory of operation

### 6.1 Sample-enable generator

The sample-enable generator divides the system clock into periodic audio-update events. A counter increments every system-clock cycle and generates a single-cycle `sample_en` pulse at its terminal count. The counter then returns to zero. Reset clears the counter and inhibits sample events.

For an integer divider N:

```math
f_s = \frac{f_{clk}}{N}, \qquad T_s = N T_{clk}
```

In the current provisional configuration, N = 2,000 and the 100 MHz clock produces a 50 kHz sample-enable rate (20 microseconds between pulses). The reduced-divider unit test uses N = 4 to make verification easy. If the final audio hardware requires a different sample rate, the divider or timing architecture and DDS tuning words must be updated together. Not every sample rate is an integer divisor of 100 MHz.

### 6.2 Phase accumulator and direct digital synthesis

The 32-bit unsigned phase accumulator represents one waveform cycle over the range 0 to 2^32 - 1. At each enabled audio sample, the accumulator adds a programmable phase increment. Natural binary overflow implements wraparound. When the sample enable is deasserted, the phase remains unchanged; reset initializes the phase.

```math
P[n] = (P[n-1] + \Delta P) \bmod 2^{32}
```

The oscillator frequency is determined by the phase increment and actual sample rate:

```math
f_{out} = \frac{\Delta P}{2^{32}} f_s
```

```math
\Delta P = \operatorname{round}\left(\frac{f_{out}}{f_s}2^{32}\right)
```

For the provisional 50 kHz sample rate, a 440 Hz note requires a tuning word of approximately 37,795,712. The nominal note period is approximately 2.273 ms. A 10 ms simulation should therefore contain approximately 4.4 cycles. These are theoretical predictions for comparison with the waveform, not cursor measurements.

An early phase-accumulator unit test used `32'h40000000`, corresponding to a quarter-cycle phase step. With the enable asserted, the expected phase sequence is `00000000`, `40000000`, `80000000`, `C0000000`, and `00000000` after wraparound. Additional tests should cover zero increment, arbitrary increments, reset and sample-enable gaps.

### 6.3 Waveform generation

The waveform generator maps phase to signed 16-bit amplitude samples. The four intended baseline waveforms are:

| Waveform | Principle |
|---|---|
| Sine | Approximate a sinusoidal phase-to-amplitude mapping using the committed RTL method |
| Square | Select high or low amplitude based on phase position |
| Triangle | Generate ascending and descending linear ramps |
| Sawtooth | Generate a linear ramp with periodic discontinuity |

All waveform output samples use two's-complement representation, with a nominal signed range of -32,768 through 32,767. The exact selector encoding, scaling, lookup table or approximation method, and pipeline latency must be documented from the actual implementation. The waveform selector encoding verified on November 14 is `00` = sine, `01` = square, `10` = triangle, and `11` = sawtooth. The extended top-level testbench exercises all four modes sequentially.

Conventional square and sawtooth waveforms contain high harmonics that can exceed Nyquist frequency and fold into the audible band. This motivates the research extension described in Section 7.

### 6.4 DDS oscillator integration

The `dds_oscillator` module combines the phase accumulator and waveform generator. It accepts a sample enable, 32-bit tuning word and two-bit waveform selection and produces a signed 16-bit audio sample. This hierarchy isolates phase generation from the waveform mapping and supports independent unit tests as well as future waveform replacements.

The `synth_top` module combines the shared sample-enable generator, two `synth_voice` instances and the saturating mixer. The original single-voice test remains historical evidence. The board wrapper is `urbana_audio_top`.

### 6.5 Musical controls and dual-voice synthesis

`manual_controls` synchronizes and debounces the nine note/waveform switches. The 88-entry `note_lut` uses tuning words for the configured 50 kHz sample rate. Index 48 corresponds to nominal A4 (440 Hz). The two core voices accept independent tuning words, waveform selections and gates. The manual bench wrapper deliberately shares the note/waveform selection and sets voice 2 one octave above voice 1.

| Switch | Bench function |
|---|---|
| SW0–6 | Note index (0–87; out-of-range LUT defaults to index 0) |
| SW7–8 | Waveform: 00 sine, 01 square, 10 triangle, 11 sawtooth |
| SW9 | Voice 1 gate |
| SW10 | Voice 2 gate |
| SW11–15 | Unused |

Gate switches use two-stage synchronization but are not separately debounced. The manual mapping is temporary; independent note selection and final user interface are future work.

#### Per-voice ADSR and amplitude arithmetic

The FSM states are IDLE, ATTACK, DECAY, SUSTAIN and RELEASE. A high gate starts attack; a low gate initiates release. Retriggering during release attacks from the current gain. Gain is unsigned 16-bit, with unity = 32768 and sustain = 16384. Default attack/decay/release steps are 64/16/16 per sample. At 50 kHz the nominal full attack is 10.24 ms, decay to sustain is 20.48 ms, and release from sustain is 20.48 ms, excluding state-transition overhead.

Each DDS sample is signed 16-bit. The zero-extended gain is converted to signed 17-bit, multiplied into a signed 33-bit product, and arithmetically shifted right by 15. The product is registered on every 100 MHz clock with synchronous reset. This adds one 10 ns clock cycle to the amplitude datapath and breaks the critical path without changing the gain scale or nominal audio sample rate. Both voices use the same pipeline latency.

### 6.6 Digital mixing

A signed 17-bit sum represents the complete two-voice range of −65,536 to +65,534. Both operands are sign-extended before addition; the output clamps to −32,768 or +32,767 instead of wrapping around. Saturating addition preserves individual voice amplitude but can clip when loud voices overlap. No master volume or automatic headroom management is implemented yet.

### 6.7 Audio output

The signed sample is converted to offset binary by XOR with 16'h8000, then its upper ten bits determine PWM duty. A 10-bit free-running counter generates a nominal 97.65625 kHz carrier from the 100 MHz clock. Duty is latched only at counter wrap. Signed zero maps to 50% duty. The 50 kHz audio-update and PWM periods are not phase-locked on a one-to-one basis; spectral effects and analog response remain to be measured.

The board-level `urbana_audio_top` sends identical PWM to left and right audio pins B13/B14 (LVCMOS33). The Urbana onboard audio filter/amplifier reconstructs the signal. Clock N15 is constrained to 10 ns; reset J2 and switch pins follow the lab XDC. The board-specific file is `urbana_audio.xdc`. The first hardware playback was successful without the proposed temporary digital attenuation. No external power amplifier is required for the onboard jack; powered monitors are an optional bench playback device. Output amplitude and compatible load still require characterization.

### 6.8 EMG acquisition and digital processing (planned)

The MyoWare sensor measures surface muscle activity. RAW and envelope outputs are intended for acquisition. The onboard XADC through the JSTICK analog header is the candidate path (HORZ/VAUX1 and VERT/VAUX15 are provisional); actual board access, analog range/conditioning and TA approval are required. An external ADC remains a fallback. Raw EMG normally requires conditioning before it is suitable for control. The intended processing chain is:

```text
ADC samples -> offset handling / digital conditioning
            -> rectification or magnitude estimation
            -> smoothing / envelope estimation
            -> threshold and activation detection
            -> normalized muscle-control value
            -> synthesizer control
```

Filter choice, coefficients, word lengths, ADC resolution, acquisition rate, threshold/hysteresis and calibration procedure remain open engineering decisions. The sensor's envelope output may also be evaluated as an acquisition/debug reference, but the final configuration must be recorded. The baseline musical behavior is relaxed muscle = silence and contracted muscle = sound, with activation intensity intended to control a musical parameter such as amplitude. Other mappings are secondary.

### 6.9 HDMI and display interface (planned)

The HDMI interface is a required subsystem. It will visualize the synthesized waveform and active controls, and eventually the EMG signal or processed activation. Prior ECE 385 HDMI lab infrastructure may be reused where permitted; reused code/IP and original modifications will be identified. The teammate has been assigned ownership of the graphical subsystem: target 1280 × 720 at 60 Hz with a 640 × 480 fallback and 1080p feasibility as a stretch investigation. These modes are design targets, not demonstrated capabilities of the integrated project. Video timing, clocks, waveform buffering, graphics and CDC must be verified with the Lab 7 infrastructure. The teammate develops RTL/testbenches independently; Vivado integration and hardware tests run on the available workstation. The HEX displays will provide supplementary local control feedback.

## 7. Research extension: alias-suppressed waveform synthesis

### 7.1 Motivation and literature

The approved project extension investigates the paper *Alias-Suppressed Oscillators Based on Differentiated Polynomial Waveforms* by Vesa Välimäki, Juhan Nam, Julius O. Smith and Jonathan S. Abel (2010). Conventional discrete-time sawtooth synthesis creates harmonics that may exceed the Nyquist frequency, causing aliasing. DPW methods instead form a polynomial of a periodic ramp and apply discrete differentiation to obtain a waveform with reduced aliasing.

### 7.2 DPW2 and DPW4

In a general DPW implementation, a polynomial waveform p[n] is generated from normalized oscillator phase and differentiated. The second-order path uses a first finite difference; the fourth-order path uses a third finite difference.

```math
D_2[n] = p_2[n]-p_2[n-1]
```

```math
D_4[n] = p_4[n]-3p_4[n-1]+3p_4[n-2]-p_4[n-3]
```

Each path additionally needs frequency-dependent normalization and defined fixed-point scaling. The precise polynomials and normalization factors must be taken from the reference paper and confirmed in a software reference model before RTL implementation. These equations alone are not a complete oscillator implementation.

The hybrid structure investigated in the paper's Figure 16 uses the lower-order path at lower frequencies and the higher-order path at higher frequencies. The initial research plan uses approximately 500 Hz as a candidate transition region, subject to verification against the reference design and fixed-point analysis. Higher-order differentiation introduces precision and cancellation concerns at low frequencies; the hybrid architecture is intended to balance audio quality, numerical behavior and hardware cost.

### 7.3 Proposed FPGA implementation

```mermaid
flowchart LR
    PH["DDS phase / normalized ramp"] --> P2["Second-order polynomial"]
    PH --> P4["Fourth-order polynomial"]
    P2 --> D2["First difference"]
    P4 --> D4["Third difference"]
    D2 --> N2["Frequency-dependent scaling"]
    D4 --> N4["Frequency-dependent scaling"]
    N2 --> AL["Latency alignment"]
    N4 --> AL
    AL --> BL["Frequency-dependent blend / selection"]
    PH --> NAIVE["Conventional sawtooth"]
    BL --> MUX["Waveform mode selection"]
    NAIVE --> MUX
    MUX --> S["Signed 16-bit audio sample"]
```

*Figure 3. Proposed hybrid DPW sawtooth datapath. The precise implementation and blend function remain under development.*

The investigation will include polynomial evaluation using fixed-point arithmetic, delay registers for differencing, frequency-dependent gain, latency alignment, crossover blending and output quantization. Intermediate word lengths, DSP usage, overflow bounds, startup transients and the zero-frequency case must be addressed. The conventional waveform path remains available during development.

### 7.4 Research verification plan

| Experiment | Comparison | Metric / evidence |
|---|---|---|
| Reference-model validation | Floating-point DPW2, DPW4 and hybrid | Time-domain waveform and frequency response |
| Fixed-point validation | Floating-point versus quantized implementation | Maximum/RMS error and overflow behavior |
| Aliasing comparison | Naive sawtooth versus DPW2, DPW4 and hybrid | FFT and consistently defined alias-energy metric |
| Frequency sweep | Low, crossover-region and high notes | Spectral behavior, amplitude and continuity |
| RTL cross-check | SystemVerilog output versus fixed-point model | Sample-by-sample agreement after latency alignment |
| Hardware cost | Conventional versus DPW design | LUT, FF, DSP, BRAM, timing and pipeline latency |

For reproducibility, record sample rate, actual oscillator frequency, FFT length, window, normalization, transient-discard interval and alias-measurement definition. No alias-reduction figure is claimed until the experiment is run.

## 8. Module descriptions and interfaces

### 8.1 Current source modules

| Source file | Function | Day 5 status |
|---|---|---|
| `rtl/phase_accumulator.sv` | 32-bit modulo phase accumulation | Verified |
| `rtl/waveform_generator.sv` / `sine_lut.sv` | Phase-to-signed-audio mapping | Verified baseline |
| `rtl/dds_oscillator.sv` | Phase and waveform integration | Verified |
| `rtl/sample_enable_generator.sv` | Periodic clock enable | Verified |
| `rtl/manual_controls.sv` / `note_lut.sv` | Debounced note/waveform selection and 88 tuning words | Integrated |
| `rtl/adsr_envelope.sv` | Five-state gain envelope | Verified |
| `rtl/synth_voice.sv` | DDS, ADSR and registered amplitude product | Integrated regression passed |
| `rtl/audio_mixer.sv` | Signed saturating two-voice mixer | 12/12 tests passed |
| `rtl/synth_top.sv` | Shared sample enable, two voices and mixer | Integrated regression passed |
| `rtl/audio_pwm.sv` | 10-bit PWM | 5/5 tests passed |
| `rtl/manual_synth_top.sv` | Switch controls, gates and PWM | Integrated for hardware |
| `rtl/urbana_audio_top.sv` | Physical board wrapper | Bitstream generated; playback reported |

Paths are relative to the local FPGA project; committed Day 5 source and evidence updates are pending at the time of this README revision.

### 8.2 Current interface contracts

**`synth_top`**

| Port / parameter | Direction | Width | Function |
|---|---|---|---|
| `CYCLES_PER_SAMPLE` | Parameter | Integer | Default 2000 |
| `clk`, `rst` | Input | 1 each | 100 MHz clock, active-high reset |
| `gate1`, `gate2` | Input | 1 each | Independent note gates |
| `phase_inc1`, `phase_inc2` | Input | 32 each | Unsigned tuning words |
| `waveform_sel1`, `waveform_sel2` | Input | 2 each | Independent waveform selection |
| `sample_en` | Output | 1 | DDS/ADSR update enable |
| `voice1_sample`, `voice2_sample` | Output | 16 signed each | Registered-product scaled voices |
| `mixed_sample` | Output | 16 signed | Saturating mix |

**Additional interfaces:** `adsr_envelope(clk,rst,sample_en,gate,gain)`; `synth_voice(clk,rst,sample_en,gate,phase_inc,waveform_sel,audio_sample)`; `audio_mixer(voice1_sample,voice2_sample,mixed_sample)`; `audio_pwm(clk,rst,audio_sample,pwm_out)`; `urbana_audio_top(clk,reset,sw_i[15:0],audio_l,audio_r)`. For future graphics, capture audio samples after the one-clock product latency; synchronize or buffer transfers into the pixel domain. Do not assume `sample_en` itself indicates a newly registered product on the same edge.

**`dds_oscillator`**

| Port | Direction | Width | Function |
|---|---|---|---|
| `clk` | Input | 1 | System clock |
| `rst` | Input | 1 | Active-high reset |
| `sample_en` | Input | 1 | Phase-update enable |
| `phase_inc` | Input | 32 | DDS tuning word |
| `waveform_sel` | Input | 2 | Waveform selection |
| `audio_sample` | Output | 16, signed | Generated audio sample |

**`sample_enable_generator`**

| Port / parameter | Direction | Width | Function |
|---|---|---|---|
| `CYCLES_PER_SAMPLE` | Parameter | Integer | Number of core-clock cycles per sample |
| `clk` | Input | 1 | System clock |
| `rst` | Input | 1 | Active-high reset |
| `sample_en` | Output | 1 | Single-cycle enable at terminal count |

The sample-enable counter width is derived from the divider parameter using `$clog2`. The current tested configurations are 4 and 2000; confirm parameter handling before using special cases such as a divider of 1. Reset timing, lower-level port names, waveform selector encoding, and sample latency should be finalized against the committed source. Do not treat unverified naming as a frozen interface.

### 8.3 Proposed additional modules

| Functional block | Responsibility | Interface decisions pending |
|---|---|---|
| EMG/manual control arbitration | Select sensor or manual musical controls | Final mapping, synchronization, calibration |
| DPW waveform engine | Polynomial, differences, scaling and blending | Pipeline and word lengths |
| ADC interface | Capture digitized EMG samples | ADC selection, protocol, rate and resolution |
| EMG processing | Conditioning, envelope and activation detection | Filter coefficients, data widths, thresholds |
| HDMI renderer | Waveform display and status graphics | Video mode, buffers, clock domains |

### 8.4 Shared design conventions

- Core audio clock: 100 MHz; synchronous sample updates via `sample_en`.
- Reset signal: active high (`rst`); check reset semantics of each block in source.
- DDS tuning word and phase: unsigned 32-bit; audio samples: signed 16-bit.
- Mixer intermediate: at least signed 17-bit for two voices.
- Changes to ports, data formats, waveform encodings, clocking, reset behavior, or pin assignments require a README update and teammate notification.
- Final FSM state diagrams, per-module port tables, and timing diagrams should be added for stateful control, acquisition and audio protocols as implemented.

## 9. Verification methodology and simulation results

### 9.1 Methodology

Verification proceeds from isolated modules to integrated subsystems. Behavioral simulation checks logical correctness using deterministic stimulus. Synthesis and implementation then assess mapping, timing and physical constraints. Hardware testing independently validates electrical behavior and system-level performance. A screenshot is supporting evidence, not a substitute for a reproducible testbench, expected result, and recorded outcome.

Each experiment should record source commit, simulation top, Vivado version, parameters, stimulus, expected response, measured response, and pass/fail status. Use signed decimal or analog display for audio, hexadecimal for phase, and binary for one-bit control signals. Label waveform cursors and retain time units.

### 9.2 Current simulation record

The original five testbench stages were exercised on November 14. Day 5 adds ADSR, mixer, dual-voice and PWM tests in Vivado behavioral simulation. Day 5 mixer/PWM/integrated pass messages were confirmed by the operator; raw logs and screenshots remain to be committed.

| ID | Simulation | Stimulus / expected result | Result |
|---|---|---|---|
| SIM-01 | Phase accumulator | Quarter-cycle increment; advance, wrap, hold, reset | Pass |
| SIM-02 | DDS oscillator | Four waveform modes, tuning-word change and enable hold | Baseline pass; final reset not fully visible |
| SIM-03 | Sample-enable generator | Divider 4; 10 ns pulses every 40 ns; reset suppression | Pass |
| SIM-04 | Integrated single-voice synthesizer | Divider 2000; nominal 440 Hz sine and all four waveforms | Baseline pass |
| SIM-05 | Waveform generator | Sweep phase for each waveform selection | Pass |
| SIM-06 | ADSR envelope | Attack/decay/sustain/release, early release, enable hold, reset | Visual and cursor checks passed |
| SIM-07 | Audio mixer | 12 signed addition, saturation, boundary and silence cases | 12/12 passed |
| SIM-08 | Integrated dual voice | Independent gates, sine/square, amplitude scaling, saturation, reset; divider 4 | Passed before and after pipeline change |
| SIM-09 | PWM | 0, 256, 512, 768, 1023 high cycles per 1024 | 5/5 passed |

### 9.3 SIM-01: Phase accumulator

**Purpose:** Verify the basic modulo accumulator independently from waveform generation.

![SIM-01: Phase accumulator timing](docs/simulations/phase_accumulator.png)

*Figure 4. Phase accumulator wraparound, disabled interval and reset.*

| Measurement | Expected | Observed |
|---|---|---|
| Phase increment | `0x40000000` | `0x40000000` per enabled clock |
| Wrap sequence | 0, quarter, half, three-quarter, 0 | `00000000`, `40000000`, `80000000`, `C0000000`, `00000000` |
| Disabled phase change | 0 | Phase holds at `C0000000` |
| Phase after reset | 0 | `00000000` |

### 9.4 SIM-02 and SIM-05: DDS and waveform verification

The standalone waveform generator and integrated DDS oscillator were tested with all four selector values. The DDS testbench uses an initial tuning word of `32'h01000000`, followed by `32'h02000000` to test frequency doubling. These correspond to 256 and 128 enabled samples per phase cycle. Its accelerated stimulus is not the final audio sample cadence.

![SIM-05: Waveform generator](docs/simulations/waveform_generator.png)

*Figure 5. Standalone waveform generator with all four selector values.*

![SIM-02: DDS oscillator](docs/simulations/dds_oscillator.png)

*Figure 6. DDS waveform selection, tuning-word change and enable hold.*

| Test | Expected | Observed |
|---|---|---|
| Sine (00) | Periodic sinusoidal approximation | Correct shape |
| Square (01) | Two-level periodic waveform | `0x7FFF` and `0x8000` verified in standalone digital display |
| Triangle (10) | Alternating ascending/descending ramp | Correct shape |
| Sawtooth (11) | Ramp with wrap discontinuity | Correct conventional sawtooth |
| Frequency change | 2:1 frequency ratio | Waveform period approximately halves |
| Enable deasserted | Phase holds; audio stable with unchanged controls | Audio remains constant |
| DDS final reset | Phase initializes to zero | Not fully visible in captured DDS waveform; separate confirmation pending |

Vivado analog waveform display can interpolate between changes in the square-wave output, making it appear triangular. Digital display is used to verify the actual two-level output. The current sawtooth is conventional, not the planned DPW extension.

### 9.5 SIM-03: Sample-enable generator

The reduced-divider testbench uses `CYCLES_PER_SAMPLE = 4` at a 100 MHz clock.

![SIM-03: Sample enable timing](docs/simulations/sample_enable_generator.png)

*Figure 10. Reduced-divider unit simulation.*

| Measurement | Expected | Observed |
|---|---|---|
| Clock period | 10 ns | 10 ns |
| Pulse interval | 40 ns | 40 ns |
| Pulse width | 10 ns | 10 ns |
| Reset suppression | Output low during reset | Output low |

The above values are read from the displayed simulation timing. The full divider-2000 pulse spacing and width still require a dedicated zoomed capture. The actual assertion/console transcript has not been archived.

### 9.6 SIM-04: Integrated single-voice synthesis

| Parameter | Simulation setting |
|---|---|
| Simulation top | `synth_top_tb` |
| Design under test | `synth_top` |
| System clock | 100 MHz |
| `CYCLES_PER_SAMPLE` | 2000 |
| Provisional sample rate | 50 kHz |
| `phase_inc` | `32'd37795712` |
| Original sine-only run | 10 ms |
| Extended run | 40 ms, four 10 ms waveform intervals |

![SIM-04: Nominal 440 Hz sine](docs/simulations/synth_top_440Hz.png)

*Figure 11. Integrated nominal 440 Hz sine output over 10 ms.*

![SIM-04: All integrated waveforms](docs/simulations/synth_top_all_waveforms.png)

*Figure 12. Extended simulation showing sine (0–10 ms), square (10–20 ms), triangle (20–30 ms), and sawtooth (30–40 ms). Phase continues across selector changes.*

| Measurement or test | Expected | Observed |
|---|---|---|
| Sample-enable period | 20 us | Periodic enables visible; precise zoom pending |
| Sample-enable pulse width | 10 ns | Dedicated zoom pending |
| Audio waveform period | Approximately 2.273 ms | Approximately 2.3 ms visually |
| Audio frequency | Approximately 440 Hz | Consistent with nominal 440 Hz; cursor measurement pending |
| Cycles over 10 ms | Approximately 4.4 | Approximately 4.4 cycles |
| Sine, triangle, sawtooth | Correct waveform shapes | Pass |
| Square | +32767 and -32768 | Pass, separately confirmed by the team in digital display |
| Waveform switching | Correct selected mode | All four modes demonstrated |

Calculate a precision frequency measurement using cursor separation over K complete periods: `f_meas = K / delta_t`. Calculate percentage frequency error using `100 * abs(f_meas - f_target) / f_target`. These behavioral tests do not establish hardware audio playback, post-route timing closure, or DPW alias suppression.

### 9.7 Additional verification matrix

| Test | Expected behavior | Status |
|---|---|---|
| Zero and maximum tuning word | Defined modulo behavior; distinguish valid musical frequency range from stress test | Planned |
| Rapid waveform or note selection | Defined transition without invalid output | Planned |
| Gain and mixer arithmetic extremes | No unintended overflow or sign errors | Mixer passed; integrated gain checks passed |
| DPW startup and reset | Defined delay-line initialization, no invalid division | Planned |
| DPW fixed-point reference comparison | Agreement after pipeline alignment | Planned |
| ADC protocol test | Correct frame/bit order, valid-sample timing | Planned |
| EMG threshold boundary | Repeatable activation, controlled hysteresis if implemented | Planned |
| HDMI display and clock crossing | Stable display, no incoherent waveform data | Planned |
| Full system fallback | Manual operation works without EMG sensor | Standalone audio demonstrated; full system pending |

## 10. FPGA implementation and design statistics

### 10.1 Implementation procedure

Vivado 2022.2 targets `xc7s50csga324-1`. The Day 5 board-level design top is `urbana_audio_top`; clock constraint is `create_clock -period 10.000 [get_ports clk]`. Synthesis, implementation, DRC and bitstream generation succeeded after fixing the PWM port mismatch and pipelining the multiplier. The report below distinguishes initial unpipelined utilization from final pipelined timing; final resource counts must be re-exported.

### 10.2 Utilization and timing table

| Resource | Initial unpipelined post-synthesis | Utilization |
|---|---:|---:|
| LUTs | 445 / 32,600 | 1.37% |
| Flip-flops | 202 / 65,200 | 0.31% |
| BRAM tiles | 0.5 / 75 (1 RAMB18E1) | 0.67% |
| DSP48E1 | 2 / 120 | 1.67% |
| Bonded I/O | 15 / 210 | 7.14% |
| Global clock buffers | 1 / 32 | 3.13% |

No latches or black boxes were reported. The final pipelined utilization and complete HDMI/EMG/DPW resource use have not yet been recorded.

| Timing metric | Unpipelined post-synthesis | Unpipelined post-route | Pipelined post-route |
|---|---:|---:|---:|
| Clock period | 10 ns | 10 ns | 10 ns |
| WNS | −2.642 ns | −1.769 ns | +1.936 ns |
| TNS | −26.418 ns | −16.729 ns | 0 ns |
| Setup failing endpoints | 10 | 10 | 0 |
| WHS | +0.007 ns | +0.122 ns | +0.122 ns |
| THS | 0 ns | 0 ns | 0 ns |
| Hold failing endpoints | 0 | 0 | 0 |
| Worst datapath delay | 12.490 ns | 11.718 ns | Not recorded |

The initial critical path traversed waveform selection, DSP48 multiplication, carry-chain mixer/saturation and the PWM duty register. Placement/routing improved but did not close timing. Registering the multiplier product in both voices improved post-route WNS by 3.705 ns with one additional core clock of latency. Functional regression passed after adjusting the testbench sampling point. No clock constraint was relaxed.

Post-pipeline internal timing passes with zero unconstrained internal endpoints. The timing report still lists 12 inputs without input delay (asynchronous controls/reset) and two outputs without output delay (PWM to analog circuitry). Review these interface-specific warnings rather than inventing synchronous I/O delays. DRC found zero errors and two DPIP-1 advisory warnings for unregistered DSP inputs. Bitstream generation finished with zero errors, zero critical warnings and two warnings. Additional DSP input pipelining is an available optimization but is not required for the current internal timing target.

<!--
![Synthesized design schematic](docs/figures/impl_01_synthesized_schematic.png)
![Core utilization](docs/figures/impl_02_core_utilization.png)
![Final timing summary](docs/figures/impl_03_final_timing.png)
-->

*Figures 13–15 (reserved). Vivado design implementation evidence.*

Raw reports should be retained under `docs/reports/`, including separate files for core-only and final-design reports. Timing figures must state whether they are post-synthesis or post-route and whether the design was constrained.

## 11. Hardware testing and experimental results

### 11.1 Staged hardware bring-up

1. Verify board and clock/pin constraints, then establish a safe audio output path using known digital test samples.
2. Demonstrate a single note and measure output frequency with an oscilloscope or suitable capture method.
3. Verify manual controls, independent voices, mixing, amplitude behavior and audio playback.
4. Integrate HDMI display and verify waveform/status updates while the synthesizer runs.
5. Validate ADC and EMG processing using known non-body-connected electrical inputs.
6. Integrate the sensor using approved electrical safety procedures and calibrate relaxed/contracted behavior.
7. Measure end-to-end responsiveness, spectral behavior, and repeatability; rehearse fallback and final demonstration.

### 11.2 Day 5 hardware results and final performance targets

The first `urbana_audio_top.bit` was generated and programmed on November 15. The operator reported successful audible playback during the USB-powered, electrode-free bench session. This is qualitative confirmation only; exact headphone load, analog voltage, measured frequency, noise/distortion and every individual switch/waveform case are not yet documented. No EMG body-connected test was performed.

| Measurement | Target / method | Measured result |
|---|---|---|
| Audio output frequency | Compare measured note against programmed frequency | Pending |
| Audio sample rate | Confirm selected interface rate | Configured 50 kHz; physical measurement pending |
| Dual-voice operation | Simultaneous independent voices | Integrated simulation passed; individual hardware checks pending |
| Waveform selection | Four baseline waveforms | Simulation verified; exhaustive hardware check pending |
| Audio clipping | Check full-scale and combined inputs | Digital saturation verified; analog clipping pending |
| DPW alias suppression | Compare normalized spectra with naive sawtooth | Pending |
| HDMI visualization | Stable live waveform and settings | Pending |
| EMG activation | Repeated relaxed/contracted trials | Pending |
| EMG-to-audio latency | <20 ms target; define trigger and output event | Pending |
| LUT utilization | <60% target | Initial audio design 1.37%; final system pending |
| FPGA timing closure | 100 MHz audio core | Pipelined audio baseline WNS +1.936 ns; final system pending |

Archive oscilloscope traces, FFT plots, signal capture data, circuit photographs, final hardware wiring diagrams, and demonstration screenshots or video links. Record the measurement setup, instrument settings and commit for each result. Avoid storing personally identifying EMG data or participant images without appropriate consent.

## 12. Design challenges and engineering decisions

| Issue / decision | Rationale / resolution | Current status |
|---|---|---|
| Audio-first development | Separates synthesizer functionality from sensor acquisition and improves debugging reliability | Adopted |
| Single core clock and sample enable | Avoids unnecessary internally generated audio clocks | Adopted |
| 32-bit DDS phase | Provides fine frequency resolution with simple modulo arithmetic | Adopted |
| Signed 16-bit samples | Standardized internal representation for waveform processing and mixing | Adopted |
| 17-bit mixer intermediate | Prevents immediate overflow; saturates to 16 bits | Implemented and verified |
| Vivado source/testbench naming issue | DDS simulation initially failed elaboration due to module/source association; simulation setup corrected | Resolved |
| VS Code/Vivado duplicate source path | Edited testbench was not the file referenced by Vivado; corrected the workspace to the active project folder | Resolved; extended simulation runs for 40 ms |
| 50 kHz audio sample rate | Divider 2000; PWM carrier independently runs at 97.65625 kHz | Baseline implemented; measured analog performance pending |
| Setup timing violation | Initial post-route WNS −1.769 ns; registered DSP multiplication result | Resolved: +1.936 ns WNS; 10 ns extra latency |
| PWM port mismatch | Removed nonexistent sample_en connection from PWM instance | Resolved |
| DSP input pipeline advisory | Two DPIP-1 warnings; internal timing passes with output register | Documented; further optimization optional |
| Manual stereo output | Same mono PWM drives both jack channels | Implemented; no master attenuation |
| Aliasing in discontinuous waveforms | Investigate DPW2/DPW4 while retaining conventional generator | Approved; implementation pending |
| HDMI integration | Mandatory graphical interface; isolate video-specific clocking | Open |
| EMG signal noise and variability | Plan digital conditioning, calibration and threshold control | Open |

For significant bugs, open a GitHub issue with the failing stimulus, waveform/log, expected behavior, diagnosis, fix commit and regression test. Document unsuccessful engineering approaches when they materially explain the final design.

## 13. Development progress and milestones

### 13.1 Engineering log

| Date | Work performed | Evidence / next action |
|---|---|---|
| Nov 9 | Initial project proposal developed/submitted | Preserve submitted proposal and professor feedback privately as permitted |
| Nov 10 | Vivado project created; source directories and core numerical formats established; initial phase-accumulator work | Commit original RTL and testbench |
| Nov 11–12 | RTL editing workflow established; phase-accumulator testing and basic DDS integration | Archive SIM-01/SIM-02 |
| Nov 12 | Professor feedback addressed; hybrid DPW research extension approved | Preserve updated proposal and reference paper citation |
| Nov 13 | DDS simulation source naming issue resolved; sample-enable generator and single-voice `synth_top` integrated; nominal 440 Hz behavioral simulation run | Archive SIM-03/SIM-04 and measure waveform cursors |
| Nov 14 | Established repository; verified baseline phase, sample timing, waveform generation, DDS and integrated single-voice synthesis; extended testbench to 40 ms and resolved VS Code/Vivado duplicate-source path issue; implemented 88-note LUT and manual controls | Six simulation screenshots collected; precise frequency/timing measurements pending |
| Nov 15 (Day 5) | Implemented ADSR, dual voices, signed saturation, PWM, manual wrapper and board constraints; passed mixer/PWM/integrated tests; diagnosed setup failure and achieved timing closure through pipelining; generated first bitstream and heard physical audio | WNS −1.769 to +1.936 ns; DRC 0 errors; audible playback reported; archive source, reports, screenshots and demo evidence |

### 13.2 Planned milestones

| Milestone | Target date / period | Deliverable |
|---|---|---|
| Mid-project checkpoint | Nov 20 | Demonstrable synthesizer progress and documented evidence |
| DPW reference/fixed-point design | Nov 21–24 | Model and numerical architecture |
| DPW RTL and unit verification | Nov 25–29 | Tested waveform datapath |
| Research / synth integration | Nov 30–Dec 4 | Integrated waveform design; graphical and audio progress |
| EMG and final system integration | Dec 5–11 | Full demonstration and measured system behavior |
| Final hardware demo | Dec 11 | Functional system, including required graphical interface |
| Final written report | Dec 16 | Final results, figures, source documentation and reflection |

These dates reflect the working project plan; use the course's official schedule if it changes. Baseline audio, controls and mandatory graphical interface work must proceed in parallel with the research schedule rather than being deferred until the DPW extension is finished.

### 13.3 Completion checklist

- [x] Define architecture and numerical conventions.
- [x] Create Vivado project and organize RTL/testbenches.
- [x] Develop foundational DDS, sample-enable and single-voice integration.
- [x] Adopt professor-approved DPW research direction.
- [x] Verify all four baseline waveforms through the integrated single-voice synthesizer.
- [x] Collect six simulation screenshots locally.
- [ ] Archive screenshots and revised testbench in GitHub; quantify the 440 Hz test with cursors.
- [ ] Commit reproducible RTL and testbenches.
- [x] Establish baseline audio hardware and physical pin constraints.
- [x] Complete manual controls, second voice, ADSR and mixer.
- [x] Verify PWM and integrated dual-voice simulation.
- [x] Achieve 100 MHz internal timing closure and generate first bitstream.
- [x] Demonstrate audible audio output on hardware.
- [ ] Measure actual output frequency, amplitude, analog clipping and all control cases.
- [ ] Implement and verify mandatory HDMI interface and HEX feedback.
- [ ] Implement and characterize hybrid DPW waveform synthesis.
- [ ] Finalize ADC and EMG processing.
- [ ] Integrate and verify muscle-controlled operation.
- [ ] Record final utilization, timing, hardware performance and demo evidence.
- [ ] Finalize report and confirm both team members can explain and reproduce the design.

## 14. Repository organization and reproduction

### 14.1 Recommended repository structure

```text
FPGA_Synthesizer/
├── README.md
├── .gitignore
├── rtl/                     # Synthesizable SystemVerilog
├── tb/                      # Simulation testbenches
├── constraints/             # Board and timing XDC files
├── scripts/                 # Optional Vivado recreation and analysis scripts
├── models/                  # DPW / fixed-point reference models
└── docs/
    ├── simulations/         # Day 4 behavioral simulation screenshots
    ├── figures/             # Additional diagrams and hardware photographs
    ├── reports/             # Vivado reports and simulation transcripts
    ├── data/                # Numeric sample captures and FFT/measurement data
    └── decisions/           # Interface and hardware selection records
```

The tree is a recommended organization, not a claim that every directory already exists. Preserve the actual source paths or update Vivado references when reorganizing. Do not commit entire generated Vivado project caches or simulation working directories. Keep the sources, constraints, testbenches, and any IP configuration and initialization files necessary to reproduce the design. A relative-path Vivado project recreation Tcl script should eventually be included; a `.xpr` alone may not be portable. Add required course-provided IP only when redistribution is authorized.

### 14.2 Reproducing current behavioral simulation

1. Clone the repository and open the actual RTL workspace in VS Code.
2. In Vivado 2022.2, open the existing project or create an RTL project with part `xc7s50csga324-1`.
3. Add files in `rtl/` as Design Sources and `tb/` as Simulation Sources. Retain the SystemVerilog file type.
4. Set `synth_top` as the current **design** top for integrated core synthesis; select the desired testbench as the **simulation** top.
5. Update compile order. Check that the referenced RTL hierarchy appears and no source is missing.
6. Run behavioral simulation and compare results with Section 9. The current dual-voice `synth_top_tb` uses divider 4 and runs to roughly 209 µs (accelerated, not real-time note frequency). It checks gains, scaled samples and saturated sum and prints ALL SYNTHESIZER TESTS PASSED. Earlier single-voice tests ran for 10/40 ms and remain historical.

Example Tcl commands for an existing project with files already added:

```tcl
set_property top synth_top [get_filesets sources_1]
set_property top synth_top_tb [get_filesets sim_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1
launch_simulation
run all
```

Close an already running simulation before switching the simulation top. If the testbench has no terminating `$finish`, use a bounded run instead of `run all`. Unit-level simulation tops should be selected individually. For hardware, close simulation, add the board wrapper and its XDC (disable incompatible old constraints), set the design top to `urbana_audio_top`, run synthesis and implementation, review timing and DRC, then generate `urbana_audio_top.bit`. Program via Hardware Manager. With gates off, connect appropriate audio equipment at low volume after checking compatibility. SW4/SW5 select note index 48; SW9 enables the first voice; SW10 enables the octave-above second voice. Do not connect body electrodes during this bench test.

### 14.3 Evidence archive manifest

The six Day 4 simulation screenshots were collected locally under `docs/simulations/`. The README links use those filenames; they will resolve on GitHub after the evidence is pushed.

| File | Contents / status |
|---|---|
| `docs/simulations/phase_accumulator.png` | Phase increment, wrap, enable hold and reset |
| `docs/simulations/sample_enable_generator.png` | Divider-4 clock, pulse interval and width |
| `docs/simulations/waveform_generator.png` | Four standalone waveform selections |
| `docs/simulations/dds_oscillator.png` | Four DDS waveforms, frequency doubling, enable hold |
| `docs/simulations/synth_top_440Hz.png` | Original 10 ms integrated sine simulation |
| `docs/simulations/synth_top_all_waveforms.png` | Extended 40 ms integrated waveform simulation |
| `docs/figures/sim_04b_synth_sample_timing.png` | Pending: zoom of full-divider enable interval and pulse width |
| `docs/figures/project_sources.png` | Pending: Vivado Sources hierarchy, design top and FPGA part |
| `docs/reports/sim_03_sample_enable.txt` | Pending: actual testbench console transcript |
| `docs/reports/sim_04_synth_top.txt` | Pending: simulation configuration, transcript and cursor measurements |
| `docs/figures/impl_01_synthesized_schematic.png` | Future: core synthesized schematic |
| `docs/figures/impl_02_core_utilization.png` | Future: core utilization |
| `docs/reports/core_utilization.rpt`, `core_timing_summary.rpt` | Future: core reports and constraint status |
| `docs/figures/impl_03_final_timing.png` | Future: final post-route timing |
| `docs/reports/final_utilization.rpt`, `final_timing_summary.rpt`, `final_drc.rpt` | Future: final implementation reports |
| `docs/simulations/adsr_envelope.png`, `audio_mixer.png`, `dual_voice_synthesizer.png`, `audio_pwm.png` | Day 5 waveform evidence; proposed archive paths, not yet verified in repository |
| `docs/reports/day5_unpipelined_utilization.rpt`, `day5_unpipelined_timing.rpt`, `day5_pipelined_timing.rpt`, `day5_drc.rpt` | Day 5 comparison evidence; export/archive pending |
| Day 5 hardware demo video | Record/archive when available |

Also preserve each existing testbench and any waveform configuration (`.wcfg`) that helps reproduce the views. If practical, save compact numeric sample exports (CSV) for later plotting. Do not commit giant binary simulation databases, personal absolute paths, or screenshots containing credentials. Uncomment figure links only once the corresponding files exist.

To export reports after opening a synthesized design in Vivado, create `docs/reports` relative to the actual repository root and run the following in the Tcl console (replace the example path with your repository's real absolute path):

```tcl
set report_dir {C:/path/to/FPGA_Synthesizer/docs/reports}
file mkdir $report_dir
report_utilization -file [file join $report_dir core_utilization.rpt]
report_timing_summary -file [file join $report_dir core_timing_summary.rpt]
```

The timing report is useful for preliminary review, but is not proof of 100 MHz closure unless the core clock and relevant paths are properly constrained. Save post-route reports with separate `final_` names when the complete board design is implemented.

### 14.4 Collaboration workflow

- Keep the repository private unless course staff explicitly permit public sharing of project and course-provided materials.
- Use GitHub Issues for tasks, hardware questions, bugs and interface decisions; use pull requests for reviewing and merging changes.
- Maintain a stable `main` branch and create feature branches for independent subsystems. Both members can edit RTL and documentation; the teammate without Vivado should not be assigned independent Vivado synthesis or hardware validation.
- Include a descriptive commit message, relevant test evidence, and any interface changes in every meaningful development milestone.
- Use this README as the report's source of truth. Update the relevant module description, figure, results table and status when a feature is verified. Do not rely on chat messages as the only record of decisions.
- Identify each member's actual contributions, reused code/IP and external references before the final report. Record assistance and attribution according to course policy.

Suggested initial issue labels: `rtl`, `verification`, `hardware`, `hdmi`, `emg`, `research`, `documentation`, `blocked`.

## 15. Conclusion and future work

By November 15 the standalone dual-voice synthesizer has progressed from behavioral simulation to an audible FPGA hardware demonstration. The design uses two DDS oscillators, per-voice ADSR, signed saturating mixing and a 10-bit PWM audio path. The critical-path optimization improved post-route WNS from −1.769 ns to +1.936 ns at 100 MHz, with no setup or hold violations. Initial unpipelined resource use was 445 LUTs and two DSP slices; final pipelined utilization remains to be measured. These are baseline audio results, not full-system signoff.

Next steps include quantitative hardware audio measurements, the teammate-owned mandatory HDMI graphical subsystem, hybrid DPW research, and safe EMG acquisition/control integration. The current manual audio mode remains the fallback demonstration. Preserve the distinction between operator-confirmed playback, measured implementation reports, and unverified final performance.

## 16. References

1. V. Välimäki, J. Nam, J. O. Smith, and J. S. Abel, “Alias-Suppressed Oscillators Based on Differentiated Polynomial Waveforms,” *IEEE Transactions on Audio, Speech, and Language Processing*, 2010. [Reference paper](https://mac.kaist.ac.kr/pubs/ValimakiNamSmithAbel-taslp2010.pdf).
2. Real Digital, *Urbana Board Reference Manual*. [Board documentation](https://www.realdigital.org/doc/496fed57c6b275735fe24c85de5718c2).
3. University of Illinois Urbana-Champaign, ECE 385 final project instructions, proposal template, and applicable HDMI lab materials, Fall 2026. Course-provided materials; cite specific versions and reused modules in the final submission.
4. AMD/Xilinx, *Vivado Design Suite 2022.2 documentation*. [Documentation portal](https://docs.amd.com/).
5. MyoWare 2.0 sensor and selected ADC/audio hardware documentation. Add exact manufacturer links and revision numbers once the hardware is finalized.

## Piano DSP verification: December 3, 2026

The current project direction is a keyboard-controlled FPGA music workstation; EMG has been removed from scope with TA approval. Earlier README sections describe the historical baseline. Hybrid DPW and HDMI have been demonstrated; the new six-harmonic piano oscillator is in isolated audio-project verification, not yet integrated into the final design.

The behavioral testbench reported **ALL PIANO OSCILLATOR TESTS PASSED (19,584 samples)**, including all 88 notes, zero gain, gain snapshot/clamping, 24-cycle latency, independent harmonic gains and C8 sixth-harmonic suppression.

### Blackman-window FFT results

Actual XSim sample exports, interpreted at 50 kHz. Blackman coherent-gain correction, zero-padded to 262,144 FFT points; amplitudes referenced to the nominal 15,000-count fundamental. Zero padding interpolates the spectrum, not the underlying frequency resolution.

| Note | Samples | Nominal pitch (Hz) | FFT peak (Hz) | Peak magnitude (counts) | Headroom (dBFS margin) |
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

Harmonic amplitudes are evaluated at nominal harmonic frequencies using the full windowed captures. C8 H6 would fold from approximately 25,116 Hz to 24,884 Hz; the residual at that alias frequency measures approximately -84.24 dBc. No clipping was observed in these single-oscillator captures. These are simulation results, not physical audio measurements. Timing closure, dual-voice integration, piano envelope and listening tests remain pending.

#### A0

![A0 Blackman-window FFT](FPGA_Synthesizer/docs/results/piano_dsp/piano_A0_fft.svg)

#### A4

![A4 Blackman-window FFT](FPGA_Synthesizer/docs/results/piano_dsp/piano_A4_fft.svg)

#### C8

![C8 Blackman-window FFT](FPGA_Synthesizer/docs/results/piano_dsp/piano_C8_fft.svg)

The SVG figures are vector replots of the actual capture spectra, peak-pooled into 600 display bins and quantized to approximately 1.67 dB per display step; the tables use full-resolution numerical measurements. Original high-resolution PNG plots are retained separately in the local evidence archive.

See [piano DSP bring-up documentation](FPGA_Synthesizer/docs/piano_dsp.md).


## Multi-Instrument DSP Development: December 5, 2026

### Project Direction

The project is now a keyboard-controlled FPGA music workstation
featuring piano, guitar, percussion and alias-suppressed
waveform synthesis.

DSP development and verification are performed in the standalone
audio project before integration with HDMI and keyboard controls.

### System Specifications

| Parameter | Value |
|---|---|
| FPGA | Spartan-7 |
| System clock | 100 MHz |
| Sampling frequency | 50 kHz |
| Audio resolution | Signed 16-bit |
| DDS phase resolution | 32-bit |
| Voice count | 2 |
| Note range | 88 notes |
| Audio output | PWM |
| Implementation language | SystemVerilog |

### Instrument Architecture

| Mode | Instrument | DSP Technique |
|---|---|---|
| 00 | Piano | Six-harmonic additive synthesis |
| 01 | Guitar | Karplus-Strong string modeling |
| 10 | Drums | Filtered noise and damped DDS |
| 11 | Synthesizer | Hybrid DPW2/DPW4 |

### Piano Synthesis

- Six independently weighted harmonics.
- Exponential harmonic amplitude envelopes.
- Frequency-dependent harmonic suppression.
- Nyquist-aware anti-aliasing.
- Independent voice attack and release.
- Dual-voice piano polyphony verified.

### Guitar Synthesis

- Karplus-Strong feedback delay architecture.
- 2048 x 16-bit delay memory per voice.
- 12-bit fractional delay interpolation.
- Combined sinusoidal and LFSR excitation.
- Low-pass feedback filtering.
- Note-dependent damping.
- First-order digital DC-blocking filter.
- Pipelined fixed-point arithmetic.

The revised guitar engine improves fundamental strength,
sustain and digital headroom relative to the initial
noise-excited implementation.

### Percussion Synthesis

| Drum | Synthesis Method |
|---|---|
| Kick | 150 Hz to 48 Hz DDS frequency sweep |
| Snare | 180 Hz resonance and filtered noise |
| Hi-hat | High-pass FIR filtered LFSR noise |

Features include:

- Independent exponential amplitude envelopes.
- One-shot triggering.
- Held-key retrigger prevention.
- Overlapping percussion sounds.
- Sample-valid synchronization.
- Extended-precision mixing and saturation.

### Drum Note Mapping

| Note | Index | Drum |
|---|---|---|
| C4 | 39 | Kick |
| D4 | 41 | Snare |
| E4 | 43 | Hi-hat |

### New RTL Modules

- guitar_delay_lut.sv
- guitar_voice.sv
- drum_kick.sv
- drum_snare.sv
- drum_hihat.sv
- drum_voice.sv

The existing synth_voice.sv module has been extended
to support all four instrument modes.

### Functional Verification

| Testbench | Result | Errors |
|---|---|---:|
| piano_polyphony_tb | PASS | 0 |
| guitar_voice_tb | PASS | 0 |
| drum_engines_tb | PASS | 0 |
| drum_voice_tb | PASS | 0 |
| instrument_switching_tb | PASS | 0 |

Instrument switching was verified using the actual
2000-clock audio sample interval.

### Measured Audio Simulation Results

| Parameter | Result |
|---|---:|
| Guitar V1 peak amplitude | 16347 |
| Guitar V2 peak amplitude | 12691 |
| Guitar V2 headroom | 8.24 dB |
| Kick peak amplitude | 13433 |
| Snare peak amplitude | 8713 |
| Hi-hat peak amplitude | 7401 |
| Percussion mixer peak | 7077 |
| Percussion mixer headroom | 13.31 dB |
| Overlapping percussion samples | 4050 |
| Integrated single-voice peak | 30630 |

Blackman-window FFT analysis was used to evaluate
frequency content, harmonic behavior and decay.

### Post-Implementation Timing Results

Design top: urbana_audio_top

| Parameter | Result |
|---|---:|
| Clock frequency | 100 MHz |
| Worst negative slack | +0.316 ns |
| Worst hold slack | +0.013 ns |
| Worst pulse width slack | +4.500 ns |
| Total negative slack | 0 ns |
| Total hold slack | 0 ns |
| Failing timing endpoints | 0 |

All user-specified timing constraints are met.

### FPGA Resource Utilization

| Resource | Used | Available | Utilization |
|---|---:|---:|---:|
| LUTs | 5723 | 32600 | 17.56% |
| Flip-flops | 5719 | 65200 | 8.77% |
| Slices | 2064 | 8150 | 25.33% |
| DSP48E1 | 40 | 120 | 33.33% |
| BRAM tiles | 5.5 | 75 | 7.33% |

### Resource Cost of Percussion Integration

| Resource | Before | After |
|---|---:|---:|
| LUTs | 4537 | 5723 |
| Flip-flops | 4772 | 5719 |
| DSP blocks | 32 | 40 |
| BRAM tiles | 4.5 | 5.5 |
| Setup slack | 0.320 ns | 0.316 ns |

### Development Workflow

- VS Code for RTL and testbench development.
- Vivado XSim for behavioral verification.
- Python for numerical and spectral analysis.
- Vivado for synthesis and implementation.
- Git feature branches for independent development.
- Standalone audio verification before HDMI integration.

### Remaining Tasks

- [x] Hybrid DPW synthesis
- [x] Additive piano synthesis
- [x] Piano polyphony verification
- [x] Karplus-Strong guitar synthesis
- [x] Kick, snare and hi-hat synthesis
- [x] Percussion mixing
- [x] Instrument switching verification
- [x] Audio-only timing closure
- [ ] Full multi-instrument dual-voice regression
- [ ] Combined mixer headroom verification
- [ ] Timing and methodology warning review
- [ ] Physical audio quality evaluation
- [ ] Keyboard integration
- [ ] Final HDMI and DSP integration
- [ ] Final demonstration and project report

### Known Limitations

- Hold timing margin is positive but tight at 13 ps.
- Integrated single-voice headroom is approximately 0.59 dB.
- Full dual-voice clipping performance remains unverified.
- Guitar and percussion sound quality requires listening tests.
- Final multi-instrument HDMI implementation remains pending.
