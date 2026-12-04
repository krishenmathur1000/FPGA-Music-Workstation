// piano_keys.sv  (pixel domain)
//
// Draws a two-octave on-screen piano (C .. C two octaves up, 15 white keys,
// 10 black keys = 25 keys), racing the beam like the rest of the display.
// Pressed keys are highlighted from keys_down.
//
// Geometry (pixels, 640 x 480 screen):
//   white key i (0..14) : x = X0 + 42*i .. X0 + 42*i + 40, y = TOP .. BOT
//                         (column X0 + 42*i + 41 is a 1-px gap)
//   black keys          : 26 px wide, y = TOP .. BLACK_BOT, centred on the
//                         boundary after white keys C, D, F, G, A of each
//                         octave: x = X0 + 42*i + 29 .. X0 + 42*i + 54
//
// keys_down bit k = k semitones above the leftmost C, so bit 0 = left C,
// bit 1 = C#, ..., bit 12 = next C, bit 24 = rightmost C.
//
// No divider: the white-key index is xr / 42, computed as
// (xr * 1561) >> 16, which is exact for xr = 0..629 (checked
// exhaustively in tb/hdmi/piano_keys_tb.sv).
//
// Pipeline, matching waveform_renderer (LATENCY = 2):
//   cycle 0 : region test, key index (comb, from drawX/drawY)
//   cycle 1 : registered; position in key, black/white, semitone (comb)
//   cycle 2 : white_on / black_on / pressed_on registered
module piano_keys #(
    parameter integer X0        = 5,      // left edge of key 0
    parameter integer TOP       = 344,    // first row of the keyboard
    parameter integer BLACK_BOT = 423,    // last row of the black keys
    parameter integer BOT       = 471     // last row of the white keys
)(
    input  logic        pix_clk,
    input  logic        rst,

    input  logic [9:0]  drawX,
    input  logic [9:0]  drawY,
    input  logic [24:0] keys_down,        // pixel domain

    output logic        white_on,         // white key surface (not a gap)
    output logic        black_on,         // black key surface
    output logic        pressed_on        // the key under this pixel is held
);

    localparam integer KEY_W   = 42;
    localparam integer N_WHITE = 15;
    localparam integer RECIP   = 1561;    // ceil(65536 / 42)

    // ---------------- cycle 0 ----------------
    logic [9:0]  xr0;
    logic [19:0] prod0;
    logic        in0, upper0;

    assign xr0    = drawX - X0[9:0];
    assign prod0  = xr0 * RECIP[10:0];
    assign in0    = (drawX >= X0) && (drawX < X0 + KEY_W * N_WHITE) &&
                    (drawY >= TOP) && (drawY <= BOT);
    assign upper0 = (drawY <= BLACK_BOT);

    // ---------------- cycle 1 ----------------
    logic [9:0] xr1;
    logic [3:0] idx1;          // white key 0..14
    logic       in1, upper1;

    always_ff @(posedge pix_clk) begin
        xr1    <= xr0;
        idx1   <= prod0[19:16];
        in1    <= in0;
        upper1 <= upper0;
    end

    logic [5:0] xo;            // 0..41 within the white key
    logic [2:0] w;             // white key within its octave: 0=C .. 6=B
    logic [4:0] oct_base;      // 0, 12 or 24
    logic [4:0] semi_white;
    logic       black_right, black_left, gap;
    logic [4:0] semi;
    logic       is_black;

    // white key within octave -> semitone; does a black key follow it?
    function automatic logic [3:0] white_semi(input logic [2:0] k);
        case (k)
            3'd0: return 4'd0;   // C
            3'd1: return 4'd2;   // D
            3'd2: return 4'd4;   // E
            3'd3: return 4'd5;   // F
            3'd4: return 4'd7;   // G
            3'd5: return 4'd9;   // A
            default: return 4'd11; // B
        endcase
    endfunction

    function automatic logic has_black_after(input logic [2:0] k);
        return (k == 3'd0) || (k == 3'd1) || (k == 3'd3) || (k == 3'd4) || (k == 3'd5);
    endfunction

    always_comb begin
        xo = xr1 - idx1 * KEY_W;

        if (idx1 >= 4'd14)     begin w = idx1 - 4'd14; oct_base = 5'd24; end
        else if (idx1 >= 4'd7) begin w = idx1 - 4'd7;  oct_base = 5'd12; end
        else                   begin w = idx1[2:0];    oct_base = 5'd0;  end

        semi_white = oct_base + white_semi(w);

        // right half of a black key that starts on this white key
        black_right = upper1 && (xo >= 6'd29) && has_black_after(w) && (idx1 < 4'd14);
        // left part of a black key that started on the previous white key
        black_left  = upper1 && (xo <= 6'd12) && (idx1 > 4'd0) &&
                      has_black_after((w == 3'd0) ? 3'd6 : w - 3'd1);

        is_black = black_right || black_left;
        gap      = (xo == 6'd41);

        if (black_right)     semi = semi_white + 5'd1;
        else if (black_left) semi = semi_white - 5'd1;
        else                 semi = semi_white;
    end

    // ---------------- cycle 2 ----------------
    always_ff @(posedge pix_clk) begin
        if (rst) begin
            white_on   <= 1'b0;
            black_on   <= 1'b0;
            pressed_on <= 1'b0;
        end
        else begin
            white_on   <= in1 && !is_black && !gap;
            black_on   <= in1 && is_black;
            pressed_on <= in1 && (is_black || !gap) && keys_down[semi];
        end
    end

endmodule
