`timescale 1ns/1ps

module piano_voice_tb;

    localparam integer CYCLES_PER_SAMPLE = 128;
    localparam integer EXPECTED_LATENCY = 104;

    logic clk = 0;
    always #5 clk = ~clk;

    logic rst = 1;
    logic sample_en = 0;
    logic gate = 0;
    logic strike = 0;
    logic sustain = 0;

    // A4, 440 Hz at 50 kHz
    logic [6:0] note_sel = 7'd48;
    logic [31:0] phase_inc = 32'd37795712;

    logic signed [15:0] audio_sample;

    logic sample_valid;
    logic active;
    logic [1:0] stage;
    logic [7:0] level;

    integer errors = 0;
    integer latency = -1;
    integer peak = 0;

    integer magnitude;
    integer release_count;
    integer previous_level;

    piano_voice dut (.*);

    task automatic check(
        input logic condition,
        input string message
    );

        if (condition !== 1'b1) begin

            errors++;

            $display("FAIL: %s", message);

        end

    endtask

    // Generate one audio sample and verify latency

    task automatic tick;

        integer valid_count;

        valid_count = 0;

        @(negedge clk);
        sample_en = 1;

        for (int i = 0;
             i < CYCLES_PER_SAMPLE;
             i++) begin

            @(posedge clk);
            #1;

            if (sample_valid) begin

                valid_count++;

                if (latency == -1)
                    latency = i;

                check(
                    i == latency,
                    "Constant processing latency"
                );

                magnitude = int'(audio_sample);

                if (magnitude < 0)
                    magnitude = -magnitude;

                if (magnitude > peak)
                    peak = magnitude;

            end

            if (i == 0) begin

                @(negedge clk);
                sample_en = 0;

            end

        end

        check(
            valid_count == 1,
            "Exactly one output per sample"
        );

    endtask

    initial begin

        repeat (5) @(negedge clk);

        rst = 0;

        // =====================================
        // TEST 1: IDLE
        // =====================================

        repeat (10) tick();

        check(
            audio_sample == 0,
            "Idle silence"
        );

        check(
            !active,
            "Voice inactive"
        );

        $display("TEST 1: Idle complete");

        // =====================================
        // TEST 2: ATTACK
        // =====================================

        gate = 1;

        tick();

        check(
            active,
            "Voice activated"
        );

        check(
            stage == 1,
            "Attack stage"
        );

        repeat (110) tick();

        check(
            stage == 2,
            "Attack completed"
        );

        check(
            peak > 5000,
            "Audible output"
        );

        $display("TEST 2: Attack complete");

        // =====================================
        // TEST 3: DECAY
        // =====================================

        previous_level = level;

        repeat (2000) tick();

        check(
            level < previous_level,
            "Envelope decaying"
        );

        $display("TEST 3: Decay complete");

        // =====================================
        // TEST 4: SUSTAIN PEDAL
        // =====================================

        sustain = 1;
        gate = 0;

        repeat (100) tick();

        check(
            active,
            "Sustain active"
        );

        check(
            stage == 2,
            "Sustain prevents release"
        );

        $display("TEST 4: Sustain complete");

        // =====================================
        // TEST 5: RELEASE
        // =====================================

        sustain = 0;

        tick();

        check(
            stage == 3,
            "Release stage"
        );

        release_count = 0;

        while (active &&
               release_count < 32000) begin

            tick();

            release_count++;

        end

        repeat (5) tick();

        check(
            !active,
            "Release completed"
        );

        check(
            audio_sample == 0,
            "Final silence"
        );

        $display("TEST 5: Release complete");

        // =====================================
        // TEST 6: RETRIGGER
        // =====================================

        gate = 1;

        repeat (110) tick();

        check(
            active,
            "Retrigger successful"
        );

        $display("TEST 6: Retrigger complete");

        // =====================================
        // TEST 7: RESET
        // =====================================

        @(negedge clk);

        rst = 1;

        repeat (5) @(negedge clk);

        rst = 0;
        gate = 0;

        repeat (5) tick();

        check(
            !active,
            "Reset inactive"
        );

        check(
            audio_sample == 0,
            "Reset silence"
        );

        $display("TEST 7: Reset complete");

        // =====================================
        // FINAL RESULTS
        // =====================================

        check(
            latency == EXPECTED_LATENCY,
            "Expected combined latency"
        );

        $display("==============================");

        $display(
            "Latency: %0d cycles",
            latency
        );

        $display(
            "Expected latency: %0d cycles",
            EXPECTED_LATENCY
        );

        $display(
            "Peak amplitude: %0d",
            peak
        );

        $display(
            "Errors: %0d",
            errors
        );

        if (errors == 0)
            $display("ALL PIANO VOICE TESTS PASSED");

        else
            $display("PIANO VOICE TEST FAILED");

        $display("==============================");

        $finish;

    end

    initial begin

        #100ms;

        $display("PIANO VOICE TEST FAILED: timeout");

        $finish;

    end

endmodule