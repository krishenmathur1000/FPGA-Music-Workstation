
module synth_top #(
    parameter integer CYCLES_PER_SAMPLE = 2000
)(
    input logic clk,
    input logic rst,

    input logic gate1,
    input logic [31:0] phase_inc1,
    input logic [6:0] note_sel1,
    input logic [1:0] waveform_sel1,

    input logic gate2,
    input logic [31:0] phase_inc2,
    input logic [6:0] note_sel2,
    input logic [1:0] waveform_sel2,

    output logic sample_en,
    output logic signed [15:0] voice1_sample,
    output logic signed [15:0] voice2_sample,
    output logic signed [15:0] mixed_sample
);

    sample_enable_generator #(
        .CYCLES_PER_SAMPLE(CYCLES_PER_SAMPLE)
    ) sample_gen_inst (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en)
    );

    synth_voice voice1_inst (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .gate(gate1),
        .phase_inc(phase_inc1),
        .waveform_sel(waveform_sel1),
        .note_sel(note_sel1),
        .audio_sample(voice1_sample)
    );

    synth_voice voice2_inst (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .gate(gate2),
        .phase_inc(phase_inc2),
        .waveform_sel(waveform_sel2),
        .note_sel(note_sel2),
        .audio_sample(voice2_sample)
    );

    audio_mixer mixer_inst (
        .voice1_sample(voice1_sample),
        .voice2_sample(voice2_sample),
        .mixed_sample(mixed_sample)
    );

endmodule
