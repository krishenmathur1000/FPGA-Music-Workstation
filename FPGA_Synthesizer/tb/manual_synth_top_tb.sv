`timescale 1ns / 1ps

module manual_synth_top_tb;

    logic clk = 0;
    logic rst = 1;
    logic [15:0] sw = 0;
    logic sample_en;
    logic signed [15:0] audio_sample;

    always #5 clk = ~clk;

    manual_synth_top dut (
        .clk(clk),
        .rst(rst),
        .sw(sw),
        .sample_en(sample_en),
        .audio_sample(audio_sample)
    );

    initial begin
        #20;
        rst = 0;

        // A4, sine, 440 Hz
        sw = 16'h0030;
        #20000000;

        // A5, sine, 880 Hz
        sw = 16'h003C;
        #20000000;

        // A5, triangle, 880 Hz
        sw = 16'h013C;
        #20000000;

        // A4, sawtooth, 440 Hz
        sw = 16'h01B0;
        #20000000;

        $finish;
    end

endmodule