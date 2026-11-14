
# FPGA Synthesizer Interfaces

## DDS Voice
Inputs:
- clk: 1 bit
- reset: 1 bit
- sample_en: 1 bit
- phase_inc: 32 bits unsigned
- waveform_sel: 2 bits

Output:
- audio_sample: 16 bits signed

## Voice Mixer
Inputs:
- voice1_sample: 16 bits signed
- voice2_sample: 16 bits signed

Output:
- mixed_sample: 17 bits signed

## Architecture
- Two DDS voices
- One FPGA system clock
- Phase advances on sample_en
- Four waveform selections
- Output conversion/scaling: TBD

## Pending Hardware Decisions
- Audio sample rate
- Physical audio interface
- External pin assignments
- Exact user-control mapping
