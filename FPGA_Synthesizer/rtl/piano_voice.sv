module piano_voice (
    input  logic clk,
    input  logic rst,
    input  logic sample_en,
    input  logic gate,
    input  logic strike,
    input  logic sustain,
    input  logic [6:0] note_sel,
    input  logic [31:0] phase_inc,

    output logic signed [15:0] audio_sample,
    output logic sample_valid,
    output logic active,
    output logic [1:0] stage,
    output logic [7:0] level
);

    logic [5:0][15:0] harmonic_gains;
    logic gain_valid;
    logic oscillator_busy;
    logic [31:0] phase_inc_q;

    always_ff @(posedge clk) begin
        if (rst)
            phase_inc_q <= 32'd0;
        else if (sample_en)
            phase_inc_q <= phase_inc;
    end

    piano_envelope envelope_inst (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .gate(gate),
        .strike(strike),
        .sustain(sustain),
        .note_sel(note_sel),
        .gain(harmonic_gains),
        .gain_valid(gain_valid),
        .active(active),
        .stage(stage),
        .level(level)
    );

    piano_oscillator oscillator_inst (
        .clk(clk),
        .rst(rst),
        .sample_en(gain_valid),
        .phase_inc(phase_inc_q),
        .harmonic_gains(harmonic_gains),
        .audio_sample(audio_sample),
        .sample_valid(sample_valid),
        .busy(oscillator_busy)
    );

endmodule