
`timescale 1ns / 1ps

module manual_synth_top_tb;

    logic clk = 0;
    logic rst = 1;
    logic [15:0] sw = 0;
    logic sample_en;
    logic signed [15:0] audio_sample;
    logic pwm_out;

    integer errors = 0;

    always #5 clk = ~clk;

    manual_synth_top dut (
        .clk(clk),
        .rst(rst),
        .sw(sw),
        .sample_en(sample_en),
        .audio_sample(audio_sample),
        .pwm_out(pwm_out)
    );

    task automatic test_audio(
        input logic [15:0] switches,
        input string test_name,
        input logic expect_voice2
    );

        integer nonzero1;
        integer nonzero2;
        integer nonzero_mix;

        begin
            nonzero1 = 0;
            nonzero2 = 0;
            nonzero_mix = 0;

            sw = switches;

            // Allow debounce and ADSR settling.
            #20000000;

            repeat (256) begin

                @(posedge sample_en);

                // Allow DDS pipeline and ADSR
                // multiplication to complete.
                repeat (32) @(negedge clk);

                if ($isunknown(audio_sample)) begin
                    errors++;
                end

                if (dut.voice1_sample != 0)
                    nonzero1++;

                if (dut.voice2_sample != 0)
                    nonzero2++;

                if (audio_sample != 0)
                    nonzero_mix++;

            end

            if (nonzero1 == 0 ||
                nonzero_mix == 0 ||
                (expect_voice2 && nonzero2 == 0) ||
                (!expect_voice2 && nonzero2 != 0)) begin

                $display("FAIL: %s", test_name);
                errors++;

            end else begin

                $display("PASS: %s", test_name);

            end
        end
    endtask

    initial begin

        repeat (5) @(negedge clk);
        rst = 0;

        // A4, sine, 440 Hz.
        test_audio(16'h0230, "A4 Sine", 0);

        // A5, sine, 880 Hz.
        test_audio(16'h023C, "A5 Sine", 0);

        // A5, triangle, 880 Hz.
        test_audio(16'h033C, "A5 Triangle", 0);

        // A4, square, 440 Hz.
        test_audio(16'h02B0, "A4 Square", 0);

        // A3, DPW2, 220 Hz.
        test_audio(16'h03A4, "A3 DPW2", 0);

        // A4, DPW4, 440 Hz.
        test_audio(16'h03B0, "A4 DPW4", 0);

        // A3 DPW2 + A4 DPW4 simultaneously.
        test_audio(16'h07A4, "Hybrid Two Voice", 1);

        // Release both voices.
        sw = 16'h01A4;

        #50000000;

        if (audio_sample !== 16'sd0) begin
            $display("FAIL: ADSR Release");
            errors++;
        end else begin
            $display("PASS: ADSR Release");
        end

        $display("============================");
        $display("Total errors: %0d", errors);

        if (errors == 0)
            $display("ALL HYBRID SYNTH TESTS PASSED");
        else
            $fatal(1, "SYNTH TESTS FAILED");

        $display("============================");

        $finish;

    end

endmodule
