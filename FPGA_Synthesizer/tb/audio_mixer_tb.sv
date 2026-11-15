`timescale 1ns / 1ps

module audio_mixer_tb;

    logic signed [15:0] voice1_sample;
    logic signed [15:0] voice2_sample;
    logic signed [15:0] mixed_sample;

    audio_mixer dut (
        .voice1_sample(voice1_sample),
        .voice2_sample(voice2_sample),
        .mixed_sample(mixed_sample)
    );

    task automatic check(
        input logic signed [15:0] a,
        input logic signed [15:0] b,
        input logic signed [15:0] expected
    );
        begin
            voice1_sample = a;
            voice2_sample = b;

            #10;

            if (mixed_sample !== expected)
                $fatal(1, "FAIL: %0d + %0d = %0d, expected %0d",
                       a, b, mixed_sample, expected);
            else
                $display("PASS: %0d + %0d = %0d",
                         a, b, mixed_sample);
        end
    endtask

    initial begin

        // Normal addition
        check(10000, 5000, 15000);
        check(-10000, -5000, -15000);

        // Opposite polarities
        check(20000, -20000, 0);
        check(-20000, 5000, -15000);

        // Positive and negative clipping
        check(25000, 25000, 32767);
        check(-25000, -25000, -32768);

        // Full-scale inputs
        check(32767, 32767, 32767);
        check(-32768, -32768, -32768);

        // Boundary conditions
        check(32767, 1, 32767);
        check(-32768, -1, -32768);
        check(32767, -32768, -1);

        // Silence
        check(0, 0, 0);

        $display("ALL MIXER TESTS PASSED");
        $finish;
    end

endmodule
