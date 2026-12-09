// display_engine.sv  -- keyboard workstation screen
// Everything in the graphics subsystem except the two Vivado IP blocks
// (clk_wiz_0 and hdmi_tx_0). Keeping the IP out lets the whole picture
// pipeline be simulated in any simulator (see tb/hdmi/frame_render_tb.sv).
//
//   system domain (clk)  : waveform_capture -> waveform_buffer write port
//   pixel  domain (pix_clk): vga_controller -> waveform_renderer
//                            + status_cdc -> status_text, piano_keys
//                            -> compositor -> RGB
//
// Screen layout (640 x 480, 8 x 16 text cells):
//   row 1          title, instrument, octave, sustain, voice count
//   rows 3-5       voices table (2 voices) + level bars
//   row 9          scope caption
//   y 168..311     scope (mixed output), centre y = 240, +/-64 px
//   row 20         keyboard help
//   y 344..471     two-octave piano, pressed keys highlighted
//
// Output timing: red/green/blue/hsync/vsync/vde are aligned with each other
// and are meant to go straight into hdmi_tx_0.
module display_engine #(
    parameter integer N_SAMPLES = 640,
    parameter integer TIMEOUT   = 2048
)(
    // system domain
    input  logic               clk,
    input  logic               rst,            // active-high, sync to clk
    input  logic               sample_en,
    input  logic signed [15:0] mixed_sample,

    // status (system domain; may change at any time, sampled as a whole)
    input  logic [24:0]        keys_down,      // bit k = k semitones above C<octave>
    input  logic [2:0]         octave,         // leftmost C on screen (1..6)
    input  logic               sustain,
    input  logic [3:0][6:0]    voice_note,     // note_lut index per voice
    input  logic [3:0][1:0]    voice_stage,    // 0 off, 1 attack, 2 decay, 3 release
    input  logic [3:0][7:0]    voice_level,    // envelope level 0..255
    input  logic [1:0]         instrument,     // selected: 00 piano, 01 guitar, 10 drums, 11 synth
    input  logic [3:0][1:0]    voice_instr,    // instrument of each voice

    // pixel domain
    input  logic               pix_clk,
    input  logic               pix_rst,        // active-high, sync to pix_clk

    output logic [3:0]         red,
    output logic [3:0]         green,
    output logic [3:0]         blue,
    output logic               hsync,
    output logic               vsync,
    output logic               vde
);

    localparam integer LATENCY = 2;   // pipeline depth of every pixel-domain layer

    // ---------------- capture + buffer ----------------
    logic        wr_en;
    logic [10:0] wr_addr;
    logic [15:0] wr_data;
    logic        ready_bank, disp_bank, capturing;
    logic [10:0] rd_addr;
    logic [15:0] rd_data;

    waveform_capture #(.N_SAMPLES(N_SAMPLES), .TIMEOUT(TIMEOUT)) u_capture (
        .clk(clk), .rst(rst), .sample_en(sample_en), .sample_in(mixed_sample),
        .disp_bank_async(disp_bank),
        .wr_en(wr_en), .wr_addr(wr_addr), .wr_data(wr_data),
        .ready_bank(ready_bank), .capturing(capturing)
    );

    waveform_buffer u_buffer (
        .wr_clk(clk), .wr_en(wr_en), .wr_addr(wr_addr), .wr_data(wr_data),
        .rd_clk(pix_clk), .rd_addr(rd_addr), .rd_data(rd_data)
    );

    // ---------------- video timing ----------------
    logic       hs0, vs0, de0, sync_unused;
    logic [9:0] drawX, drawY;

    vga_controller u_vga (
        .pixel_clk(pix_clk), .reset(pix_rst),
        .hs(hs0), .vs(vs0), .active_nblank(de0), .sync(sync_unused),
        .drawX(drawX), .drawY(drawY)
    );

    // ---------------- scope ----------------
    logic trace_on, grid_on, scope_on;

    waveform_renderer #(
        .SCOPE_TOP(168), .SCOPE_BOT(311), .CENTER(240), .GRID_STEP(64), .SHIFT(9)
    ) u_render (
        .pix_clk(pix_clk), .rst(pix_rst),
        .drawX(drawX), .drawY(drawY),
        .ready_bank_async(ready_bank), .disp_bank(disp_bank),
        .rd_addr(rd_addr), .rd_data(rd_data),
        .trace_on(trace_on), .grid_on(grid_on), .scope_on(scope_on)
    );

    // ---------------- status into the pixel domain ----------------
    localparam integer SW = 25 + 3 + 1 + 28 + 8 + 32 + 2 + 8;   // 107 bits

    logic [SW-1:0]   status_live;     // latest snapshot, may change mid-frame
    logic [24:0]     keys_p;          // frame-stable copies used for drawing
    logic [2:0]      octave_p;
    logic            sustain_p;
    logic [3:0][6:0] note_p;
    logic [3:0][1:0] stage_p;
    logic [3:0][7:0] level_p;
    logic [1:0]      instr_p;
    logic [3:0][1:0] vinstr_p;

    status_cdc #(.WIDTH(SW)) u_status_cdc (
        .src_clk(clk), .src_rst(rst),
        .src_data({keys_down, octave, sustain, voice_note, voice_stage, voice_level,
                   instrument, voice_instr}),
        .dst_clk(pix_clk), .dst_rst(pix_rst),
        .dst_data(status_live)
    );

    // Take a new status only at the start of vertical blanking, like the
    // scope's bank swap, so one frame never shows two different states
    // (a character changing halfway down its 16 rows would look torn).
    always_ff @(posedge pix_clk) begin
        if (pix_rst)
            {keys_p, octave_p, sustain_p, note_p, stage_p, level_p, instr_p, vinstr_p} <= '0;
        else if (drawX == 10'd0 && drawY == 10'd480)
            {keys_p, octave_p, sustain_p, note_p, stage_p, level_p, instr_p, vinstr_p} <= status_live;
    end

    // ---------------- text + level bars ----------------
    logic       text_on, bar_track, bar_fill;
    logic [1:0] text_color;

    status_text u_text (
        .pix_clk(pix_clk), .rst(pix_rst),
        .drawX(drawX), .drawY(drawY),
        .octave(octave_p), .sustain(sustain_p),
        .voice_note(note_p), .voice_stage(stage_p), .voice_level(level_p),
        .instrument(instr_p), .voice_instr(vinstr_p),
        .text_on(text_on), .text_color(text_color),
        .bar_track(bar_track), .bar_fill(bar_fill)
    );

    // ---------------- piano ----------------
    logic white_on, black_on, pressed_on;

    piano_keys u_piano (
        .pix_clk(pix_clk), .rst(pix_rst),
        .drawX(drawX), .drawY(drawY), .keys_down(keys_p),
        .white_on(white_on), .black_on(black_on), .pressed_on(pressed_on)
    );

    // ---------------- sync alignment ----------------
    logic [LATENCY-1:0] hs_d, vs_d, de_d;

    always_ff @(posedge pix_clk) begin
        hs_d <= {hs_d[LATENCY-2:0], hs0};
        vs_d <= {vs_d[LATENCY-2:0], vs0};
        de_d <= {de_d[LATENCY-2:0], de0};
    end

    // ---------------- compositor ----------------
    // Priority: text > trace > grid > scope bg > level bar > piano > page.
    // Text drawn on the piano (key labels) takes its colour from the key
    // under it so it stays readable.
    localparam logic [11:0] C_PAGE     = 12'h112;   // near-black navy
    localparam logic [11:0] C_SCOPE    = 12'h011;   // dark teal
    localparam logic [11:0] C_GRID     = 12'h244;   // dim teal
    localparam logic [11:0] C_TRACE    = 12'h3F6;   // bright green
    localparam logic [11:0] C_TEXT     = 12'hEEF;   // body text
    localparam logic [11:0] C_HEAD     = 12'hFB3;   // title (amber)
    localparam logic [11:0] C_DIM      = 12'h899;   // captions, idle voices
    localparam logic [11:0] C_ON       = 12'h5E8;   // "ON" text
    localparam logic [11:0] C_BAR      = 12'h4C8;   // level bar fill
    localparam logic [11:0] C_TRACK    = 12'h234;   // level bar background
    localparam logic [11:0] C_WHITE    = 12'hEEE;   // white key
    localparam logic [11:0] C_WHITE_PR = 12'h6D9;   // white key, pressed
    localparam logic [11:0] C_BLACK    = 12'h223;   // black key
    localparam logic [11:0] C_BLACK_PR = 12'h2A5;   // black key, pressed
    localparam logic [11:0] C_LBL_DARK = 12'h345;   // label on a white key
    localparam logic [11:0] C_LBL_LITE = 12'hABC;   // label on a black key

    logic [11:0] color;

    always_comb begin
        if (text_on) begin
            if (white_on)      color = C_LBL_DARK;
            else if (black_on) color = C_LBL_LITE;
            else case (text_color)
                2'd1:    color = C_HEAD;
                2'd2:    color = C_DIM;
                2'd3:    color = C_ON;
                default: color = C_TEXT;
            endcase
        end
        else if (trace_on)  color = C_TRACE;
        else if (grid_on)   color = C_GRID;
        else if (scope_on)  color = C_SCOPE;
        else if (bar_fill)  color = C_BAR;
        else if (bar_track) color = C_TRACK;
        else if (black_on)  color = pressed_on ? C_BLACK_PR : C_BLACK;
        else if (white_on)  color = pressed_on ? C_WHITE_PR : C_WHITE;
        else                color = C_PAGE;
    end

    assign hsync = hs_d[LATENCY-1];
    assign vsync = vs_d[LATENCY-1];
    assign vde   = de_d[LATENCY-1];
    assign red   = vde ? color[11:8] : 4'h0;
    assign green = vde ? color[7:4]  : 4'h0;
    assign blue  = vde ? color[3:0]  : 4'h0;

endmodule
