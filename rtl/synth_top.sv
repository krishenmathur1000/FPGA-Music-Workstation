module synth_top #(
    parameter integer CYCLES_PER_SAMPLE = 2000
)(
    input logic clk,
    input logic rst,
    input logic [31:0] phase_inc,
    input logic [1:0] waveform_sel,
    output logic sample_en,
    output logic [15:0] audio_sample
);

sample_enable_generator #(
    .CYCLES_PER_SAMPLE(CYCLES_PER_SAMPLE)
) sample_gen_inst (
    .clk(clk),
    .rst(rst),
    .sample_en(sample_en)
);

dds_oscillator dds_inst ( 
    .clk(clk),
    .rst(rst),
    .sample_en(sample_en),
    .phase_inc(phase_inc),
    .waveform_sel(waveform_sel),
    .audio_sample(audio_sample)
);

endmodule
