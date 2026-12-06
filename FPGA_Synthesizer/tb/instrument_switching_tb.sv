`timescale 1ns / 1ps

module instrument_switching_tb;

    logic clk = 0;
    logic rst = 1;
    logic sample_en = 0;
    logic gate = 0;

    logic [6:0] note_sel = 0;
    logic [1:0] waveform_sel = 0;
    logic [31:0] phase_inc;

    logic signed [15:0] audio_sample;
    logic signed [15:0] expected_sample;

    integer errors = 0;
    integer nonzero_count;
    integer peak = 0;
    integer rail_hits = 0;
    integer kick_hits = 0;

    integer instrument_peak [0:3];

    localparam integer SAMPLE_PERIOD = 2000;

    always #5 clk = ~clk;

    note_lut notes (
        .note_sel(note_sel),
        .phase_inc(phase_inc)
    );

    synth_voice dut (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .gate(gate),
        .phase_inc(phase_inc),
        .note_sel(note_sel),
        .waveform_sel(waveform_sel),
        .audio_sample(audio_sample)
    );

    // ==============================
    // Monitor drum trigger events
    // ==============================

    always @(posedge clk) begin
        if (rst)
            kick_hits <= 0;
        else if (sample_en &&
                 dut.drum_inst.kick_trigger)
            kick_hits <= kick_hits + 1;
    end

    // ==============================
    // Capture and verify audio sample
    // ==============================

    task automatic get_sample;

        integer valid_count;
        integer magnitude;

        valid_count = 0;
        sample_en = 1;

        for (int i = 0; i < SAMPLE_PERIOD; i++) begin

            @(negedge clk);
            sample_en = 0;

            case (waveform_sel)

                2'b00:
                    if (dut.piano_valid)
                        valid_count++;

                2'b01:
                    if (dut.guitar_valid)
                        valid_count++;

                2'b10:
                    if (dut.drum_valid)
                        valid_count++;

                2'b11:
                    if (dut.sample_valid)
                        valid_count++;

            endcase

        end

        if (valid_count != 1)
            $fatal(1, "Invalid sample timing, mode=%b",
                   waveform_sel);

        if ($isunknown(audio_sample))
            $fatal(1, "Unknown audio output");

        if (dut.output_mode !== waveform_sel)
            $fatal(1, "Instrument switching failed");

        // Verify instrument routing and gain

        case (waveform_sel)

            2'b00:
                expected_sample = dut.piano_sample;

            2'b01:
                expected_sample = dut.guitar_sample;

            2'b10:
                expected_sample = dut.drum_sample <<< 1;

            2'b11:
                expected_sample = dut.product >>> 16;

            default:
                expected_sample = 16'sd0;

        endcase

        if (audio_sample !== expected_sample)
            $fatal(1, "Instrument gain or MUX mismatch");

        // Confirm drum scaling remains safe

        if (waveform_sel == 2'b10) begin

            if ($signed(dut.drum_sample) > 16383 ||
                $signed(dut.drum_sample) < -16384)

                $fatal(1, "Drum gain overflow risk");

        end

        magnitude = $signed(audio_sample);

        if (magnitude < 0)
            magnitude = -magnitude;

        if (magnitude > peak)
            peak = magnitude;

        if (magnitude > instrument_peak[waveform_sel])
            instrument_peak[waveform_sel] = magnitude;

        if (audio_sample == 16'sh7FFF ||
            audio_sample == 16'sh8000)
            rail_hits++;

    endtask

    // ==============================
    // Test result helper
    // ==============================

    task automatic check(
        input logic condition,
        input string test_name
    );

        if (condition === 1'b1)
            $display("PASS: %s", test_name);
        else begin

            $display("FAIL: %s", test_name);
            errors++;

        end

    endtask

    // ==============================
    // Individual instrument test
    // ==============================

    task automatic test_instrument(
        input logic [1:0] mode,
        input logic [6:0] note,
        input string name
    );

        gate = 0;

        repeat (4)
            get_sample();

        waveform_sel = mode;
        note_sel = note;
        gate = 1;

        nonzero_count = 0;

        repeat (256) begin

            get_sample();

            if (audio_sample != 0)
                nonzero_count++;

        end

        check(nonzero_count > 0, name);

        gate = 0;

        repeat (4)
            get_sample();

    endtask

    // ==============================
    // Main test sequence
    // ==============================

    initial begin

        for (int i = 0; i < 4; i++)
            instrument_peak[i] = 0;

        repeat (10) @(negedge clk);
        rst = 0;

        // TEST 1: Initial silence

        repeat (16) begin

            get_sample();

            if (audio_sample !== 16'sd0)
                $fatal(1, "Initial silence failed");

        end

        $display("PASS: Initial silence");

        // TEST 2: Piano

        test_instrument(
            2'b00, 7'd48, "Piano A4"
        );

        // TEST 3: Guitar

        test_instrument(
            2'b01, 7'd48, "Guitar A4"
        );

        // TEST 4: Maximum guitar delay

        test_instrument(
            2'b01, 7'd0, "Guitar A0 initialization"
        );

        // TEST 5: Kick drum

        test_instrument(
            2'b10, 7'd39, "Kick drum"
        );

        check(kick_hits == 1,
              "Kick one-shot triggering");

        // TEST 6: Snare

        test_instrument(
            2'b10, 7'd41, "Snare drum"
        );

        // TEST 7: Hi-hat

        test_instrument(
            2'b10, 7'd43, "Hi-hat"
        );

        // TEST 8: Hybrid DPW

        test_instrument(
            2'b11, 7'd48, "Hybrid DPW"
        );

        // TEST 9: Live instrument switching

        gate = 1;
        note_sel = 7'd39;

        for (int mode = 0; mode < 4; mode++) begin

            waveform_sel = mode[1:0];

            nonzero_count = 0;

            repeat (128) begin

                get_sample();

                if (audio_sample != 0)
                    nonzero_count++;

            end

            check(nonzero_count > 0,
                  $sformatf("Live switching mode %b",
                            waveform_sel));

        end

        gate = 0;

        check(rail_hits == 0,
              "No full-scale rail hits");

        $display("PASS: Sample timing");
        $display("PASS: Instrument MUX routing");
        $display("PASS: Instrument gain scaling");

        // ==============================
        // Final report
        // ==============================

        $display("==============================");
        $display("INSTRUMENT GAIN RESULTS");
        $display("==============================");

        $display("Piano peak  : %0d",
                 instrument_peak[0]);

        $display("Guitar peak : %0d",
                 instrument_peak[1]);

        $display("Drum peak   : %0d",
                 instrument_peak[2]);

        $display("DPW peak    : %0d",
                 instrument_peak[3]);

        $display("------------------------------");

        $display("Global peak : %0d", peak);
        $display("Rail hits   : %0d", rail_hits);
        $display("Total errors: %0d", errors);

        if (peak > 0)
            $display("Minimum headroom: %0.2f dB",
                20.0 * $log10(32768.0 / peak));

        if (errors == 0)
            $display("ALL INSTRUMENT TESTS PASSED");
        else
            $fatal(1, "INSTRUMENT TESTS FAILED");

        $display("==============================");

        $finish;

    end

endmodule