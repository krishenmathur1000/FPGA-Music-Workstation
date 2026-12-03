// waveform_renderer.sv  (pixel domain)
//
// Draws the captured waveform as a connected oscilloscope trace, "racing the
// beam" (no framebuffer). For every pixel it reads the sample for the
// current column from waveform_buffer and decides whether this pixel lies
// on the trace.
//
// Mapping: y_s = CENTER - (sample >>> SHIFT). SHIFT = 8 gives +/-128 rows,
// SHIFT = 9 gives +/-64 rows (piano screen).
// Connected line: the raster moves left to right, so the previous column's
// y is still in a register. A pixel is lit when
//      min(y_prev, y_s) <= drawY <= max(y_prev, y_s) + 1
// which fills the vertical gap between neighbouring samples. The +1 makes
// the trace at least 2 px thick.
//
// Pipeline (relative to drawX/drawY from vga_controller):
//   cycle 0 : rd_addr = {disp_bank, drawX}            (BRAM registers addr)
//   cycle 1 : rd_data valid for column x1; compute y_s, segment bounds
//   cycle 2 : trace_on / grid_on / scope_on registered  -> LATENCY = 2
// The parent must delay hsync/vsync/vde by LATENCY clocks to match.
//
// Bank handshake: disp_bank changes only at the first pixel of vertical
// blanking (drawX == 0, drawY == V_ACTIVE). It takes the synchronized
// ready_bank from waveform_capture. disp_bank goes back to capture.
module waveform_renderer #(
    parameter integer H_ACTIVE  = 640,
    parameter integer V_ACTIVE  = 480,
    parameter integer SCOPE_TOP = 96,     // first row of scope area
    parameter integer SCOPE_BOT = 353,    // last row  of scope area
    parameter integer CENTER    = 224,    // row of 0 amplitude
    parameter integer GRID_STEP = 64,     // grid spacing in pixels
    parameter integer SHIFT     = 8       // amplitude scale: sample >>> SHIFT
)(
    input  logic        pix_clk,
    input  logic        rst,              // pixel-domain, active-high

    input  logic [9:0]  drawX,
    input  logic [9:0]  drawY,

    // bank handshake with waveform_capture
    input  logic        ready_bank_async,
    output logic        disp_bank,

    // waveform_buffer read port
    output logic [10:0] rd_addr,
    input  logic [15:0] rd_data,

    // outputs, valid LATENCY (=2) cycles after drawX/drawY
    output logic        trace_on,
    output logic        grid_on,
    output logic        scope_on
);

    localparam integer LATENCY = 2;

    // ---------------- bank select ----------------
    logic ready_sync;
    sync_2ff u_sync_ready (.clk(pix_clk), .d_async(ready_bank_async), .q(ready_sync));

    always_ff @(posedge pix_clk) begin
        if (rst)
            disp_bank <= 1'b0;
        else if (drawX == 10'd0 && drawY == V_ACTIVE[9:0])
            disp_bank <= ready_sync;
    end

    // ---------------- cycle 0: address ----------------
    assign rd_addr = {disp_bank, drawX};

    // ---------------- cycle 1 ----------------
    logic [9:0]          x1, y1;
    logic signed [15:0]  v;          // sample >>> SHIFT
    logic signed [11:0]  y_s;        // trace row for column x1
    logic signed [11:0]  y_prev;     // trace row for column x1-1
    logic signed [11:0]  y_from, lo, hi;
    logic signed [11:0]  y1_s;

    always_ff @(posedge pix_clk) begin
        x1 <= drawX;
        y1 <= drawY;
    end

    assign v    = $signed(rd_data) >>> SHIFT;
    assign y_s  = CENTER - $signed(v[11:0]);
    assign y1_s = {2'b00, y1};

    // At column 0 there is no previous sample on this line.
    assign y_from = (x1 == 10'd0) ? y_s : y_prev;
    assign lo     = (y_from < y_s) ? y_from : y_s;
    assign hi     = (y_from < y_s) ? y_s    : y_from;

    // ---------------- cycle 2 ----------------
    logic in_scope_1, on_grid_1;

    assign in_scope_1 = (x1 < H_ACTIVE) && (y1 >= SCOPE_TOP) && (y1 <= SCOPE_BOT);

    // Grid: solid centre line and border, dotted lines every GRID_STEP.
    always_comb begin
        on_grid_1 = 1'b0;
        if (in_scope_1) begin
            if (y1 == CENTER || y1 == SCOPE_TOP || y1 == SCOPE_BOT ||
                x1 == 0 || x1 == H_ACTIVE - 1)
                on_grid_1 = 1'b1;
            else if ((((y1 - CENTER) % GRID_STEP) == 0) && x1[1:0] == 2'b00)
                on_grid_1 = 1'b1;
            else if (((x1 % GRID_STEP) == 0) && y1[1:0] == 2'b00)
                on_grid_1 = 1'b1;
        end
    end

    always_ff @(posedge pix_clk) begin
        if (rst) begin
            y_prev   <= CENTER;
            trace_on <= 1'b0;
            grid_on  <= 1'b0;
            scope_on <= 1'b0;
        end
        else begin
            y_prev   <= y_s;
            trace_on <= in_scope_1 && (y1_s >= lo) && (y1_s <= hi + 1);
            grid_on  <= on_grid_1;
            scope_on <= in_scope_1;
        end
    end

endmodule
