`timescale 1ns / 1ps

module adsr_envelope_tb;

    logic clk = 0;
    logic rst;
    logic sample_en;
    logic gate;
    logic [15:0] gain;

    adsr_envelope #(
        .ATTACK_STEP(16'd8192),
        .DECAY_STEP(16'd4096),
        .SUSTAIN_LEVEL(16'd16384),
        .RELEASE_STEP(16'd4096)
    ) dut (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .gate(gate),
        .gain(gain)
    );

    always #5 clk = ~clk;

    initial begin
        rst = 1;
        sample_en = 0;
        gate = 0;

        #20;
        rst = 0;
        sample_en = 1;

        //Now we test for A, D, S phases
        #20;
        gate = 1;

        #150;

        //Now testing for R phase
        gate = 0;

        #80;


        //Now testing for release during attack
        gate = 1;

        #30;
        gate = 0;

        #80;

        //Now testing for sample enable hold
        gate = 1;

        #30;
        sample_en = 0;

        #60;
        sample_en = 1;

        #120;

        //Now testing for reset
        rst = 1;

        #20;
        $finish;

    end
    

endmodule