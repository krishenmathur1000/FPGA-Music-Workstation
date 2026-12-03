
`timescale 1ns / 1ps

module dpw_comparison_tb;

    logic clk = 0;
    logic rst = 1;
    logic sample_en = 0;

    logic [31:0] phase = 0;
    logic [31:0] phase_inc;
    logic [6:0] note_sel;

    logic [23:0] dpw2_gain;
    logic [31:0] dpw4_gain;

    logic signed [15:0] dpw2_sample;
    logic signed [15:0] dpw4_sample;

    localparam integer FS = 50000;
    localparam integer NUM_SAMPLES = 32768;
    localparam integer WARMUP = 16;

    always #5 clk = ~clk;

    // DPW2 normalization LUT
    dpw2_gain_lut lut2 (
        .note_sel(note_sel),
        .norm_gain(dpw2_gain)
    );

    // DPW4 normalization LUT
    dpw4_gain_lut lut4 (
        .note_sel(note_sel),
        .norm_gain(dpw4_gain)
    );

    // DPW2 oscillator
    dpw2_saw dut2 (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .phase(phase),
        .norm_gain(dpw2_gain),
        .sample(dpw2_sample)
    );

    // DPW4 oscillator
    dpw4_saw dut4 (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .phase(phase),
        .norm_gain(dpw4_gain),
        .sample(dpw4_sample)
    );

    task automatic test_note(input integer note);

        real frequency;

        integer file2;
        integer file4;

        integer max2;
        integer min2;
        integer max4;
        integer min4;

        integer clip2;
        integer clip4;

        string filename2;
        string filename4;

        begin

            frequency = 27.5 * (2.0 ** (note / 12.0));

            @(negedge clk);

            rst = 1;
            phase = 0;
            sample_en = 0;
            note_sel = note;

            phase_inc = $rtoi(
                frequency * 4294967296.0 / FS + 0.5
            );

            repeat (5) @(negedge clk);
            rst = 0;

            max2 = -32768;
            min2 = 32767;
            max4 = -32768;
            min4 = 32767;

            clip2 = 0;
            clip4 = 0;

            filename2 = $sformatf(
                "dpw2_note_%0d.txt", note
            );

            filename4 = $sformatf(
                "dpw4_note_%0d.txt", note
            );

            file2 = $fopen(filename2, "w");
            file4 = $fopen(filename4, "w");

            if (file2 == 0 || file4 == 0)
                $fatal(1, "Cannot open output files");

            for (integer i = 0;
                 i < NUM_SAMPLES + WARMUP;
                 i++) begin

                @(negedge clk);
                sample_en = 1;

                @(negedge clk);
                sample_en = 0;
                phase = phase + phase_inc;

                // Allow both pipelines to finish
                repeat (8) @(posedge clk);
                #1;

                if (i >= WARMUP) begin

                    $fdisplay(file2, "%0d",
                              $signed(dpw2_sample));

                    $fdisplay(file4, "%0d",
                              $signed(dpw4_sample));

                    // DPW2 amplitude measurements
                    if ($signed(dpw2_sample) > max2)
                        max2 = $signed(dpw2_sample);

                    if ($signed(dpw2_sample) < min2)
                        min2 = $signed(dpw2_sample);

                    // DPW4 amplitude measurements
                    if ($signed(dpw4_sample) > max4)
                        max4 = $signed(dpw4_sample);

                    if ($signed(dpw4_sample) < min4)
                        min4 = $signed(dpw4_sample);

                    // Clipping detection
                    if (dpw2_sample == 16'sh7FFF ||
                        dpw2_sample == 16'sh8000)
                        clip2++;

                    if (dpw4_sample == 16'sh7FFF ||
                        dpw4_sample == 16'sh8000)
                        clip4++;

                end
            end

            $fclose(file2);
            $fclose(file4);

            $display("--------------------------------");
            $display("Note: %0d", note);
            $display("Frequency: %0.3f Hz", frequency);

            $display("DPW2: Min=%0d Max=%0d Clips=%0d",
                     min2, max2, clip2);

            $display("DPW4: Min=%0d Max=%0d Clips=%0d",
                     min4, max4, clip4);

        end
    endtask

    initial begin

        for (integer note = 0; note < 88; note++)
            test_note(note);

        $display("================================");
        $display("ALL 88 NOTES TESTED");
        $display("DPW COMPARISON COMPLETE");
        $display("================================");

        $finish;

    end

endmodule
