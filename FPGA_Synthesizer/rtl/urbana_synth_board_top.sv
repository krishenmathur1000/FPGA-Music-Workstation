
module urbana_synth_board_top (
    input  logic        clk,
    input  logic        reset,
    input  logic [15:0] sw_i,
    output logic        audio_l,
    output logic        audio_r
);

logic sample_en;
logic signed [15:0] audio_sample;
logic pwm_out;

manual_synth_top synth_inst (
    .clk(clk),
    .rst(reset),
    .sw(sw_i),
    .sample_en(sample_en),
    .audio_sample(audio_sample),
    .pwm_out(pwm_out)
);

assign audio_l = pwm_out;
assign audio_r = pwm_out;

endmodule
