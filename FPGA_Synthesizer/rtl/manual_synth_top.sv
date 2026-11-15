module manual_synth_top (
    input logic clk,
    input logic rst,
    input logic [15:0] sw,

    output logic sample_en,
    output logic signed [15:0] audio_sample
);

logic [6:0] note_sel;
logic [1:0] waveform_sel;
logic [31:0] phase_inc;

manual_controls controls (
    .clk(clk),
    .rst(rst),
    .sw(sw),
    .note_sel(note_sel),
    .waveform_sel(waveform_sel)
);

note_lut notes (
    .note_sel(note_sel),
    .phase_inc(phase_inc)
);

synth_top synth (
    .clk (clk),
    .rst (rst),
    .phase_inc(phase_inc),
    .waveform_sel(waveform_sel),
    .sample_en(sample_en),
    .audio_sample(audio_sample)
);

endmodule