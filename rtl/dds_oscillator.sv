module dds_oscillator(
    input logic clk,
    input logic rst,
    input logic sample_en,
    input logic [31:0] phase_inc,
    input logic [1:0] waveform_sel,
    output logic signed [15:0] audio_sample
);

logic [31:0] phase;

phase_accumulator phase_inst (
    .clk(clk),
    .rst(rst),
    .sample_en(sample_en),
    .phase_inc(phase_inc),
    .phase(phase)
);

waveform_generator waveform_inst (
    .phase(phase),
    .waveform_sel(waveform_sel),
    .sample(audio_sample)
);

endmodule
