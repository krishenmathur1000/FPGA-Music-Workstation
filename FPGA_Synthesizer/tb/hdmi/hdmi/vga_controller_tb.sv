// vga_controller_tb.sv
// Self-checking testbench for the reused ECE385 Lab 7 vga_controller (640x480).
// Checks over one full frame (after reset):
//   - line length 800 clocks, frame length 525 lines
//   - hs low exactly when drawX in [656, 751]  (96 clocks per line)
//   - vs: the module registers vs from (vc+1), so vs is low on the clock AFTER
//     vc was 489 or 490, i.e. the pulse covers lines 489-490 (one line earlier
//     than its own comment states). Still 2 lines; Lab 7 monitors locked with it.
//     This TB checks the actual behavior; the quirk is documented, not changed.
//   - active_nblank high exactly when drawX < 640 and drawY < 480
//   - 640*480 = 307200 active pixels per frame
// Runs in Icarus Verilog:  iverilog -g2012 -o sim ... && vvp sim
`timescale 1ns/1ps

module vga_controller_tb;

    logic       pixel_clk = 1'b0;
    logic       reset;
    logic       hs, vs, active_nblank, sync;
    logic [9:0] drawX, drawY;

    vga_controller dut (
        .pixel_clk     (pixel_clk),
        .reset         (reset),
        .hs            (hs),
        .vs            (vs),
        .active_nblank (active_nblank),
        .sync          (sync),
        .drawX         (drawX),
        .drawY         (drawY)
    );

    always #20 pixel_clk = ~pixel_clk;   // 25 MHz

    localparam integer H_TOTAL = 800;
    localparam integer V_TOTAL = 525;
    localparam integer FRAME   = H_TOTAL * V_TOTAL;

    integer errors = 0;
    integer active_count = 0;
    integer hs_low_count = 0;
    integer vs_low_lines = 0;
    integer i;
    logic   exp_hs, exp_vs, exp_de;
    logic [9:0] prevY, startX, startY;

    task automatic check(input logic cond, input string msg);
        if (!cond) begin
            errors++;
            if (errors <= 10)
                $display("ERROR @ x=%0d y=%0d: %s", drawX, drawY, msg);
        end
    endtask

    initial begin
        reset = 1'b1;
        repeat (4) @(posedge pixel_clk);
        #1 reset = 1'b0;

        // Wait for the first line wrap so registered hs/vs have settled.
        @(posedge pixel_clk);
        wait (drawX == 0 && drawY == 0);
        @(negedge pixel_clk);
        startX = drawX; startY = drawY;

        for (i = 0; i < FRAME; i++) begin
            prevY = drawY;                 // vc value seen by the vs register
            @(posedge pixel_clk); #1;

            exp_hs = !((drawX >= 656) && (drawX <= 751));
            exp_vs = !((prevY == 489) || (prevY == 490));
            exp_de =  (drawX < 640) && (drawY < 480);

            check(hs == exp_hs,            "hs mismatch");
            check(vs == exp_vs,            "vs mismatch");
            check(active_nblank == exp_de, "active_nblank mismatch");
            check(sync == 1'b0,            "sync should be tied low");
            check(drawX < H_TOTAL,         "drawX out of range");
            check(drawY < V_TOTAL,         "drawY out of range");

            if (active_nblank) active_count++;
            if (!hs)           hs_low_count++;
            if (!vs && drawX == 1) vs_low_lines++;
        end

        // After exactly 800*525 clocks the counters must be back where they started.
        check(drawX == startX && drawY == startY, "frame period is not 800x525");

        check(active_count == 640*480,   "active pixel count != 307200");
        check(hs_low_count == 96*V_TOTAL,"hs low count != 96 per line");
        check(vs_low_lines == 2,         "vs low lines != 2");

        $display("active=%0d hs_low=%0d vs_lines=%0d", active_count, hs_low_count, vs_low_lines);
        if (errors == 0) $display("VGA_CONTROLLER_TB PASSED");
        else             $display("VGA_CONTROLLER_TB FAILED with %0d errors", errors);
        $finish;
    end

endmodule
