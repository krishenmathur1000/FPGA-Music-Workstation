`timescale 1ns / 1ps

module synth_top_tb;

logic clk = 0;
logic rst = 1;
logic [31:0] phase_inc;
logic [1:0] waveform_sel;
logic sample_en;
logic signed [15:0] audio_sample;

always #5 clk = ~clk;

synth_top dut (
    .clk(clk),
    .rst(rst),
    .phase_inc(phase_inc),
    .waveform_sel(waveform_sel),
    .sample_en(sample_en),
    .audio_sample(audio_sample)
);

initial begin
    phase_inc = 32'd37795712;

    // Reset
    waveform_sel = 2'b00;
    repeat (2) @(negedge clk);
    rst = 0;

    // Sine wave
    waveform_sel = 2'b00;
    #10000000;

    // Square wave
    waveform_sel = 2'b01;
    #10000000;

    // Triangle wave
    waveform_sel = 2'b10;
    #10000000;

    // Sawtooth wave
    waveform_sel = 2'b11;
    #10000000;

    $finish;
end

endmodule