// urbana_hdmi_bringup_top.sv
//
// BRING-UP ONLY: puts the piano display on a monitor using the synth that
// already works (switch-controlled, 2 voices), before the piano DSP exists.
// It does not change any existing file: it re-creates manual_synth_top's
// wiring from the same submodules (manual_controls, note_lut, synth_top,
// audio_pwm) so the note / gates are visible here, and adds the display.
// Same board ports and pin names as urbana_audio_top, plus HDMI.
//
// What the screen shows (made-up status, derived from the real synth):
//   voice 1  = note_sel           (SW0-6), on while SW9  is up
//   voice 2  = note_sel + 12      (octave up, like synth_top), on with SW10
//   level    = peak |voice sample| over the last WINDOW samples (0..255),
//              so the bars follow the real ADSR envelope
//   stage    = gate up: ATTACK while the level rises by more than
//              STAGE_MARGIN per window (ignores peak-measurement jitter),
//              else DECAY (also shown during sustain)
//              gate down: RELEASE while level > 0, else off
//   piano    = octave 4 (C4..C6); a voice's key lights while its gate is up
//              and the note is in that range (C4 = index 39 .. C6 = 63)
//   sustain  = SW11 (display only, no effect on sound)
//   scope    = the real mixed audio
//
// Audio output is unchanged (same PWM on audio_l / audio_r).
module urbana_hdmi_bringup_top #(
    parameter integer CYCLES_PER_SAMPLE = 2000,       // 50 kHz, as synth_top
    parameter integer DEBOUNCE_CYCLES   = 1_000_000,  // as manual_controls
    parameter integer WINDOW            = 1024,       // level window, samples (~20 ms)
    parameter integer STAGE_MARGIN      = 4           // level rise per window that counts as ATTACK
)(
    input  logic        clk,
    input  logic        reset,
    input  logic [15:0] sw_i,

    output logic        audio_l,
    output logic        audio_r,

    output logic        hdmi_tmds_clk_p,
    output logic        hdmi_tmds_clk_n,
    output logic [2:0]  hdmi_tmds_data_p,
    output logic [2:0]  hdmi_tmds_data_n
);

    // ---------------- reset (as urbana_audio_top) ----------------
    (* ASYNC_REG = "TRUE" *) logic [1:0] reset_sync = 2'b11;
    always_ff @(posedge clk) reset_sync <= {reset_sync[0], reset};

    logic rst;
    assign rst = reset_sync[1];

    // ---------------- synth (as manual_synth_top) ----------------
    logic [6:0]  note_sel;
    logic [1:0]  waveform_sel;
    logic [31:0] phase_inc;
    logic        sample_en;
    logic signed [15:0] voice1_sample, voice2_sample, audio_sample;
    logic        pwm_out;

    (* ASYNC_REG = "TRUE" *) logic [1:0] gate_meta, gate_sync;
    (* ASYNC_REG = "TRUE" *) logic       sus_meta, sus_sync;

    always_ff @(posedge clk) begin
        if (rst) begin
            gate_meta <= '0; gate_sync <= '0;
            sus_meta  <= 1'b0; sus_sync <= 1'b0;
        end
        else begin
            gate_meta <= sw_i[10:9]; gate_sync <= gate_meta;
            sus_meta  <= sw_i[11];   sus_sync  <= sus_meta;
        end
    end

    manual_controls #(.STABLE_CYCLES(DEBOUNCE_CYCLES)) controls (
        .clk(clk), .rst(rst), .sw(sw_i),
        .note_sel(note_sel), .waveform_sel(waveform_sel)
    );

    note_lut notes (.note_sel(note_sel), .phase_inc(phase_inc));

    synth_top #(.CYCLES_PER_SAMPLE(CYCLES_PER_SAMPLE)) synth (
        .clk(clk), .rst(rst),
        .gate1(gate_sync[0]), .phase_inc1(phase_inc),      .waveform_sel1(waveform_sel),
        .gate2(gate_sync[1]), .phase_inc2(phase_inc << 1), .waveform_sel2(waveform_sel),
        .sample_en(sample_en),
        .voice1_sample(voice1_sample), .voice2_sample(voice2_sample),
        .mixed_sample(audio_sample)
    );

    audio_pwm pwm_inst (.clk(clk), .rst(rst), .audio_sample(audio_sample), .pwm_out(pwm_out));

    assign audio_l = pwm_out;
    assign audio_r = pwm_out;

    // ---------------- made-up status for the display ----------------
    logic [6:0] n1, n2;
    assign n1 = (note_sel > 7'd87) ? 7'd0 : note_sel;   // what note_lut plays
    assign n2 = n1 + 7'd12;

    // peak |sample| >> 7 over WINDOW samples, per voice
    function automatic logic [7:0] mag(input logic signed [15:0] s);
        logic [15:0] a;
        a = s[15] ? 16'(-s) : 16'(s);                    // |-32768| = 32768
        return (a[15:7] > 9'd255) ? 8'd255 : a[14:7];
    endfunction

    localparam integer WIN_W = $clog2(WINDOW);
    logic [WIN_W-1:0] win_cnt;
    logic [7:0]       peak1, peak2, level1, level2;
    logic [1:0]       stage1, stage2;

    function automatic logic [1:0] next_stage(input logic gate, input logic [7:0] new_lvl,
                                              input logic [7:0] old_lvl);
        if (gate)              return ({1'b0, new_lvl} > {1'b0, old_lvl} + 9'(STAGE_MARGIN)) ? 2'd1 : 2'd2;  // attack / decay
        else if (new_lvl != 0) return 2'd3;                               // release
        else                   return 2'd0;                               // off
    endfunction

    always_ff @(posedge clk) begin
        if (rst) begin
            win_cnt <= '0;
            peak1 <= '0; peak2 <= '0; level1 <= '0; level2 <= '0;
            stage1 <= '0; stage2 <= '0;
        end
        else if (sample_en) begin
            if (win_cnt == WINDOW - 1) begin
                win_cnt <= '0;
                level1  <= (mag(voice1_sample) > peak1) ? mag(voice1_sample) : peak1;
                level2  <= (mag(voice2_sample) > peak2) ? mag(voice2_sample) : peak2;
                stage1  <= next_stage(gate_sync[0], (mag(voice1_sample) > peak1) ? mag(voice1_sample) : peak1, level1);
                stage2  <= next_stage(gate_sync[1], (mag(voice2_sample) > peak2) ? mag(voice2_sample) : peak2, level2);
                peak1   <= '0;
                peak2   <= '0;
            end
            else begin
                win_cnt <= win_cnt + 1'b1;
                if (mag(voice1_sample) > peak1) peak1 <= mag(voice1_sample);
                if (mag(voice2_sample) > peak2) peak2 <= mag(voice2_sample);
            end
        end
    end

    // on-screen piano: octave 4 -> leftmost key is C4 = note index 39
    localparam logic [6:0] C4_IDX = 7'd39;
    logic [24:0] keys_down;
    always_comb begin
        keys_down = '0;
        if (gate_sync[0] && n1 >= C4_IDX && n1 <= C4_IDX + 7'd24) keys_down[n1 - C4_IDX] = 1'b1;
        if (gate_sync[1] && n2 >= C4_IDX && n2 <= C4_IDX + 7'd24) keys_down[n2 - C4_IDX] = 1'b1;
    end

    // ---------------- display ----------------
    hdmi_display_top u_display (
        .clk(clk), .rst(rst),
        .sample_en(sample_en), .mixed_sample(audio_sample),
        .keys_down(keys_down), .octave(3'd4), .sustain(sus_sync),
        .voice_note ({7'd0, 7'd0, n2, n1}),
        .voice_stage({2'd0, 2'd0, stage2, stage1}),
        .voice_level({8'd0, 8'd0, level2, level1}),
        .hdmi_tmds_clk_p(hdmi_tmds_clk_p), .hdmi_tmds_clk_n(hdmi_tmds_clk_n),
        .hdmi_tmds_data_p(hdmi_tmds_data_p), .hdmi_tmds_data_n(hdmi_tmds_data_n)
    );

endmodule
