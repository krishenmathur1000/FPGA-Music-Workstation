`timescale 1ns / 1ps

module multi_instrument_tb;

    logic clk = 0;
    logic rst = 1;

    logic gate1 = 0, gate2 = 0;

    logic [6:0] note1, note2;
    logic [1:0] mode1, mode2;
    logic [31:0] phase_inc1, phase_inc2;

    logic sample_en;

    logic signed [15:0] voice1_sample;
    logic signed [15:0] voice2_sample;
    logic signed [15:0] mixed_sample;

    integer errors = 0;
    integer peak1, peak2, peak_mix;
    integer nz1, nz2;
    integer rail_hits;

    integer global_peak = 0;
    integer total_rail_hits = 0;

    integer tests_passed = 0;
    integer tests_run = 0;

    always #5 clk = ~clk;

    // ==============================
    // Note lookup tables
    // ==============================

    note_lut lut1 (
        .note_sel(note1),
        .phase_inc(phase_inc1)
    );

    note_lut lut2 (
        .note_sel(note2),
        .phase_inc(phase_inc2)
    );

    // ==============================
    // Device under test
    // ==============================

    synth_top #(
        .CYCLES_PER_SAMPLE(2000)
    ) dut (
        .clk(clk),
        .rst(rst),

        .gate1(gate1),
        .phase_inc1(phase_inc1),
        .note_sel1(note1),
        .waveform_sel1(mode1),

        .gate2(gate2),
        .phase_inc2(phase_inc2),
        .note_sel2(note2),
        .waveform_sel2(mode2),

        .sample_en(sample_en),
        .voice1_sample(voice1_sample),
        .voice2_sample(voice2_sample),
        .mixed_sample(mixed_sample)
    );

    // ==============================
    // Helper functions
    // ==============================

    function automatic integer magnitude(
        input integer value
    );
        return (value < 0) ? -value : value;
    endfunction

    function automatic string instrument_name(
        input logic [1:0] mode
    );

        case (mode)
            2'b00: return "Piano";
            2'b01: return "Guitar";
            2'b10: return "Drums";
            2'b11: return "DPW";
            default: return "Unknown";
        endcase

    endfunction

    // ==============================
    // Capture and verify audio sample
    // ==============================

    task automatic get_sample;

        integer x1, x2, y;
        integer expected;

        @(posedge sample_en);

        // Allow instrument pipelines to settle
        repeat (1900) @(negedge clk);

        if ($isunknown({
            voice1_sample,
            voice2_sample,
            mixed_sample
        }))
            $fatal(1, "Unknown audio output");

        x1 = $signed(voice1_sample);
        x2 = $signed(voice2_sample);
        y  = $signed(mixed_sample);

        expected = (x1 + x2) >>> 1;

        if (y != expected)
            $fatal(1, "Mixer arithmetic mismatch");

        if (magnitude(x1) > peak1)
            peak1 = magnitude(x1);

        if (magnitude(x2) > peak2)
            peak2 = magnitude(x2);

        if (magnitude(y) > peak_mix)
            peak_mix = magnitude(y);

        if (magnitude(y) > global_peak)
            global_peak = magnitude(y);

        if (x1 != 0)
            nz1++;

        if (x2 != 0)
            nz2++;

        if (x1 == 32767 || x1 == -32768 ||
            x2 == 32767 || x2 == -32768 ||
            y  == 32767 || y  == -32768) begin

            rail_hits++;
            total_rail_hits++;

        end

    endtask

    // ==============================
    // Reset test statistics
    // ==============================

    task automatic reset_statistics;

        peak1 = 0;
        peak2 = 0;
        peak_mix = 0;
        nz1 = 0;
        nz2 = 0;
        rail_hits = 0;

    endtask

    // ==============================
    // Print test results
    // ==============================

    task automatic print_results;

        real headroom;

        $display("Voice 1 peak : %0d", peak1);
        $display("Voice 2 peak : %0d", peak2);
        $display("Mixer peak   : %0d", peak_mix);
        $display("Rail hits    : %0d", rail_hits);

        if (peak_mix > 0) begin

            headroom =
                20.0 * $log10(32768.0 / peak_mix);

            $display("Mixer headroom: %0.2f dB",
                     headroom);

        end

        $display("--------------------------------");

    endtask

    // ==============================
    // Multi-instrument regression
    // ==============================

    task automatic test_pair(
        input logic [1:0] m1,
        input logic [1:0] m2
    );

        tests_run++;

        rst = 1;
        gate1 = 0;
        gate2 = 0;

        mode1 = m1;
        mode2 = m2;

        // Kick and snare for percussion
        // A4 and E5 for melodic instruments

        note1 = (m1 == 2'b10) ? 7'd39 : 7'd48;
        note2 = (m2 == 2'b10) ? 7'd41 : 7'd55;

        reset_statistics();

        repeat (10) @(negedge clk);
        rst = 0;

        // Initial silence

        repeat (8) begin

            get_sample();

            if (mixed_sample != 0 ||
                voice1_sample != 0 ||
                voice2_sample != 0)

                $fatal(1, "Initial silence failed");

        end

        // Independent voice operation

        gate1 = 1;

        repeat (64) begin

            get_sample();

            if (voice2_sample != 0)
                $fatal(1,
                    "Inactive voice produced audio");

        end

        // Activate both voices

        gate2 = 1;

        nz1 = 0;
        nz2 = 0;

        repeat (640)
            get_sample();

        if (nz1 == 0 ||
            nz2 == 0 ||
            rail_hits != 0) begin

            errors++;

            $display("FAIL: %s + %s",
                instrument_name(m1),
                instrument_name(m2));

        end else begin

            tests_passed++;

            $display("PASS: %s + %s",
                instrument_name(m1),
                instrument_name(m2));

        end

        print_results();

        gate1 = 0;
        gate2 = 0;

    endtask

    // ==============================
    // Worst-case headroom testing
    // ==============================

    task automatic stress_test(
        input logic [1:0] mode,
        input logic [6:0] note,
        input integer samples
    );

        tests_run++;

        rst = 1;
        gate1 = 0;
        gate2 = 0;

        // Both voices use identical instruments
        // and identical notes

        mode1 = mode;
        mode2 = mode;

        note1 = note;
        note2 = note;

        reset_statistics();

        repeat (10) @(negedge clk);
        rst = 0;

        // Confirm initial silence

        repeat (8) begin

            get_sample();

            if (voice1_sample != 0 ||
                voice2_sample != 0 ||
                mixed_sample != 0)

                $fatal(1, "Initial silence failed");

        end

        // Simultaneous attack

        gate1 = 1;
        gate2 = 1;

        repeat (samples)
            get_sample();

        $display("STRESS: %s, Note %0d",
            instrument_name(mode), note);

        if (rail_hits != 0 ||
            nz1 == 0 ||
            nz2 == 0) begin

            errors++;
            $display("FAIL");

        end else begin

            tests_passed++;
            $display("PASS");

        end

        print_results();

        gate1 = 0;
        gate2 = 0;

    endtask

    // ==============================
    // Main test sequence
    // ==============================

    initial begin

        @(negedge clk);

        $display("================================");
        $display("MULTI-INSTRUMENT REGRESSION");
        $display("================================");

        // All 16 instrument combinations

        for (int i = 0; i < 4; i++) begin
            for (int j = 0; j < 4; j++) begin

                test_pair(i[1:0], j[1:0]);

            end
        end

        $display("================================");
        $display("WORST-CASE HEADROOM TESTING");
        $display("================================");

        // Piano: A0, A4, C8

        stress_test(2'b00, 7'd0,  4096);
        stress_test(2'b00, 7'd48, 2048);
        stress_test(2'b00, 7'd87, 2048);

        // Guitar: A0, A4, C8

        stress_test(2'b01, 7'd0,  4096);
        stress_test(2'b01, 7'd48, 2048);
        stress_test(2'b01, 7'd87, 2048);

        // Percussion: Kick, Snare, Hi-hat

        stress_test(2'b10, 7'd39, 2048);
        stress_test(2'b10, 7'd41, 2048);
        stress_test(2'b10, 7'd43, 2048);

        // Hybrid DPW: A0, A4, C8

        stress_test(2'b11, 7'd0,  4096);
        stress_test(2'b11, 7'd48, 2048);
        stress_test(2'b11, 7'd87, 2048);

        // Final summary

        $display("================================");
        $display("FINAL TEST SUMMARY");
        $display("================================");

        $display("Tests run       : %0d", tests_run);
        $display("Tests passed    : %0d", tests_passed);
        $display("Total errors    : %0d", errors);
        $display("Total rail hits : %0d", total_rail_hits);
        $display("Global mix peak : %0d", global_peak);

        if (global_peak > 0)

            $display("Minimum headroom: %0.2f dB",
                20.0 * $log10(32768.0 / global_peak));

        if (errors == 0)
            $display("ALL 28 TESTS PASSED");
        else
            $fatal(1, "REGRESSION FAILED");

        $display("================================");

        $finish;

    end

endmodule