`timescale 1ns / 1ps

module drum_engines_tb;

    logic clk = 0;
    logic rst = 1;
    logic sample_en = 0;

    logic [2:0] trigger = 0;
    logic [2:0] valid;

    logic signed [15:0] audio [0:2];
    logic signed [15:0] captured [0:2];

    integer errors = 0;
    integer fd [0:2];
    integer peak [0:2];

    longint signed early_energy [0:2];
    longint signed late_energy [0:2];

    string names [0:2] = '{
        "Kick", "Snare", "Hi-hat"
    };

    always #5 clk = ~clk;

    drum_kick kick_inst (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .trigger(trigger[0]),
        .audio_sample(audio[0]),
        .sample_valid(valid[0])
    );

    drum_snare snare_inst (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .trigger(trigger[1]),
        .audio_sample(audio[1]),
        .sample_valid(valid[1])
    );

    drum_hihat hihat_inst (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .trigger(trigger[2]),
        .audio_sample(audio[2]),
        .sample_valid(valid[2])
    );

    // Accelerated audio sample strobe
    task automatic get_sample(
        input logic [2:0] hit
    );

        integer valid_count [0:2];

        for (int i = 0; i < 3; i++) begin
            valid_count[i] = 0;
            captured[i] = 0;
        end

        @(negedge clk);
        trigger = hit;
        sample_en = 1;

        @(negedge clk);
        sample_en = 0;
        trigger = 0;

        repeat (15) begin

            for (int i = 0; i < 3; i++) begin

                if (valid[i] === 1'b1) begin

                    valid_count[i]++;
                    captured[i] = audio[i];

                    if ($isunknown(audio[i]))
                        $fatal(1, "Unknown audio sample");

                    if ($signed(audio[i]) > 16384 ||
                        $signed(audio[i]) < -16384)
                        $fatal(1, "Headroom exceeded");

                end
            end

            @(negedge clk);
        end

        for (int i = 0; i < 3; i++) begin
            if (valid_count[i] != 1)
                $fatal(1, "Invalid sample timing: %s",
                       names[i]);
        end

    endtask

    initial begin

        integer magnitude;
        integer value;
        integer nonzero_count;

        repeat (10) @(negedge clk);
        rst = 0;

        // TEST 1: Initial silence
        repeat (256) begin

            get_sample(3'b000);

            for (int i = 0; i < 3; i++)
                if (captured[i] !== 16'sd0)
                    $fatal(1, "Initial silence failed");

        end

        $display("PASS: Initial silence");

        // TEST 2: Independent triggers
        for (int d = 0; d < 3; d++) begin

            @(negedge clk);
            rst = 1;
            repeat (5) @(negedge clk);
            rst = 0;

            get_sample(3'b001 << d);

            nonzero_count = 0;

            repeat (512) begin

                get_sample(3'b000);

                if (captured[d] != 0)
                    nonzero_count++;

                for (int i = 0; i < 3; i++)
                    if (i != d && captured[i] != 0)
                        $fatal(1, "Trigger leakage");

            end

            if (nonzero_count == 0)
                $fatal(1, "Silent drum: %s", names[d]);

            $display("PASS: Independent %s trigger",
                     names[d]);

        end

        // Reset before waveform capture
        @(negedge clk);
        rst = 1;
        repeat (5) @(negedge clk);
        rst = 0;

        fd[0] = $fopen("drum_kick.txt", "w");
        fd[1] = $fopen("drum_snare.txt", "w");
        fd[2] = $fopen("drum_hihat.txt", "w");

        for (int i = 0; i < 3; i++) begin

            if (fd[i] == 0)
                $fatal(1, "Cannot open capture file");

            peak[i] = 0;
            early_energy[i] = 0;
            late_energy[i] = 0;

        end

        // TEST 3: Trigger all drums
        get_sample(3'b111);

        // Capture 440 ms of audio at 50 kHz
        for (int n = 0; n < 22000; n++) begin

            get_sample(3'b000);

            for (int i = 0; i < 3; i++) begin

                value = $signed(captured[i]);

                $fdisplay(fd[i], "%0d", value);

                magnitude = (value < 0)
                            ? -value : value;

                if (magnitude > peak[i])
                    peak[i] = magnitude;

                if (n < 1024)
                    early_energy[i] += value * value;

                if (n >= 4096 && n < 5120)
                    late_energy[i] += value * value;

                // All drums must eventually become silent
                if (n >= 21000 && value != 0)
                    $fatal(1, "Decay timeout: %s",
                           names[i]);

            end
        end

        for (int i = 0; i < 3; i++) begin

            $fclose(fd[i]);

            $display("%s peak: %0d",
                     names[i], peak[i]);

            $display("Early energy: %0d",
                     early_energy[i]);

            $display("Late energy: %0d",
                     late_energy[i]);

            if (early_energy[i] > 0 &&
                late_energy[i] < early_energy[i] / 4)
                $display("PASS: %s decay", names[i]);

            else begin
                $display("FAIL: %s decay", names[i]);
                errors++;
            end

        end

        // TEST 4: Retrigger during an active hit
        get_sample(3'b111);

        repeat (100)
            get_sample(3'b000);

        get_sample(3'b111);

        for (int i = 0; i < 3; i++)
            if (captured[i] != 0)
                $fatal(1, "Retrigger reset failed");

        repeat (256)
            get_sample(3'b000);

        for (int i = 0; i < 3; i++)
            if (captured[i] == 0)
                $fatal(1, "Retrigger output silent");

        $display("PASS: Retriggering");

        $display("==============================");
        $display("Total errors: %0d", errors);

        if (errors == 0)
            $display("ALL DRUM TESTS PASSED");
        else
            $fatal(1, "DRUM TESTS FAILED");

        $display("==============================");

        $finish;

    end

endmodule