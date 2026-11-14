`timescale 1ns/1ps

module dds_oscillator_tb;

logic clk = 0;
logic rst;
logic sample_en;
logic [31:0] phase_inc;
logic [1:0] waveform_sel;
logic signed [15:0] audio_sample;

dds_oscillator dut(
    .clk(clk),
    .rst(rst),
    .sample_en(sample_en),
    .phase_inc(phase_inc),
    .waveform_sel(waveform_sel),
    .audio_sample(audio_sample)
);

//system clock of 100MHz
always #5 clk = ~clk;

initial begin
    rst = 1;
    sample_en = 0;
    phase_inc = 32'h01000000;
    waveform_sel = 2'b00;

    repeat(2) @(negedge clk);

    rst = 0;
    sample_en = 1;

    //testing sine
    repeat(512) @(negedge clk);

    //testing square wave
    waveform_sel = 2'b01;
    repeat(512) @(negedge clk);

    //testing triangle wave
    waveform_sel = 2'b10;
    repeat(512) @(negedge clk);

    //testing sawtooth wave
    waveform_sel = 2'b11;
    repeat(512) @(negedge clk);

    //testing frequency doubling
    phase_inc = 32'h02000000;
    repeat(512) @(negedge clk);

    //testing sample_en
    sample_en = 0;
    repeat(512) @(negedge clk);

    //testing reset
    rst = 1;
    repeat(10) @(negedge clk);

    $finish;
end

endmodule
