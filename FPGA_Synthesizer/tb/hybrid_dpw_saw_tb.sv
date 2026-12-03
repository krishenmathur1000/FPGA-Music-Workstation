
`timescale 1ns / 1ps

module hybrid_dpw_saw_tb;

    logic clk = 0;
    logic rst = 1;
    logic sample_en = 0;

    logic [31:0] phase = 0;
    logic [31:0] phase_inc;
    logic [6:0] note_sel = 0;

    logic [23:0] gain2;
    logic [31:0] gain4;

    logic signed [15:0] hybrid_sample;
    logic signed [15:0] dpw2_sample;
    logic signed [15:0] dpw4_sample;
    logic signed [15:0] expected_sample;

    localparam integer FS = 50000;
    localparam integer NUM_SAMPLES = 4096;
    localparam integer WARMUP = 16;
    localparam integer DPW4_THRESHOLD = 42;

    integer total_errors = 0;
    integer total_checked = 0;

    always #5 clk = ~clk;

    // Reference normalization LUTs

    dpw2_gain_lut lut2 (
        .note_sel(note_sel),
        .norm_gain(gain2)
    );

    dpw4_gain_lut lut4 (
        .note_sel(note_sel),
        .norm_gain(gain4)
    );

    // Device under test

    hybrid_dpw_saw dut (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .phase(phase),
        .note_sel(note_sel),
        .sample(hybrid_sample)
    );

    // Original DPW2 reference

    dpw2_saw ref2 (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .phase(phase),
        .norm_gain(gain2),
        .sample(dpw2_sample)
    );

    // Original DPW4 reference

    dpw4_saw ref4 (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .phase(phase),
        .norm_gain(gain4),
        .sample(dpw4_sample)
    );

    assign expected_sample =
        (note_sel >= DPW4_THRESHOLD)
        ? dpw4_sample : dpw2_sample;

    // Generate one audio sample

    task automatic generate_sample;
        begin

            @(negedge clk);
            sample_en = 1;

            @(negedge clk);
            sample_en = 0;

            phase = phase + phase_inc;

            // Allow all datapaths to finish
            repeat (30) @(posedge clk);
            #1;

        end
    endtask

    // Compare hybrid against reference

    task automatic test_note(
        input integer note,
        input logic reset_required
    );

        real frequency;
        integer errors;
        integer clip_count;
        integer min_sample;
        integer max_sample;
        integer difference;
        integer max_difference;

        begin

            errors = 0;
            clip_count = 0;
            max_sample = -32768;
            min_sample = 32767;
            max_difference = 0;

            frequency = 27.5 *
                        (2.0 ** (note / 12.0));

            @(negedge clk);

            note_sel = note;

            phase_inc = $rtoi(
                frequency * 4294967296.0 / FS + 0.5
            );

            if (reset_required) begin

                rst = 1;
                phase = 0;
                sample_en = 0;

                repeat (5) @(negedge clk);
                rst = 0;

            end

            for (integer i = 0;
                 i < NUM_SAMPLES + WARMUP;
                 i++) begin

                generate_sample();

                if (i >= WARMUP) begin

                    total_checked++;

                    // Exact sample comparison

                    if (hybrid_sample !== expected_sample) begin

                        errors++;
                        total_errors++;

                        if (errors <= 5)
                            $display(
                                "MISMATCH: Note=%0d Sample=%0d Hybrid=%0d Reference=%0d",
                                note, i,
                                hybrid_sample,
                                expected_sample
                            );

                    end

                    // Maximum absolute error

                    difference = int'($signed(hybrid_sample))
                               - int'($signed(expected_sample));

                    if (difference < 0)
                        difference = -difference;

                    if (difference > max_difference)
                        max_difference = difference;

                    // Amplitude measurements

                    if ($signed(hybrid_sample) > max_sample)
                        max_sample = $signed(hybrid_sample);

                    if ($signed(hybrid_sample) < min_sample)
                        min_sample = $signed(hybrid_sample);

                    // Clipping detection

                    if (hybrid_sample == 16'sh7FFF ||
                        hybrid_sample == 16'sh8000)
                        clip_count++;

                end
            end

            $display("--------------------------------");

            $display("Note: %0d", note);
            $display("Frequency: %0.3f Hz", frequency);

            if (note >= DPW4_THRESHOLD)
                $display("Algorithm: DPW4");
            else
                $display("Algorithm: DPW2");

            $display("Maximum sample: %0d", max_sample);
            $display("Minimum sample: %0d", min_sample);
            $display("Clipped samples: %0d", clip_count);
            $display("Maximum error: %0d", max_difference);
            $display("Mismatched samples: %0d", errors);

            if (errors == 0)
                $display("PASS: Exact reference match");
            else
                $display("FAIL: Reference mismatch");

        end
    endtask

    initial begin

        $display("================================");
        $display("HYBRID DPW OSCILLATOR TEST");
        $display("================================");

        // Test all 88 notes independently

        for (integer note = 0; note < 88; note++)
            test_note(note, 1);

        // Test dynamic note transitions without reset

        $display("================================");
        $display("TESTING DYNAMIC NOTE TRANSITIONS");
        $display("================================");

        test_note(41, 1);
        test_note(42, 0);
        test_note(43, 0);
        test_note(41, 0);
        test_note(0, 0);
        test_note(87, 0);
        test_note(0, 0);

        // Final summary

        $display("================================");
        $display("TOTAL SAMPLES CHECKED: %0d",
                 total_checked);

        $display("TOTAL ERRORS: %0d",
                 total_errors);

        if (total_errors == 0)
            $display("ALL HYBRID DPW TESTS PASSED");
        else
            $fatal(1, "HYBRID DPW TESTS FAILED");

        $display("================================");

        $finish;

    end

endmodule
