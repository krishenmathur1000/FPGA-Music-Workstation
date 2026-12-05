`timescale 1ns / 1ps

module drum_voice_tb;

    logic clk = 0;
    logic rst = 1;
    logic sample_en = 0;
    logic gate = 0;

    logic [6:0] note_sel = 0;
    logic signed [15:0] audio_sample;
    logic sample_valid;

    logic signed [15:0] captured;

    localparam logic [6:0] KICK  = 7'd39;
    localparam logic [6:0] SNARE = 7'd41;
    localparam logic [6:0] HIHAT = 7'd43;

    integer kick_hits = 0;
    integer snare_hits = 0;
    integer hihat_hits = 0;

    integer peak = 0;
    integer errors = 0;
    integer overlap_count = 0;

    longint signed energy;

    always #5 clk = ~clk;

    drum_voice dut (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .gate(gate),
        .note_sel(note_sel),
        .audio_sample(audio_sample),
        .sample_valid(sample_valid)
    );

    // Monitor internal trigger events
    always @(posedge clk) begin
        if (rst) begin
            kick_hits  <= 0;
            snare_hits <= 0;
            hihat_hits <= 0;
        end else if (sample_en) begin
            if (dut.kick_trigger)
                kick_hits <= kick_hits + 1;

            if (dut.snare_trigger)
                snare_hits <= snare_hits + 1;

            if (dut.hihat_trigger)
                hihat_hits <= hihat_hits + 1;
        end
    end

    // Accelerated sample generation
    task automatic get_sample;

        integer valid_count;
        integer magnitude;
        integer signed expected;

        valid_count = 0;
        captured = 0;

        @(negedge clk);
        sample_en = 1;

        @(negedge clk);
        sample_en = 0;

        repeat (15) begin

            if (sample_valid === 1'b1) begin

                valid_count++;
                captured = audio_sample;

                if ($isunknown(audio_sample))
                    $fatal(1, "Unknown audio sample");

                magnitude = $signed(captured);

                if (magnitude < 0)
                    magnitude = -magnitude;

                if (magnitude > peak)
                    peak = magnitude;

                if (magnitude > 16384)
                    $fatal(1, "Headroom exceeded");

                // Verify mixer arithmetic
                expected = $signed(dut.kick_q);
                expected += $signed(dut.snare_q);
                expected += $signed(dut.hihat_q);

                expected = (expected >>> 2)
                         + (expected >>> 3);

                if (expected > 16383)
                    expected = 16383;
                else if (expected < -16384)
                    expected = -16384;

                if ($signed(captured) != expected)
                    $fatal(1, "Mixer arithmetic failed");

                // Detect simultaneous percussion
                if (dut.kick_q != 0 &&
                    dut.snare_q != 0 &&
                    dut.hihat_q != 0)
                    overlap_count++;

            end

            @(negedge clk);

        end

        if (valid_count != 1)
            $fatal(1, "Sample synchronization failed");

    endtask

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

    initial begin

        repeat (10) @(negedge clk);
        rst = 0;

        // TEST 1: Initial silence
        repeat (256) begin
            get_sample();

            if (captured !== 16'sd0)
                $fatal(1, "Initial silence failed");
        end

        $display("PASS: Initial silence");

        // TEST 2: Invalid note rejection
        note_sel = 7'd20;
        gate = 1;

        repeat (256) begin
            get_sample();

            if (captured !== 16'sd0)
                $fatal(1, "Invalid note produced audio");
        end

        check(kick_hits == 0 &&
              snare_hits == 0 &&
              hihat_hits == 0,
              "Invalid note rejection");

        gate = 0;
        get_sample();

        // TEST 3: Kick and held-key behavior
        note_sel = KICK;
        gate = 1;

        get_sample();

        energy = 0;

        repeat (512) begin
            get_sample();
            energy += longint'($signed(captured))
                    * longint'($signed(captured));
        end

        check(energy > 0, "Kick output");
        check(kick_hits == 1, "Held key does not retrigger");

        // TEST 4: Change note while gate is held
        note_sel = SNARE;

        get_sample();

        repeat (256)
            get_sample();

        check(snare_hits == 1, "Snare note selection");

        // TEST 5: Add hi-hat while other drums decay
        note_sel = HIHAT;

        get_sample();

        repeat (512)
            get_sample();

        check(hihat_hits == 1, "Hi-hat note selection");

        check(overlap_count > 0,
              "Simultaneous kick, snare and hi-hat");

        // TEST 6: Release and retrigger
        gate = 0;
        get_sample();

        note_sel = KICK;
        gate = 1;
        get_sample();

        repeat (256)
            get_sample();

        check(kick_hits == 2, "Kick retriggering");

        // TEST 7: Complete decay
        gate = 0;

        repeat (22000)
            get_sample();

        repeat (256) begin

            get_sample();

            if (captured !== 16'sd0)
                $fatal(1, "Final silence failed");

        end

        $display("PASS: Complete decay");
        $display("PASS: Mixer arithmetic");
        $display("PASS: Sample synchronization");
        $display("PASS: Headroom");

        $display("==============================");
        $display("Peak amplitude: %0d", peak);
        $display("Overlapping samples: %0d", overlap_count);

        $display("Kick hits: %0d", kick_hits);
        $display("Snare hits: %0d", snare_hits);
        $display("Hi-hat hits: %0d", hihat_hits);

        $display("Total errors: %0d", errors);

        if (errors == 0)
            $display("ALL DRUM VOICE TESTS PASSED");
        else
            $fatal(1, "DRUM VOICE TESTS FAILED");

        $display("==============================");

        $finish;

    end

endmodule