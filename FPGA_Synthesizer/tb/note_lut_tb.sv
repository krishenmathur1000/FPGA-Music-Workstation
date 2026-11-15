`timescale 1ns / 1ps

module note_lut_tb;

    logic [6:0] note_sel;
    logic [31:0] phase_inc;
    logic [31:0] expected_word;
    real expected_freq;

    note_lut dut (
        .note_sel(note_sel),
        .phase_inc(phase_inc)
    );

    initial begin
        for (int i = 0; i < 88; i++) begin
            note_sel = i;
            #10;

            expected_freq = 440.0 *
                (2.0 ** ((i - 48) / 12.0));

            expected_word = $rtoi(
                expected_freq * 4294967296.0
                / 50000.0 + 0.5
            );

            if (phase_inc !== expected_word)
                $fatal(1, "Mismatch at note %0d", i);
        end

        for (int i = 88; i < 128; i++) begin
            note_sel = i;
            #10;

            if (phase_inc !== 32'd2362232)
                $fatal(1, "Invalid fallback");
        end

        $display("ALL TESTS PASSED");
        $finish;
    end

endmodule