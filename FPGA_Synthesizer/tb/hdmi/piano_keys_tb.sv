// piano_keys_tb.sv
// Exhaustive check of piano_keys against an independent rectangle model.
//
// The reference model lists the 15 white-key and 10 black-key rectangles
// explicitly (no divide-by-42 trick, no modulo), so it checks the DUT's
// arithmetic as well as its geometry. Every pixel of the bottom part of
// the screen (x 0..799, y 330..479, including blanking columns) is driven
// once per clock; the outputs are compared two clocks later.
// Repeated for several keys_down patterns (none, all, single keys, random).
`timescale 1ns/1ps

module piano_keys_tb;

    localparam integer X0 = 5, TOP = 344, BLACK_BOT = 423, BOT = 471;

    logic pix_clk = 0;
    always #20 pix_clk = ~pix_clk;

    logic        rst = 1;
    logic [9:0]  drawX = 0, drawY = 0;
    logic [24:0] keys_down = 0;
    logic        white_on, black_on, pressed_on;

    piano_keys #(.X0(X0), .TOP(TOP), .BLACK_BOT(BLACK_BOT), .BOT(BOT)) dut (
        .pix_clk(pix_clk), .rst(rst), .drawX(drawX), .drawY(drawY),
        .keys_down(keys_down),
        .white_on(white_on), .black_on(black_on), .pressed_on(pressed_on)
    );

    integer errors = 0, checked = 0;
    task automatic err(input string msg);
        errors++;
        if (errors <= 15) $display("ERROR: %s", msg);
    endtask

    // ---------------- reference model ----------------
    // returns {white, black, semitone[4:0]} ; semitone valid if white|black
    integer white_semi [0:6] = '{0, 2, 4, 5, 7, 9, 11};
    integer black_off  [0:4] = '{0, 1, 3, 4, 5};     // white key the black follows
    integer black_semi [0:4] = '{1, 3, 6, 8, 10};

    task automatic ref_pixel(input integer x, input integer y,
                             output logic w, output logic b, output integer s);
        integer i, o, k, bx;
        w = 0; b = 0; s = 0;
        // black keys are on top
        for (o = 0; o < 2; o++)
            for (k = 0; k < 5; k++) begin
                bx = X0 + 29 + 42 * (7 * o + black_off[k]);
                if (x >= bx && x <= bx + 25 && y >= TOP && y <= BLACK_BOT) begin
                    b = 1; s = 12 * o + black_semi[k];
                end
            end
        if (!b)
            for (i = 0; i < 15; i++)
                if (x >= X0 + 42 * i && x <= X0 + 42 * i + 40 && y >= TOP && y <= BOT) begin
                    w = 1; s = 12 * (i / 7) + white_semi[i % 7];
                end
    endtask

    // ---------------- streaming check ----------------
    logic   exp_w [0:2], exp_b [0:2], exp_p [0:2];
    integer exp_x [0:2], exp_y [0:2];
    integer n_white_px, n_black_px;

    task automatic sweep(input logic [24:0] pattern, input string name);
        integer x, y, s, d;
        logic   w, b;
        keys_down = pattern;
        n_white_px = 0; n_black_px = 0;
        for (d = 0; d < 3; d++) begin exp_w[d] = 0; exp_b[d] = 0; exp_p[d] = 0; end
        d = 0;
        for (y = 330; y < 480; y++)
            for (x = 0; x < 800; x++) begin
                @(negedge pix_clk);
                drawX = x; drawY = y;
                ref_pixel(x, y, w, b, s);
                // shift expectation pipeline
                exp_w[2] = exp_w[1]; exp_b[2] = exp_b[1]; exp_p[2] = exp_p[1];
                exp_x[2] = exp_x[1]; exp_y[2] = exp_y[1];
                exp_w[1] = exp_w[0]; exp_b[1] = exp_b[0]; exp_p[1] = exp_p[0];
                exp_x[1] = exp_x[0]; exp_y[1] = exp_y[0];
                exp_w[0] = w; exp_b[0] = b; exp_p[0] = (w | b) && pattern[s];
                exp_x[0] = x; exp_y[0] = y;
                // outputs now reflect the pixel driven two clocks ago
                if (d >= 2) begin
                    checked++;
                    if (white_on !== exp_w[2] || black_on !== exp_b[2] || pressed_on !== exp_p[2])
                        err($sformatf("%s (%0d,%0d): got w%b b%b p%b exp w%b b%b p%b", name,
                            exp_x[2], exp_y[2], white_on, black_on, pressed_on,
                            exp_w[2], exp_b[2], exp_p[2]));
                    n_white_px += white_on; n_black_px += black_on;
                end
                d++;
            end
        $display("%-12s keys=%025b  white px=%0d black px=%0d", name, pattern, n_white_px, n_black_px);
    endtask

    integer k, r;

    initial begin
        repeat (3) @(negedge pix_clk);
        rst = 0;

        sweep(25'd0,          "none");
        sweep({25{1'b1}},     "all");
        sweep(25'b1,          "C (bit 0)");
        sweep(25'b10,         "C# (bit 1)");
        sweep(25'b1 << 24,    "top C");
        sweep(25'b0_0000_0000_0000_0000_1001_0001, "C-E-G");
        for (r = 0; r < 3; r++) sweep($urandom, $sformatf("random %0d", r));

        $display("pixels checked: %0d", checked);
        if (errors == 0) $display("PIANO_KEYS_TB PASSED");
        else             $display("PIANO_KEYS_TB FAILED with %0d errors", errors);
        $finish;
    end

endmodule
