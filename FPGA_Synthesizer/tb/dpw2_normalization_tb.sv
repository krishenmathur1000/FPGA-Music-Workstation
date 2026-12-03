`timescale 1ns / 1ps

module dpw2_normalization_tb;

    logic clk = 0;
    logic rst = 1;
    logic sample_en = 1;
    logic [6:0] note_sel = 0;
    logic [31:0] phase_inc;
    logic [31:0] phase;
    logic [23:0] norm_gain;
    logic signed [15:0] dpw_sample;

    always #5 clk = ~clk;

    note_lut notes (
        .note_sel(note_sel),
        .phase_inc(phase_inc)
    );

    phase_accumulator phase_inst (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .phase_inc(phase_inc),
        .phase(phase)
    );

    dpw2_gain_lut gain_inst (
        .note_sel(note_sel),
        .norm_gain(norm_gain)
    );

    dpw2_saw dut (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .phase(phase),
        .norm_gain(norm_gain),
        .sample(dpw_sample)
    );

    task automatic capture_note(
        input logic [6:0] selected_note,
        input string filename
    );
        integer file_handle;
        integer i;
        integer clipped_count;
        integer max_sample;
        integer min_sample;

       
        begin

             max_sample = -32768;
             min_sample = 32767;

            @(negedge clk);
            note_sel = selected_note;
            rst = 1;
            repeat (3) @(negedge clk);
            rst = 0;

            file_handle = $fopen(filename, "w");
            if (file_handle == 0)
                $fatal(1, "Could not open %s", filename);

            clipped_count = 0;
            for (i = 0; i < 8192; i++) begin
                @(posedge clk);
                #1;
                if ($isunknown(dpw_sample))
                    $fatal(1, "Unknown sample for note %0d", selected_note);

                if (dpw_sample > max_sample)
                    max_sample = dpw_sample;

                if (dpw_sample < min_sample)
                    min_sample = dpw_sample;

                if (dpw_sample == 16'sh7FFF || dpw_sample == 16'sh8000)
                    clipped_count = clipped_count + 1;
                $fdisplay(file_handle, "%0d", dpw_sample);
            end
            $fclose(file_handle);
            $display("NOTE %0d: 8192 samples; rail hits=%0d; gain=%0d",
                     selected_note, clipped_count, norm_gain);
            $display("NOTE %0d: Max sample = %0d, Min sample = %0d", selected_note, max_sample, min_sample);
            if (clipped_count != 0)
                $fatal(1, "Clipping detected for note %0d", selected_note);
        end
    endtask

    
initial begin
    for (int n = 0; n < 88; n++) begin
        capture_note(
            n[6:0],
            $sformatf("dpw2_note_%02d.txt", n)
        );
    end

    $display("ALL 88 DPW2 NOTES PASSED");
    $finish;
end

endmodule
