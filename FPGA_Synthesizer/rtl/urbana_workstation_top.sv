// urbana_workstation_top.sv
// Board top for the keyboard workstation: USB keyboard -> notes -> Krishen's
// 2-voice multi-instrument synth -> audio jack, plus the HDMI screen.
//
//   USB keyboard -> mb_block (MicroBlaze + MAX3421E, bd/mb_block.tcl, Lab 6.2
//   C code) -> 6 keycodes -> key_mapper -> voice_allocator -> note_lut x2
//   -> synth_top (unchanged) -> audio_pwm -> audio_l / audio_r
//                              \-> hdmi_display_top (scope + status)
//
// SW15 up = manual fallback, the switch control of manual_synth_top:
// SW0-6 note, SW7-8 instrument, SW9 / SW10 gate voice 1 / voice 2 (voice 2
// one octave up). The keyboard is ignored while SW15 is up.
//
// Hex displays show the first four keycodes (as in Lab 6.2): HexA = slots
// 3,2 and HexB = slots 1,0, so the keyboard can be checked on its own.
//
// Display timing: the scope and the level meters take each sample at
// 'settled_en', SETTLE_MARGIN clocks before the next sample_en, when every
// instrument engine has finished, so no per-instrument delay is needed.
module urbana_workstation_top #(
    parameter integer CYCLES_PER_SAMPLE = 2000,       // 50 kHz, as synth_top
    parameter integer DEBOUNCE_CYCLES   = 1_000_000,  // as manual_controls
    parameter integer KEY_STABLE_CYCLES = 50_000,     // key_mapper: 0.5 ms
    parameter integer METER_WINDOW      = 1024,       // voice_meter: ~20 ms
    parameter integer SETTLE_MARGIN     = 8
)(
    input  logic        clk,
    input  logic        reset,                        // active-high button

    input  logic [15:0] sw_i,

    // USB host chip (MAX3421E) and MicroBlaze UART, pins as Lab 6.2
    input  logic [0:0]  gpio_usb_int_tri_i,
    output logic        gpio_usb_rst_tri_o,
    input  logic        usb_spi_miso,
    output logic        usb_spi_mosi,
    output logic        usb_spi_sclk,
    output logic        usb_spi_ss,
    input  logic        uart_rtl_0_rxd,
    output logic        uart_rtl_0_txd,

    output logic        audio_l,
    output logic        audio_r,

    output logic        hdmi_tmds_clk_p,
    output logic        hdmi_tmds_clk_n,
    output logic [2:0]  hdmi_tmds_data_p,
    output logic [2:0]  hdmi_tmds_data_n,

    output logic [7:0]  hex_segA,
    output logic [3:0]  hex_gridA,
    output logic [7:0]  hex_segB,
    output logic [3:0]  hex_gridB
);

    // ---------------- reset (as urbana_audio_top) ----------------
    (* ASYNC_REG = "TRUE" *) logic [1:0] reset_sync = 2'b11;
    always_ff @(posedge clk) reset_sync <= {reset_sync[0], reset};

    // One more register for fan-out: rst drives ~6400 flip-flops across the
    // chip (synth, MicroBlaze area, display). MAX_FANOUT lets Vivado copy this
    // register so no single copy has to reach all of them; the first build
    // had one 6386-load net (synchronizers can't be copied, so it's a
    // separate register). Every copy releases on the same clock edge.
    (* MAX_FANOUT = 200 *) logic rst = 1'b1;
    always_ff @(posedge clk) rst <= reset_sync[1];

    // ---------------- MicroBlaze + USB (block design) ----------------
    logic [31:0] keycode0_gpio, keycode1_gpio;
    logic [0:0]  usb_rst_v, usb_ss_v;

    mb_block mb_block_i (
        .clk_100MHz               (clk),
        .reset_rtl_0              (~reset),            // block design reset is active-low
        .gpio_usb_int_tri_i       (gpio_usb_int_tri_i),
        .gpio_usb_rst_tri_o       (usb_rst_v),
        .gpio_usb_keycode_0_tri_o (keycode0_gpio),
        .gpio_usb_keycode_1_tri_o (keycode1_gpio),
        .usb_spi_miso             (usb_spi_miso),
        .usb_spi_mosi             (usb_spi_mosi),
        .usb_spi_sclk             (usb_spi_sclk),
        .usb_spi_ss               (usb_ss_v),
        .uart_rtl_0_rxd           (uart_rtl_0_rxd),
        .uart_rtl_0_txd           (uart_rtl_0_txd)
    );
    assign gpio_usb_rst_tri_o = usb_rst_v[0];
    assign usb_spi_ss         = usb_ss_v[0];

    hex_display hex_a (.clk(clk), .rst(rst), .value(keycode0_gpio[31:16]),
                       .hex_seg(hex_segA), .hex_grid(hex_gridA));
    hex_display hex_b (.clk(clk), .rst(rst), .value(keycode0_gpio[15:0]),
                       .hex_seg(hex_segB), .hex_grid(hex_gridB));

    // ---------------- keyboard path ----------------
    logic [16:0] note_keys;
    logic [2:0]  kb_octave;
    logic [1:0]  kb_instr;
    logic        kb_sustain;

    key_mapper #(.STABLE_CYCLES(KEY_STABLE_CYCLES)) u_keys (
        .clk(clk), .rst(rst),
        .keycodes({keycode1_gpio[15:0], keycode0_gpio}),
        .note_keys(note_keys), .octave(kb_octave),
        .instrument(kb_instr), .sustain(kb_sustain)
    );

    logic                sample_en;
    logic [1:0]          kb_gate;
    logic [1:0][6:0]     kb_note;
    logic [1:0][1:0]     kb_vinstr;

    voice_allocator #(.NV(2)) u_alloc (
        .clk(clk), .rst(rst), .sample_en(sample_en),
        .note_keys(note_keys), .octave(kb_octave),
        .instrument(kb_instr), .sustain(kb_sustain),
        .gate(kb_gate), .note(kb_note), .voice_instr(kb_vinstr)
    );

    // ---------------- manual fallback (manual_synth_top's switches) ----------------
    (* ASYNC_REG = "TRUE" *) logic [2:0] sw_meta, sw_sync;     // {SW15, SW10, SW9}
    always_ff @(posedge clk) begin
        if (rst) begin
            sw_meta <= '0;
            sw_sync <= '0;
        end
        else begin
            sw_meta <= {sw_i[15], sw_i[10], sw_i[9]};
            sw_sync <= sw_meta;
        end
    end

    logic       manual;
    logic [6:0] sw_note, m1, m2;
    logic [1:0] sw_instr;
    assign manual = sw_sync[2];

    manual_controls #(.STABLE_CYCLES(DEBOUNCE_CYCLES)) u_switches (
        .clk(clk), .rst(rst), .sw(sw_i),
        .note_sel(sw_note), .waveform_sel(sw_instr)
    );
    assign m1 = (sw_note > 7'd87) ? 7'd87 : sw_note;          // as manual_synth_top
    assign m2 = (m1 > 7'd75) ? 7'd87 : m1 + 7'd12;

    // ---------------- voice controls into the synth ----------------
    logic [1:0]      gate;
    logic [1:0][6:0] note;
    logic [1:0][1:0] vinstr;

    always_comb begin
        if (manual) begin
            gate   = sw_sync[1:0];
            note   = {m2, m1};
            vinstr = {sw_instr, sw_instr};
        end
        else begin
            gate   = kb_gate;
            note   = kb_note;
            vinstr = kb_vinstr;
        end
    end

    logic [31:0] phase_inc1, phase_inc2;
    note_lut lut1 (.note_sel(note[0]), .phase_inc(phase_inc1));
    note_lut lut2 (.note_sel(note[1]), .phase_inc(phase_inc2));

    logic signed [15:0] voice1_sample, voice2_sample, mixed_sample;

    synth_top #(.CYCLES_PER_SAMPLE(CYCLES_PER_SAMPLE)) synth (
        .clk(clk), .rst(rst),
        .gate1(gate[0]), .phase_inc1(phase_inc1), .note_sel1(note[0]), .waveform_sel1(vinstr[0]),
        .gate2(gate[1]), .phase_inc2(phase_inc2), .note_sel2(note[1]), .waveform_sel2(vinstr[1]),
        .sample_en(sample_en),
        .voice1_sample(voice1_sample), .voice2_sample(voice2_sample),
        .mixed_sample(mixed_sample)
    );

    logic pwm_out;
    audio_pwm pwm_inst (.clk(clk), .rst(rst), .audio_sample(mixed_sample), .pwm_out(pwm_out));
    assign audio_l = pwm_out;
    assign audio_r = pwm_out;

    // ---------------- display ----------------
    // strobe near the end of each sample period: all engines have settled
    logic [$clog2(CYCLES_PER_SAMPLE)-1:0] since_en;
    logic                                 settled_en;
    always_ff @(posedge clk) begin
        if (rst || sample_en) since_en <= '0;
        else if (since_en != '1) since_en <= since_en + 1'b1;
    end
    assign settled_en = (since_en == CYCLES_PER_SAMPLE - 1 - SETTLE_MARGIN);

    logic [7:0] level1, level2;
    logic [1:0] stage1, stage2;
    logic [1:0][7:0] level;
    logic [1:0][1:0] stage;
    assign level = {level2, level1};
    assign stage = {stage2, stage1};

    voice_meter #(.WINDOW(METER_WINDOW)) u_meter1 (
        .clk(clk), .rst(rst), .sample_tick(settled_en), .gate(gate[0]),
        .sample(voice1_sample), .level(level1), .stage(stage1)
    );
    voice_meter #(.WINDOW(METER_WINDOW)) u_meter2 (
        .clk(clk), .rst(rst), .sample_tick(settled_en), .gate(gate[1]),
        .sample(voice2_sample), .level(level2), .stage(stage2)
    );

    // what the screen shows
    localparam logic [1:0] DRUMS = 2'b10;
    localparam logic [6:0] C4    = 7'd39;
    logic [24:0] keys_down;
    logic [2:0]  disp_octave;
    logic [1:0]  disp_instr;

    always_comb begin
        if (manual) begin
            disp_octave = 3'd4;
            disp_instr  = sw_instr;
            keys_down   = '0;
            for (int v = 0; v < 2; v++)
                if (gate[v] && note[v] >= C4 && note[v] <= C4 + 7'd24) keys_down[note[v] - C4] = 1'b1;
        end
        else begin
            disp_octave = (kb_instr == DRUMS) ? 3'd4 : kb_octave;
            disp_instr  = kb_instr;
            keys_down   = {8'd0, note_keys};
        end
    end

    hdmi_display_top u_display (
        .clk(clk), .rst(rst),
        .sample_en(settled_en), .mixed_sample(mixed_sample),
        .keys_down(keys_down), .octave(disp_octave),
        .sustain(!manual && kb_sustain),
        .voice_note ({7'd0, 7'd0, note[1], note[0]}),
        .voice_stage({2'd0, 2'd0, stage[1], stage[0]}),
        .voice_level({8'd0, 8'd0, level[1], level[0]}),
        .instrument(disp_instr),
        .voice_instr({2'd0, 2'd0, vinstr[1], vinstr[0]}),
        .hdmi_tmds_clk_p(hdmi_tmds_clk_p), .hdmi_tmds_clk_n(hdmi_tmds_clk_n),
        .hdmi_tmds_data_p(hdmi_tmds_data_p), .hdmi_tmds_data_n(hdmi_tmds_data_n)
    );

endmodule
