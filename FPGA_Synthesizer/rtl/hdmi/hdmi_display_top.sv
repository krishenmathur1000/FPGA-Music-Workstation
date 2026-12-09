// hdmi_display_top.sv
// Board-facing wrapper for the graphics subsystem: clock generation,
// pixel-domain reset, display_engine and the RealDigital HDMI transmitter.
//
// Requires two Vivado IP cores in the project, with the same configuration
// as ECE385 Lab 7 (copy the .xci files from the Lab 7 ip_repo):
//   clk_wiz_0 : clk_in1 = 100 MHz, clk_out1 = 25 MHz, clk_out2 = 125 MHz,
//               active-high reset, locked output
//   hdmi_tx_0 : RealDigital hdmi_tx_1.0, MODE = HDMI, 4/4/4-bit RGB
// Those two blocks are not simulated here. Everything else lives in
// display_engine, which is.
module hdmi_display_top (
    input  logic               clk,              // 100 MHz system clock
    input  logic               rst,              // active-high, sync to clk

    // audio taps (clk domain)
    input  logic               sample_en,
    input  logic signed [15:0] mixed_sample,

    // status (clk domain; sampled as a whole, see display_engine.sv)
    input  logic [24:0]        keys_down,      // bit k = k semitones above C<octave>
    input  logic [2:0]         octave,         // leftmost C on screen (1..6)
    input  logic               sustain,
    input  logic [3:0][6:0]    voice_note,     // note_lut index per voice
    input  logic [3:0][1:0]    voice_stage,    // 0 off, 1 attack, 2 decay, 3 release
    input  logic [3:0][7:0]    voice_level,    // envelope level 0..255
    input  logic [1:0]         instrument,     // selected: 00 piano, 01 guitar, 10 drums, 11 synth
    input  logic [3:0][1:0]    voice_instr,    // instrument of each voice

    // HDMI
    output logic               hdmi_tmds_clk_p,
    output logic               hdmi_tmds_clk_n,
    output logic [2:0]         hdmi_tmds_data_p,
    output logic [2:0]         hdmi_tmds_data_n
);

    // ---------------- clocks ----------------
    logic clk_pix, clk_pix5, locked;

    clk_wiz_0 u_clk_wiz (
        .clk_in1  (clk),
        .reset    (rst),
        .clk_out1 (clk_pix),     // 25 MHz
        .clk_out2 (clk_pix5),    // 125 MHz
        .locked   (locked)
    );

    // ---------------- pixel-domain reset ----------------
    // Asynchronous assert (system reset or MMCM unlocked), synchronous
    // release on clk_pix, so the release can't be metastable.
    logic pix_rst_async;
    (* ASYNC_REG = "TRUE" *) logic [1:0] pix_rst_sync = 2'b11;

    assign pix_rst_async = rst | ~locked;

    always_ff @(posedge clk_pix or posedge pix_rst_async) begin
        if (pix_rst_async) pix_rst_sync <= 2'b11;
        else               pix_rst_sync <= {pix_rst_sync[0], 1'b0};
    end

    logic pix_rst;
    assign pix_rst = pix_rst_sync[1];

    // ---------------- picture ----------------
    logic [3:0] red, green, blue;
    logic       hsync, vsync, vde;

    display_engine u_engine (
        .clk(clk), .rst(rst),
        .sample_en(sample_en), .mixed_sample(mixed_sample),
        .keys_down(keys_down), .octave(octave), .sustain(sustain),
        .voice_note(voice_note), .voice_stage(voice_stage), .voice_level(voice_level),
        .instrument(instrument), .voice_instr(voice_instr),
        .pix_clk(clk_pix), .pix_rst(pix_rst),
        .red(red), .green(green), .blue(blue),
        .hsync(hsync), .vsync(vsync), .vde(vde)
    );

    // ---------------- HDMI transmitter (same hookup as Lab 7) ----------------
    hdmi_tx_0 u_hdmi_tx (
        .pix_clk        (clk_pix),
        .pix_clkx5      (clk_pix5),
        .pix_clk_locked (locked),
        .rst            (pix_rst),
        .red            (red),
        .green          (green),
        .blue           (blue),
        .hsync          (hsync),
        .vsync          (vsync),
        .vde            (vde),
        .aux0_din       (4'b0000),
        .aux1_din       (4'b0000),
        .aux2_din       (4'b0000),
        .ade            (1'b0),
        .TMDS_CLK_P     (hdmi_tmds_clk_p),
        .TMDS_CLK_N     (hdmi_tmds_clk_n),
        .TMDS_DATA_P    (hdmi_tmds_data_p),
        .TMDS_DATA_N    (hdmi_tmds_data_n)
    );

endmodule
