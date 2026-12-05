`timescale 1ns / 1ps

module guitar_voice_tb;

    logic clk = 0;
    logic rst = 1;
    logic sample_en = 0;
    logic gate = 0;

    logic [6:0] note_sel = 0;

    logic signed [15:0] audio_sample;
    logic sample_valid;

    logic signed [15:0] captured;

    integer errors = 0;

    longint signed held_energy;
    longint signed release_energy;

    always #5 clk = ~clk;

    guitar_voice dut (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .gate(gate),
        .note_sel(note_sel),
        .audio_sample(audio_sample),
        .sample_valid(sample_valid)
    );

    // Generate an accelerated audio sample strobe.
    task automatic get_sample(
        output logic signed [15:0] value
    );

        integer valid_count;

        valid_count = 0;
        value = 0;

        @(negedge clk);
        sample_en = 1;

        @(negedge clk);
        sample_en = 0;

        repeat (15) begin

            if (sample_valid === 1'b1) begin

                valid_count++;
                value = audio_sample;

                if ($isunknown(audio_sample)) begin
                    $display("FAIL: Unknown sample");
                    errors++;
                end

                if ($signed(audio_sample) > 16384 ||
                    $signed(audio_sample) < -16384) begin
                    $display("FAIL: Headroom exceeded");
                    errors++;
                end

            end

            @(negedge clk);

        end

        if (valid_count != 1) begin
            $display("FAIL: Invalid sample timing");
            errors++;
        end

    endtask

    // Reset and initialize a plucked string.
    task automatic pluck(
        input logic [6:0] note
    );

        @(negedge clk);
        rst = 1;
        gate = 0;
        sample_en = 0;

        repeat (5) @(negedge clk);

        rst = 0;
        note_sel = note;
        gate = 1;

        get_sample(captured);

        // Allow the entire BRAM delay line to fill.
        repeat (2048) @(negedge clk);

    endtask

    // Export samples for FFT analysis.
    task automatic capture_note(
        input logic [6:0] note,
        input string filename,
        input string note_name
    );

        integer fd;
        integer nonzero_count;
        integer peak;
        integer magnitude;

        pluck(note);

        fd = $fopen(filename, "w");

        if (fd == 0)
            $fatal(1, "Cannot open capture file");

        nonzero_count = 0;
        peak = 0;

        repeat (16384) begin

            get_sample(captured);

            $fdisplay(fd, "%0d", $signed(captured));

            if (captured != 0)
                nonzero_count++;

            magnitude = $signed(captured);

            if (magnitude < 0)
                magnitude = -magnitude;

            if (magnitude > peak)
                peak = magnitude;

        end

        $fclose(fd);

        if (nonzero_count == 0) begin

            $display("FAIL: %s silent", note_name);
            errors++;

        end else begin

            $display("PASS: %s, peak = %0d",
                     note_name, peak);

        end

    endtask

    task automatic measure_energy(
        input integer count,
        output longint signed energy
    );

        integer signed value;

        energy = 0;

        repeat (count) begin

            get_sample(captured);

            value = $signed(captured);

            energy += value * value;

        end

    endtask

    initial begin

        repeat (10) @(negedge clk);
        rst = 0;

        // Test 1: Initial silence
        repeat (256) begin

            get_sample(captured);

            if (captured !== 16'sd0)
                errors++;

        end

        $display("Initial silence test complete");

        // Tests 2-5: Note range and sample captures
        capture_note(7'd0,  "guitar_A0.txt", "A0");
        capture_note(7'd19, "guitar_E2.txt", "E2");
        capture_note(7'd48, "guitar_A4.txt", "A4");
        capture_note(7'd87, "guitar_C8.txt", "C8");

        // Test 6: String damping and release
        pluck(7'd48);

        measure_energy(1024, held_energy);

        gate = 0;

        repeat (16000)
            get_sample(captured);

        measure_energy(1024, release_energy);

        $display("Held energy: %0d", held_energy);
        $display("Release energy: %0d", release_energy);

        if (held_energy > 0 &&
            release_energy < held_energy / 10) begin

            $display("PASS: String release");

        end else begin

            $display("FAIL: String release");
            errors++;

        end

        $display("==============================");
        $display("Total errors: %0d", errors);

        if (errors == 0)
            $display("ALL GUITAR TESTS PASSED");
        else
            $fatal(1, "GUITAR TESTS FAILED");

        $display("==============================");

        $finish;

    end

endmodule