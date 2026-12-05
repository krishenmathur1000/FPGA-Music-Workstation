`timescale 1ns / 1ps

module piano_polyphony_tb;

    logic clk = 0;
    logic rst = 1;
    logic gate1 = 0, gate2 = 0;

    logic [6:0] note1 = 7'd48; // A4
    logic [6:0] note2 = 7'd55; // E5

    logic [31:0] phase_inc1, phase_inc2;
    logic sample_en;

    logic signed [15:0] voice1_sample;
    logic signed [15:0] voice2_sample;
    logic signed [15:0] mixed_sample;

    integer errors = 0;

    always #5 clk = ~clk;

    note_lut lut1 (
        .note_sel(note1),
        .phase_inc(phase_inc1)
    );

    note_lut lut2 (
        .note_sel(note2),
        .phase_inc(phase_inc2)
    );

    synth_top #(
        .CYCLES_PER_SAMPLE(128)
    ) dut (
        .clk(clk),
        .rst(rst),

        .gate1(gate1),
        .phase_inc1(phase_inc1),
        .note_sel1(note1),
        .waveform_sel1(2'b00),

        .gate2(gate2),
        .phase_inc2(phase_inc2),
        .note_sel2(note2),
        .waveform_sel2(2'b00),

        .sample_en(sample_en),
        .voice1_sample(voice1_sample),
        .voice2_sample(voice2_sample),
        .mixed_sample(mixed_sample)
    );

    task automatic check_audio(
        input integer samples,
        input logic expect1,
        input logic expect2,
        input string test_name
    );

        integer nz1, nz2;
        logic signed [16:0] expected_sum;

        nz1 = 0;
        nz2 = 0;

        repeat (samples) begin

            @(posedge sample_en);
            repeat (100) @(negedge clk);

            if (voice1_sample != 0)
                nz1++;

            if (voice2_sample != 0)
                nz2++;

            expected_sum =
                $signed({voice1_sample[15], voice1_sample})
                + $signed({voice2_sample[15], voice2_sample});

            if ($isunknown({voice1_sample,
                            voice2_sample,
                            mixed_sample}) ||
                mixed_sample !==
                $signed(expected_sum[16:1])) begin

                errors++;
            end

        end

        if ((expect1 != (nz1 > 0)) ||
            (expect2 != (nz2 > 0))) begin

            $display("FAIL: %s", test_name);
            errors++;

        end else begin

            $display("PASS: %s", test_name);

        end

    endtask

    task automatic wait_samples(input integer n);
        repeat (n) begin
            @(posedge sample_en);
            repeat (100) @(negedge clk);
        end
    endtask

    initial begin

        repeat (10) @(negedge clk);
        rst = 0;

        check_audio(256, 0, 0, "Initial silence");

        gate1 = 1;
        wait_samples(256);

        check_audio(512, 1, 0, "Voice 1 only");

        gate2 = 1;
        wait_samples(256);

        check_audio(1024, 1, 1, "Two-note polyphony");

        gate1 = 0;
        wait_samples(50000);

        check_audio(512, 0, 1, "Independent release");

        gate2 = 0;
        wait_samples(50000);

        check_audio(512, 0, 0, "Complete silence");

        gate1 = 1;
        gate2 = 1;
        wait_samples(256);

        check_audio(1024, 1, 1, "Simultaneous attack");

        $display("Total errors: %0d", errors);

        if (errors == 0)
            $display("ALL PIANO POLYPHONY TESTS PASSED");
        else
            $fatal(1, "POLYPHONY TEST FAILED");

        $finish;

    end

endmodule