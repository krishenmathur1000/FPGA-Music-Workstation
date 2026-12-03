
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
                $fatal(1,
                    "FAIL: a=%0d b=%0d got=%0d expected=%0d",
                    a, b, mixed_sample, expected);
            else
                $display("PASS: a=%0d b=%0d output=%0d",
                         a, b, mixed_sample);
        end
    endtask

    initial begin
        check(0, 0, 0);
        check(10000, 10000, 10000);
        check(32767, 32767, 32767);
        check(-32768, -32768, -32768);
        check(32767, -32768, -1);
        check(10000, -5000, 2500);
        check(32767, 0, 16383);

        $display("ALL MIXER TESTS PASSED");
        $finish;
    end

endmodule
