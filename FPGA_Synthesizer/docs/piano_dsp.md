# Piano DSP: oscillator bring-up

Add rtl/piano_harmonic_lut.sv and rtl/piano_oscillator.sv to Design Sources.
Add tb/piano_oscillator_tb.sv to Simulation Sources. Existing design dependencies:
phase_accumulator.sv, sine_lut.sv, note_lut.sv (testbench only).
Set piano_oscillator_tb as simulation top, then Run All. The testbench uses
accelerated sample strobes; captured samples still represent Fs = 50 kHz.
No XDC, HDL top-level, HDMI, mixer or existing ADSR changes are needed yet.

Envelope interface: harmonic_gains[16*h +: 16] (h = 0..5) is unsigned Q1.15,
0 = mute, 32768 = unity. Connect {gain6,gain5,gain4,gain3,gain2,gain1}.
Each gain is sampled along with phase_inc at sample_en. Gains produced by
nonblocking assignments on that edge take effect on the following sample.
The oscillator free-runs phase; the envelope controls articulation.
The output becomes valid 24 system clock cycles after sample_en, holds until
next valid, and accepts the next sample only while busy=0. The existing
2000-cycle sample interval meets this requirement. Do not apply ADSR again
when integrating the piano mode unless intentionally adding another gain stage.

Run `python piano_fft.py PATH_TO_CAPTURE_DIRECTORY` after installing numpy and
matplotlib. Vivado writes piano_A0.txt, piano_A4.txt and piano_C8.txt in its
simulation working directory (usually project.sim/sim_1/behav/xsim).

Weights are heuristic, not measured piano spectra. 22.5 kHz guard assumes
50 kHz audio; it blocks out-of-band partials but does not remove all sine-ROM
quantization spurs. Actual Vivado timing, resource usage and listening quality
are not yet verified. Integration waits for the partner's envelope RTL.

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

![A0 Blackman-window FFT](results/piano_dsp/piano_A0_fft.svg)

#### A4

![A4 Blackman-window FFT](results/piano_dsp/piano_A4_fft.svg)

#### C8

![C8 Blackman-window FFT](results/piano_dsp/piano_C8_fft.svg)

The SVG figures are vector replots of the actual capture spectra, peak-pooled into 600 display bins and quantized to approximately 1.67 dB per display step; the tables use full-resolution numerical measurements. Original high-resolution PNG plots are retained separately in the local evidence archive.
