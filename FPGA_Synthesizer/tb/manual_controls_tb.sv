`timescale 1ns / 1ps

module manual_controls_tb;

    logic clk = 0;
    logic rst = 1;
    logic [15:0] sw = 0;
    logic [6:0] note_sel;
    logic [1:0] waveform_sel;

    always #5 clk = ~clk;

    manual_controls #(
        .STABLE_CYCLES(4)
    ) dut (
        .clk(clk),
        .rst(rst),
        .sw(sw),
        .note_sel(note_sel),
        .waveform_sel(waveform_sel)
    );

    initial begin
        // Reset
        #20;
        rst = 0;

        // Simulate switch bouncing
        #20; sw = 16'd48;
        #10; sw = 16'd0;
        #10; sw = 16'd48;
        #10; sw = 16'd0;

        #60;
        if (note_sel !== 7'd0)
            $fatal(1, "Debounce failed");

        // Stable note selection: A4
        sw = 16'd48;
        #100;

        if (note_sel !== 7'd48)
            $fatal(1, "Note selection failed");

        // Select sawtooth
        sw[8:7] = 2'b11;
        #100;

        if (waveform_sel !== 2'b11)
            $fatal(1, "Waveform selection failed");

        // Reset verification
        rst = 1;
        #20;

        if ({waveform_sel, note_sel} !== 9'd0)
            $fatal(1, "Reset failed");

        $display("ALL TESTS PASSED");
        $finish;
    end

endmodule