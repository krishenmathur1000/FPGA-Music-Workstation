// status_text_tb.sv  (piano screen)
// Self-checking test of status_text.
//  1. For several status settings, reads the character chosen for every
//     cell (cycle-0 logic) and compares whole rows with expected strings:
//     title (octave, sustain, voice count), voice rows (note/frequency
//     lookup, stages, idle voices, out-of-range note), C labels under the
//     piano, and the static rows.
//  2. Level bars: for each voice, the bar is filled for exactly `level`
//     pixels, the track spans x 288..543, and nothing is filled when idle.
//  3. Text pixel pipeline: text_on for a pixel equals the font_rom bit for
//     that pixel's character two clocks later (rows 1..7).
`timescale 1ns/1ps

module status_text_tb;

    logic       pix_clk = 0;
    always #20  pix_clk = ~pix_clk;

    logic            rst = 1;
    logic [9:0]      drawX = 0, drawY = 0;
    logic [2:0]      octave;
    logic            sustain;
    logic [3:0][6:0] voice_note;
    logic [3:0][1:0] voice_stage;
    logic [3:0][7:0] voice_level;
    logic            text_on, bar_track, bar_fill;
    logic [1:0]      text_color;

    status_text dut (
        .pix_clk(pix_clk), .rst(rst), .drawX(drawX), .drawY(drawY),
        .octave(octave), .sustain(sustain),
        .voice_note(voice_note), .voice_stage(voice_stage), .voice_level(voice_level),
        .text_on(text_on), .text_color(text_color),
        .bar_track(bar_track), .bar_fill(bar_fill)
    );

    // Reference copy of the font, read directly (independent of the DUT path).
    logic [10:0] ref_addr = 0;
    logic [7:0]  ref_data;
    font_rom ref_font (.addr(ref_addr), .data(ref_data));

    integer errors = 0;
    task automatic err(input string msg);
        errors++;
        if (errors <= 15) $display("ERROR: %s", msg);
    endtask

    // Read the 80 characters of one text row (cycle-0 combinational logic).
    task automatic read_row(input integer r, output string s);
        integer c;
        s = "";
        for (c = 0; c < 80; c++) begin
            drawX = c * 8; drawY = r * 16;
            #0.1;
            s = {s, string'(dut.ch)};
        end
    endtask

    function automatic string rtrim(input string s);
        integer n; n = s.len();
        while (n > 0 && s[n-1] == " ") n--;
        return s.substr(0, n-1);
    endfunction

    task automatic expect_row(input integer r, input string exp);
        string got;
        read_row(r, got);
        got = rtrim(got);
        if (got != exp) err($sformatf("row %0d\n   got: \"%s\"\n   exp: \"%s\"", r, got, exp));
        else            $display("row %2d ok: \"%s\"", r, got);
    endtask

    // Bars: drive one pixel and read the result two clocks later.
    task automatic bar_at(input integer x, input integer y, output logic t, output logic f);
        @(negedge pix_clk); drawX = x; drawY = y;
        @(posedge pix_clk); @(posedge pix_clk); #1;
        t = bar_track; f = bar_fill;
    endtask

    task automatic check_bar(input integer vi, input integer level, input logic act);
        integer x, y, nfill, ntrack;
        logic t, f;
        nfill = 0; ntrack = 0;
        y = (4 + vi) * 16 + 7;                     // middle of the bar
        for (x = 280; x < 552; x++) begin
            bar_at(x, y, t, f);
            ntrack += t; nfill += f;
            if (f && !(act && x - 288 < level)) err($sformatf("voice %0d: fill at x=%0d", vi, x));
            if (t != (x >= 288 && x <= 543))    err($sformatf("voice %0d: track wrong at x=%0d", vi, x));
        end
        if (nfill != (act ? level : 0)) err($sformatf("voice %0d: %0d px filled, exp %0d", vi, nfill, act ? level : 0));
        // rows above/below the bar are empty
        bar_at(300, (4 + vi) * 16 + 2,  t, f); if (t) err("bar too tall (top)");
        bar_at(300, (4 + vi) * 16 + 13, t, f); if (t) err("bar too tall (bottom)");
        $display("bar %0d ok: level=%0d filled=%0d track=%0d", vi, level, nfill, ntrack);
    endtask

    integer x, y;
    logic [7:0] fdata;
    logic       exp_bit;
    logic [6:0] code_q [0:2];
    logic [3:0] fy_q   [0:2];
    logic [2:0] fx_q   [0:2];

    initial begin
        // ---- 1. character generation ----
        // C major chord, C4 = index 39, E4 = 43, G4 = 46
        octave = 3'd4; sustain = 1'b0;
        voice_note  = {7'd0,  7'd46, 7'd43, 7'd39};          // [3]..[0]
        voice_stage = {2'd0,  2'd1,  2'd2,  2'd2};
        voice_level = {8'd0,  8'd230, 8'd130, 8'd150};

        expect_row(1,  "  PIANO SYNTH                       OCTAVE 4    SUSTAIN OFF    VOICES 3/4");
        expect_row(3,  "  #   NOTE   FREQUENCY   STAGE      LEVEL");
        expect_row(4,  "  1   C4      261.63 Hz  DECAY");
        expect_row(5,  "  2   E4      329.63 Hz  DECAY");
        expect_row(6,  "  3   G4      392.00 Hz  ATTACK");
        expect_row(7,  "  4   ---");
        expect_row(9,  "  SCOPE: MIXED OUTPUT     12.8 ms / SCREEN    TRIGGER: RISING ZERO CROSSING");
        expect_row(20, "  A-K PLAY    W E T Y U SHARPS    Z/X OCTAVE    SPACE SUSTAIN");
        expect_row(25, "     W     E         T    Y     U");
        expect_row(27, "  C4                                  C5                                   C6");
        expect_row(28, "   A    S    D    F     G    H    J    K");

        // extremes: top key C8, bottom key A0, release, out-of-range note,
        // sustain on, octave 1
        octave = 3'd1; sustain = 1'b1;
        voice_note  = {7'd100, 7'd0,  7'd87, 7'd40};
        voice_stage = {2'd2,   2'd3,  2'd1,  2'd0};
        expect_row(1,  "  PIANO SYNTH                       OCTAVE 1    SUSTAIN  ON    VOICES 3/4");
        expect_row(4,  "  1   ---");
        expect_row(5,  "  2   C8     4186.01 Hz  ATTACK");
        expect_row(6,  "  3   A0       27.50 Hz  RELEASE");
        expect_row(7,  "  4   A0       27.50 Hz  DECAY");          // 100 > 87 -> A0
        expect_row(27, "  C1                                  C2                                   C3");

        voice_stage = '0;
        expect_row(1,  "  PIANO SYNTH                       OCTAVE 1    SUSTAIN  ON    VOICES 0/4");

        // ---- 2. level bars ----
        @(negedge pix_clk) rst = 0;
        voice_note  = {7'd0,  7'd46, 7'd43, 7'd39};
        voice_stage = {2'd0,  2'd1,  2'd2,  2'd3};
        voice_level = {8'd77, 8'd255, 8'd1, 8'd150};
        check_bar(0, 150, 1);
        check_bar(1, 1,   1);
        check_bar(2, 255, 1);
        check_bar(3, 77,  0);       // idle voice: level ignored

        // ---- 3. pixel pipeline (2 cycles) over rows 1..7, all columns ----
        octave = 3'd4; sustain = 1'b0;
        for (y = 16; y < 128; y++) begin
            for (x = 0; x < 640; x++) begin
                @(negedge pix_clk);
                drawX = x; drawY = y;
                #1;
                code_q[0] = dut.ch[6:0]; fy_q[0] = y[3:0]; fx_q[0] = x[2:0];
                @(posedge pix_clk); #1;
                code_q[1] = code_q[0]; fy_q[1] = fy_q[0]; fx_q[1] = fx_q[0];
                @(posedge pix_clk); #1;
                fdata   = ref_font_lookup(code_q[1], fy_q[1]);
                exp_bit = fdata[3'd7 - fx_q[1]];
                if (text_on !== exp_bit)
                    err($sformatf("pipeline bit mismatch at (%0d,%0d)", x, y));
            end
        end
        $display("pipeline check done");

        if (errors == 0) $display("STATUS_TEXT_TB PASSED");
        else             $display("STATUS_TEXT_TB FAILED with %0d errors", errors);
        $finish;
    end

    // Direct look-up into the font ROM constant, independent of the DUT path.
    function automatic logic [7:0] ref_font_lookup(input logic [6:0] code, input logic [3:0] row);
        return ref_font.ROM[{code, row}];
    endfunction

endmodule
