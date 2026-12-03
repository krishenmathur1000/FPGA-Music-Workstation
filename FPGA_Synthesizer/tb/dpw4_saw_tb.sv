
`timescale 1ns / 1ps

module dpw4_saw_tb;

    logic clk = 0;
    logic rst = 1;
    logic sample_en = 0;

    logic [31:0] phase = 0;
    logic [6:0] note_sel;
    logic [31:0] norm_gain;
    logic signed [15:0] sample;

    always #5 clk = ~clk;

    dpw4_gain_lut gain_lut (
        .note_sel(note_sel),
        .norm_gain(norm_gain)
    );

    dpw4_saw dut (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .phase(phase),
        .norm_gain(norm_gain),
        .sample(sample)
    );

    task automatic test_note(
        input integer note,
        input real frequency,
        input string filename
    );

        logic [31:0] phase_inc;
        integer file;
        integer max_sample;
        integer min_sample;
        integer clip_count;

        begin
            @(negedge clk);
            rst = 1;
            phase = 0;
            note_sel = note;
            sample_en = 0;

            phase_inc = $rtoi(
                frequency * 4294967296.0 / 50000.0 + 0.5
            );

            repeat (5) @(negedge clk);
            rst = 0;

            max_sample = -32768;
            min_sample = 32767;
            clip_count = 0;

            file = $fopen(filename, "w");

            if (file == 0)
                $fatal(1, "Cannot open output file");

            for (integer i = 0; i < 8200; i++) begin

                @(negedge clk);
                sample_en = 1;

                @(negedge clk);
                sample_en = 0;
                phase = phase + phase_inc;

                repeat (8) @(posedge clk);
                #1;

                // Ignore startup samples
                if (i >= 8) begin

                    $fdisplay(file, "%0d", $signed(sample));

                    if ($signed(sample) > max_sample)
                        max_sample = $signed(sample);

                    if ($signed(sample) < min_sample)
                        min_sample = $signed(sample);

                    if (sample == 16'sh7FFF ||
                        sample == 16'sh8000)
                        clip_count++;
                end
            end

            $fclose(file);

            $display("---------------------------");
            $display("Note: %0d", note);
            $display("Frequency: %f Hz", frequency);
            $display("Normalization gain: %0d", norm_gain);
            $display("Maximum sample: %0d", max_sample);
            $display("Minimum sample: %0d", min_sample);
            $display("Clipped samples: %0d", clip_count);

            if (max_sample <= 0 || min_sample >= 0)
                $error("Invalid bipolar waveform");

            if (clip_count > 0)
                $display("WARNING: Clipping detected");
            else
                $display("PASS: No clipping");

        end
    endtask

    initial begin

        test_note(0, 27.5, "dpw4_A0.txt");
        test_note(48, 440.0, "dpw4_A4.txt");
        test_note(87, 4186.009, "dpw4_C8.txt");

        $display("DPW4 TESTING COMPLETE");
        $finish;

    end

endmodule
