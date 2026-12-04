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
