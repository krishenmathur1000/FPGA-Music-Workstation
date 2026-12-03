
module synth_voice(
    input logic clk,
    input logic rst,
    input logic sample_en,
    input logic gate,
    input logic [31:0] phase_inc,
    input logic [6:0] note_sel,
    input logic [1:0] waveform_sel,
    output logic signed [15:0] audio_sample
);

    logic signed [15:0] dds_sample;
    logic [15:0] gain;
    logic signed [16:0] signed_gain;
    logic signed [32:0] product;
    logic sample_valid;

    dds_oscillator dds_inst (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .phase_inc(phase_inc),
        .waveform_sel(waveform_sel),
        .note_sel(note_sel),
        .audio_sample(dds_sample),
        .sample_valid(sample_valid)
    );

    adsr_envelope adsr_inst (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .gate(gate),
        .gain(gain)
    );

    assign signed_gain = $signed({1'b0, gain});

    always_ff @(posedge clk) begin
        if (rst)
            product <= 33'sd0;
        else if (sample_valid)
            product <= dds_sample * signed_gain;
    end

    assign audio_sample = product >>> 15;

endmodule
