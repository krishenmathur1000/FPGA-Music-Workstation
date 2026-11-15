# Muscle-Controlled FPGA Digital Synthesizer

**ECE 385: Digital Systems Laboratory | University of Illinois Urbana-Champaign | Fall 2026**

**Team:** krishen2 and arhamj3  
**Development platform:** Real Digital Urbana FPGA (Spartan-7)  
**Status:** In development, baseline single-voice synthesis verified in behavioral simulation  
**Last updated:** November 14, 2026

> This README is the project's living engineering report. It records the design rationale, RTL architecture, interfaces, verification, measured results, and development history. Planned features and performance targets are explicitly distinguished from demonstrated results. Update this document as each subsystem is implemented and verified.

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

This project develops an FPGA-based digital audio synthesizer controlled by human muscle activity measured using surface electromyography (EMG). The proposed system acquires muscle activity from a MyoWare sensor, digitizes the signal using an external analog-to-digital converter, processes it in custom SystemVerilog hardware, and converts muscle activation into musical control signals. The synthesizer uses direct digital synthesis (DDS), configurable waveform generation, two independently controlled voices, digital amplitude control, and mixing. An HDMI graphical interface is intended to display waveforms, active synthesizer settings, and muscle-control information in real time.

To investigate audio quality beyond conventional waveform synthesis, the project additionally explores differentiated polynomial waveform (DPW) oscillators, including a hybrid second- and fourth-order sawtooth generator based on published research. The implementation follows a staged verification strategy: establish a functional standalone synthesizer, integrate the mandatory graphical interface, and then introduce EMG control. Most computational operations are intended to execute in FPGA RTL rather than on a general-purpose processor. At the current stage, the foundational DDS and sample-timing datapaths have been verified in behavioral simulation, including all four baseline waveforms at a nominal 440 Hz. Full hardware integration and precision performance measurements remain pending.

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
| Voice count | 2 | Planned; one voice currently integrated in simulation |
| Mixer intermediate width | At least 17 signed bits for two full-scale voices | Established requirement |
| Waveforms | Sine, square, triangle, sawtooth | All four verified in unit and integrated behavioral simulation |
| Current sample-enable divider | 2,000 clock cycles | Implemented simulation configuration |
| Current audio sample rate | 50 kHz (100 MHz / 2,000) | Provisional; not final audio hardware rate |
| Audio output interface | TBD | Hardware selection pending |
| EMG sensor | MyoWare 2.0, RAW output intended | Planned; final signal selection to confirm |
| External ADC | TBD | Hardware selection pending |
| User interface | 16 switches, pushbuttons, HEX displays, HDMI | Planned mapping |
| EMG-to-audio latency | <20 ms | Target, not measured |
| FPGA LUT utilization | <60% | Target, not measured |
| Core timing closure | 100 MHz | Target, not verified post-route |

### 3.2 Baseline features

| Feature | Description | Current state |
|---|---|---|
| DDS phase accumulator | Programmable phase increment and sample-enable gating | Verified for increment, wraparound, enable hold and reset |
| Sample timing generator | Produces periodic single-cycle audio sample enables | Verified with divider-4 unit test |
| Single-voice synthesizer | Combines sample timing, DDS and waveform generation | All four baseline waveforms verified in integrated behavioral simulation |
| Manual controls | Waveform, note, octave and voice selection | Planned |
| Dual-voice synthesis | Independently configurable oscillators | Planned |
| Mixer and amplitude control | Combine voices with defined output scaling | Planned |
| Physical audio output | Convert samples to audible electrical output | Planned |
| HEX display feedback | Show selected synthesizer parameters | Planned |
| HDMI graphical interface | Real-time waveform and synthesizer state visualization | Required; planned |
| EMG acquisition and processing | ADC acquisition, conditioning, activation detection and control | Planned |
| Manual fallback mode | Operate synth independently of the sensor | Required design path; planned |

### 3.3 Research and optional features

The approved research extension is hybrid DPW2/DPW4 sawtooth synthesis with quantitative aliasing analysis. Attack, decay, sustain and release (ADSR) envelopes, additional filters/effects, or more elaborate EMG mappings may be added only after baseline functionality is stable. The DPW path must not prevent use of the conventional oscillator as a fallback.

## 4. Hardware and development environment

### 4.1 Hardware

| Component | Purpose | Status |
|---|---|---|
| Real Digital Urbana | Main FPGA development platform | Available |
| MyoWare 2.0 | Surface EMG acquisition | Planned integration |
| External ADC | Digitize sensor voltage | Part number and electrical interface TBD |
| Audio conversion/output stage | Convert digital samples to audible output | Part number, circuit and load TBD |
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
    EMG["MyoWare EMG sensor"] --> ADC["External ADC"]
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

### 5.2 Current single-voice RTL architecture

```mermaid
flowchart LR
    CLK[clk / rst] --> SE[sample_enable_generator]
    SE -->|sample_en| PA[phase_accumulator]
    CLK --> PA
    PI[phase_inc 32-bit] --> PA
    PA -->|phase 32-bit| WG[waveform_generator]
    WS[waveform_sel 2-bit] --> WG
    WG -->|signed 16-bit| AUDIO[audio_sample]
    subgraph DDS[dds_oscillator]
        PA
        WG
    end
    subgraph TOP[synth_top]
        SE
        DDS
    end
```

*Figure 2. Current single-voice simulation hierarchy. The waveform generator's detailed implementation and exact output latency must be confirmed from the committed RTL.*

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

The `synth_top` module currently combines the sample-enable generator and one DDS oscillator. This is the first integrated simulation milestone, not yet the final board-level top with complete physical I/O.

### 6.5 Musical controls and dual-voice synthesis (planned)

Switches and buttons will select operating modes, notes/octaves, waveform types and voice settings. For equal-tempered notes, tuning words can be derived from:

```math
f(m)=440\cdot 2^{(m-69)/12}
```

where m is a MIDI-style note number. The implemented note table, octave limits, switch mapping and control FSM will be documented once finalized. Asynchronous switches/buttons require appropriate synchronization, and mechanical buttons may require debouncing and edge detection.

Two DDS instances will maintain independent phase state and produce signed 16-bit samples. If amplitude control is implemented using fixed-point multiplication, its gain format, intermediate product width, rounding and saturation must be specified before integration.

### 6.6 Digital mixing (planned)

For two full-scale signed 16-bit samples, the mathematical sum ranges from -65,536 to +65,534. A signed 17-bit intermediate is therefore required; both inputs must be sign-extended before addition. The final conversion to the 16-bit audio interface must use an explicitly selected scaling or saturation strategy rather than accidental truncation or wraparound.

The mixer will be verified using positive and negative full-scale inputs, opposing-polarity samples, silence, and independently selected waveforms. If more than two voices are added, the accumulator width must be re-evaluated.

### 6.7 Audio output (planned)

The physical output stage will translate the signed sample stream into an electrical audio signal. The final design depends on the selected audio hardware. PWM plus an appropriate reconstruction/output circuit and a compatible external audio DAC are candidates, not finalized choices. The implementation must account for signed-to-output encoding, sample timing, voltage compatibility, filtering, output load and safe drive levels.

### 6.8 EMG acquisition and digital processing (planned)

The MyoWare sensor measures surface muscle activity. Its intended RAW output will be digitized through an external ADC. Raw EMG normally requires conditioning before it is suitable for control. The intended processing chain is:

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

The HDMI interface is a required subsystem. It will visualize the synthesized waveform and active controls, and eventually the EMG signal or processed activation. Prior ECE 385 HDMI lab infrastructure may be reused where permitted; reused code/IP and original modifications will be identified. The final design must define the video mode, clocks, buffer organization, graphical regions, and cross-domain data transfer. The HEX displays will provide supplementary local control feedback.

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

| Source file | Function | Status |
|---|---|---|
| `rtl/phase_accumulator.sv` | 32-bit modulo phase accumulation | Developed |
| `rtl/waveform_generator.sv` | Phase-to-signed-audio mapping | Developed |
| `rtl/dds_oscillator.sv` | Phase accumulator and waveform generator integration | Developed |
| `rtl/sample_enable_generator.sv` | Periodic clock-enable pulse generation | Developed |
| `rtl/synth_top.sv` | Sample-enable and single DDS integration | Developed |

Paths follow the project's local `rtl` / `tb` / `constraints` organization; reconcile them with the actual repository on the first source commit.

### 8.2 Current interface contracts

**`synth_top`**

| Port / parameter | Direction | Width | Function |
|---|---|---|---|
| `CYCLES_PER_SAMPLE` | Parameter | Integer | Provisional default 2000 |
| `clk` | Input | 1 | System clock |
| `rst` | Input | 1 | Active-high reset |
| `phase_inc` | Input | 32 | DDS tuning word |
| `waveform_sel` | Input | 2 | Waveform selection |
| `sample_en` | Output | 1 | Audio sample enable |
| `audio_sample` | Output | 16, signed | Synthesized audio |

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
| Note / control logic | Convert switch/EMG inputs to synth parameters | Note mapping, modes, synchronization |
| Voice amplitude and mixer | Gain, signed addition and output scaling | Fixed-point formats and clipping policy |
| DPW waveform engine | Polynomial, differences, scaling and blending | Pipeline and word lengths |
| Audio interface | Physical audio conversion protocol | DAC/PWM selection and sample rate |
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

All five testbench stages were exercised on November 14 using Vivado behavioral simulation. Results are based on waveform inspection unless otherwise noted; automated assertion logs and precision cursor measurements have not yet been archived.

| ID | Simulation | Stimulus / expected result | Result |
|---|---|---|---|
| SIM-01 | Phase accumulator | Quarter-cycle increment; advance, wrap, hold, reset | Pass |
| SIM-02 | DDS oscillator | Four waveform modes, tuning-word change and enable hold | Baseline pass; final reset not fully visible |
| SIM-03 | Sample-enable generator | Divider 4; 10 ns pulses every 40 ns; reset suppression | Pass |
| SIM-04 | Integrated single-voice synthesizer | Divider 2000; nominal 440 Hz sine and all four waveforms | Baseline pass |
| SIM-05 | Waveform generator | Sweep phase for each waveform selection | Pass |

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
| Gain and mixer arithmetic extremes | No unintended overflow or sign errors | Planned |
| DPW startup and reset | Defined delay-line initialization, no invalid division | Planned |
| DPW fixed-point reference comparison | Agreement after pipeline alignment | Planned |
| ADC protocol test | Correct frame/bit order, valid-sample timing | Planned |
| EMG threshold boundary | Repeatable activation, controlled hysteresis if implemented | Planned |
| HDMI display and clock crossing | Stable display, no incoherent waveform data | Planned |
| Full system fallback | Manual operation works without EMG sensor | Planned |

## 10. FPGA implementation and design statistics

### 10.1 Implementation procedure

After functional simulation, run Vivado synthesis for the intended design top and record the tool configuration, FPGA part, RTL revision and clock constraint. Inspect the synthesized schematic to confirm hierarchy, signed datapaths and clock-enable behavior. After a board-level top and validated XDC constraints exist, run implementation and review timing, DRC and clock-domain crossings before generating the final bitstream.

The current `synth_top` is suitable for an isolated core synthesis experiment, but its exposed phase and sample ports are not a finalized physical pin map. Core-only utilization is not equivalent to full-system utilization. Do not claim board timing closure or DRC success from a behavioral simulation or an unconstrained core run.

### 10.2 Utilization and timing table

| Metric | Current core synthesis | Final implemented design |
|---|---:|---:|
| LUTs used / available | Pending | Pending |
| LUT utilization (%) | Pending | Pending |
| Flip-flops used / available | Pending | Pending |
| BRAM tiles used / available | Pending | Pending |
| DSP slices used / available | Pending | Pending |
| I/O and clocking resources | Pending | Pending |
| Target core clock | 100 MHz | 100 MHz |
| Worst setup slack (WNS, ns) | Pending | Pending |
| Total negative setup slack (TNS, ns) | Pending | Pending |
| Worst hold slack (WHS, ns) | Pending | Pending |
| Total negative hold slack (THS, ns) | Pending | Pending |
| Unconstrained paths / timing warnings | Pending | Pending |
| DRC result | Not a board-level signoff | Pending |
| Estimated on-chip power (W, if required) | Pending | Pending |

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

### 11.2 Final performance results

| Measurement | Target / method | Measured result |
|---|---|---|
| Audio output frequency | Compare measured note against programmed frequency | Pending |
| Audio sample rate | Confirm selected interface rate | Pending |
| Dual-voice operation | Simultaneous independent voices | Pending |
| Waveform selection | Four baseline waveforms | Pending |
| Audio clipping | Check full-scale and combined inputs | Pending |
| DPW alias suppression | Compare normalized spectra with naive sawtooth | Pending |
| HDMI visualization | Stable live waveform and settings | Pending |
| EMG activation | Repeated relaxed/contracted trials | Pending |
| EMG-to-audio latency | <20 ms target; define trigger and output event | Pending |
| LUT utilization | <60% target | Pending |
| FPGA timing closure | 100 MHz audio core | Pending |

Archive oscilloscope traces, FFT plots, signal capture data, circuit photographs, final hardware wiring diagrams, and demonstration screenshots or video links. Record the measurement setup, instrument settings and commit for each result. Avoid storing personally identifying EMG data or participant images without appropriate consent.

## 12. Design challenges and engineering decisions

| Issue / decision | Rationale / resolution | Current status |
|---|---|---|
| Audio-first development | Separates synthesizer functionality from sensor acquisition and improves debugging reliability | Adopted |
| Single core clock and sample enable | Avoids unnecessary internally generated audio clocks | Adopted |
| 32-bit DDS phase | Provides fine frequency resolution with simple modulo arithmetic | Adopted |
| Signed 16-bit samples | Standardized internal representation for waveform processing and mixing | Adopted |
| At least 17-bit mixer intermediate | Prevents immediate overflow when summing two full-scale voices | Adopted; implementation pending |
| Vivado source/testbench naming issue | DDS simulation initially failed elaboration due to module/source association; simulation setup corrected | Resolved |
| VS Code/Vivado duplicate source path | Edited testbench was not the file referenced by Vivado; corrected the workspace to the active project folder | Resolved; extended simulation runs for 40 ms |
| Provisional 50 kHz sample rate | Simple integer divider for current simulation; final rate depends on hardware | Open |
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
| Nov 14 | Established repository; verified baseline phase, sample timing, waveform generation, DDS and integrated single-voice synthesis; extended testbench to 40 ms and resolved VS Code/Vivado duplicate-source path issue | Six simulation screenshots collected locally; commit testbench and evidence; precise frequency/timing measurements pending |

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
- [ ] Finalize audio hardware and physical pin constraints.
- [ ] Complete manual controls, second voice and mixer.
- [ ] Demonstrate audio output on hardware.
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
6. Run behavioral simulation and compare results with Section 9. For the revised `synth_top_tb`, run until `$finish` at approximately 40 ms. The earlier sine-only test ran for approximately 10 ms.

Example Tcl commands for an existing project with files already added:

```tcl
set_property top synth_top [get_filesets sources_1]
set_property top synth_top_tb [get_filesets sim_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1
launch_simulation
run all
```

Close an already running simulation before switching the simulation top. If the testbench has no terminating `$finish`, use a bounded run instead of `run all`. Unit-level simulation tops should be selected individually. Board implementation instructions will be added when the physical interface and constraints are finalized.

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

The project has established an FPGA-first architecture and foundational single-voice DDS signal path. The implemented core separates sample timing, phase accumulation and waveform generation, enabling controlled testing before adding musical controls and a physical audio interface. All four baseline waveforms have been verified in integrated behavioral simulation at nominal 440 Hz. Precision frequency and sample-timing measurements, source/evidence archival, and physical audio validation are the immediate next steps.

Subsequent development will extend this core into a reliable dual-voice synthesizer, integrate the mandatory HDMI interface, investigate hybrid DPW alias suppression, and implement EMG acquisition and muscle-driven control. Final conclusions will be based on documented simulation results, measured hardware behavior, spectral comparisons, resource utilization and timing analysis. No final system performance claim is made at the current development stage.

## 16. References

1. V. Välimäki, J. Nam, J. O. Smith, and J. S. Abel, “Alias-Suppressed Oscillators Based on Differentiated Polynomial Waveforms,” *IEEE Transactions on Audio, Speech, and Language Processing*, 2010. [Reference paper](https://mac.kaist.ac.kr/pubs/ValimakiNamSmithAbel-taslp2010.pdf).
2. Real Digital, *Urbana Board Reference Manual*. [Board documentation](https://www.realdigital.org/doc/496fed57c6b275735fe24c85de5718c2).
3. University of Illinois Urbana-Champaign, ECE 385 final project instructions, proposal template, and applicable HDMI lab materials, Fall 2026. Course-provided materials; cite specific versions and reused modules in the final submission.
4. AMD/Xilinx, *Vivado Design Suite 2022.2 documentation*. [Documentation portal](https://docs.amd.com/).
5. MyoWare 2.0 sensor and selected ADC/audio hardware documentation. Add exact manufacturer links and revision numbers once the hardware is finalized.
