
module urbana_hdmi_bringup_top #(
    parameter integer CYCLES_PER_SAMPLE = 2000,
    parameter integer DEBOUNCE_CYCLES   = 1_000_000,
    parameter integer WINDOW            = 1024,
    parameter integer STAGE_MARGIN      = 4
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

    // ==========================================
    // RESET SYNCHRONIZATION
    // ==========================================

    (* ASYNC_REG = "TRUE" *)
    logic [1:0] reset_sync = 2'b11;

    always_ff @(posedge clk)
        reset_sync <= {reset_sync[0], reset};

    logic rst;
    assign rst = reset_sync[1];

    // ==========================================
    // AUDIO SYNTHESIZER SIGNALS
    // ==========================================

    logic [6:0] note_sel;
    logic [6:0] n1, n2;
    logic [1:0] waveform_sel;

    logic [31:0] phase_inc;
    logic [31:0] phase_inc2;

    logic sample_en;

    logic signed [15:0] voice1_sample;
    logic signed [15:0] voice2_sample;
    logic signed [15:0] audio_sample;

    logic pwm_out;

    // ==========================================
    // SWITCH SYNCHRONIZATION
    // ==========================================

    (* ASYNC_REG = "TRUE" *)
    logic [1:0] gate_meta, gate_sync;

    (* ASYNC_REG = "TRUE" *)
    logic sus_meta, sus_sync;

    always_ff @(posedge clk) begin
        if (rst) begin
            gate_meta <= '0;
            gate_sync <= '0;
            sus_meta  <= 1'b0;
            sus_sync  <= 1'b0;
        end else begin
            gate_meta <= sw_i[10:9];
            gate_sync <= gate_meta;

            sus_meta <= sw_i[11];
            sus_sync <= sus_meta;
        end
    end

    manual_controls #(
        .STABLE_CYCLES(DEBOUNCE_CYCLES)
    ) controls (
        .clk(clk),
        .rst(rst),
        .sw(sw_i),
        .note_sel(note_sel),
        .waveform_sel(waveform_sel)
    );

    // ==========================================
    // NOTE SELECTION
    // ==========================================

    // Voice 1: selected note, limited to C8
    assign n1 = (note_sel > 7'd87)
              ? 7'd87 : note_sel;

    // Voice 2: one octave above voice 1
    assign n2 = (n1 > 7'd75)
              ? 7'd87 : n1 + 7'd12;

    note_lut notes (
        .note_sel(n1),
        .phase_inc(phase_inc)
    );

    note_lut notes2 (
        .note_sel(n2),
        .phase_inc(phase_inc2)
    );

    // ==========================================
    // UPDATED HYBRID DPW SYNTHESIZER
    // ==========================================

    synth_top #(
        .CYCLES_PER_SAMPLE(CYCLES_PER_SAMPLE)
    ) synth (
        .clk(clk),
        .rst(rst),

        .gate1(gate_sync[0]),
        .phase_inc1(phase_inc),
        .waveform_sel1(waveform_sel),
        .note_sel1(n1),

        .gate2(gate_sync[1]),
        .phase_inc2(phase_inc2),
        .waveform_sel2(waveform_sel),
        .note_sel2(n2),

        .sample_en(sample_en),
        .voice1_sample(voice1_sample),
        .voice2_sample(voice2_sample),
        .mixed_sample(audio_sample)
    );

    // ==========================================
    // PHYSICAL AUDIO OUTPUT
    // ==========================================

    audio_pwm pwm_inst (
        .clk(clk),
        .rst(rst),
        .audio_sample(audio_sample),
        .pwm_out(pwm_out)
    );

    assign audio_l = pwm_out;
    assign audio_r = pwm_out;

    // ==========================================
    // DSP PIPELINE LATENCY COMPENSATION
    // ==========================================
    //
    // Cycle 0  : sample_en
    // Cycle 24 : DDS sample and valid updated
    // Cycle 25 : synth_voice product updated
    // Cycle 26 : new mixed sample can be captured
    //
    // waveform_capture already adds 2 cycles.
    // Supply a strobe delayed by 24 cycles.

    logic [25:0] sample_en_pipe;

    logic display_sample_en;
    logic status_sample_en;

    always_ff @(posedge clk) begin
        if (rst)
            sample_en_pipe <= '0;
        else
            sample_en_pipe <= {
                sample_en_pipe[24:0],
                sample_en
            };
    end

    assign display_sample_en = sample_en_pipe[23];
    assign status_sample_en  = sample_en_pipe[25];

    // ==========================================
    // VOICE AMPLITUDE MEASUREMENT
    // ==========================================

    function automatic logic [7:0] mag(
        input logic signed [15:0] s
    );
        logic [15:0] a;

        a = s[15] ? 16'(-s) : 16'(s);

        return (a[15:7] > 9'd255)
             ? 8'd255 : a[14:7];
    endfunction

    localparam integer WIN_W =
        (WINDOW > 1) ? $clog2(WINDOW) : 1;

    logic [WIN_W-1:0] win_cnt;

    logic [7:0] peak1, peak2;
    logic [7:0] level1, level2;

    logic [1:0] stage1, stage2;

    // ==========================================
    // ESTIMATED ADSR STAGE
    // ==========================================

    function automatic logic [1:0] next_stage(
        input logic gate,
        input logic [7:0] new_lvl,
        input logic [7:0] old_lvl
    );

        if (gate)
            return (
                {1'b0, new_lvl} >
                {1'b0, old_lvl} + 9'(STAGE_MARGIN)
            ) ? 2'd1 : 2'd2;

        else if (new_lvl != 0)
            return 2'd3;

        else
            return 2'd0;

    endfunction

    always_ff @(posedge clk) begin
        if (rst) begin
            win_cnt <= '0;

            peak1 <= '0;
            peak2 <= '0;

            level1 <= '0;
            level2 <= '0;

            stage1 <= '0;
            stage2 <= '0;

        end else if (status_sample_en) begin

            if (win_cnt == WINDOW - 1) begin

                win_cnt <= '0;

                level1 <=
                    (mag(voice1_sample) > peak1)
                    ? mag(voice1_sample) : peak1;

                level2 <=
                    (mag(voice2_sample) > peak2)
                    ? mag(voice2_sample) : peak2;

                stage1 <= next_stage(
                    gate_sync[0],
                    (mag(voice1_sample) > peak1)
                    ? mag(voice1_sample) : peak1,
                    level1
                );

                stage2 <= next_stage(
                    gate_sync[1],
                    (mag(voice2_sample) > peak2)
                    ? mag(voice2_sample) : peak2,
                    level2
                );

                peak1 <= '0;
                peak2 <= '0;

            end else begin

                win_cnt <= win_cnt + 1'b1;

                if (mag(voice1_sample) > peak1)
                    peak1 <= mag(voice1_sample);

                if (mag(voice2_sample) > peak2)
                    peak2 <= mag(voice2_sample);

            end
        end
    end

    // ==========================================
    // PIANO KEY HIGHLIGHTING
    // ==========================================

    localparam logic [6:0] C4_IDX = 7'd39;

    logic [24:0] keys_down;

    always_comb begin

        keys_down = '0;

        if (gate_sync[0] &&
            n1 >= C4_IDX &&
            n1 <= C4_IDX + 7'd24)

            keys_down[n1 - C4_IDX] = 1'b1;

        if (gate_sync[1] &&
            n2 >= C4_IDX &&
            n2 <= C4_IDX + 7'd24)

            keys_down[n2 - C4_IDX] = 1'b1;

    end

    // ==========================================
    // HDMI DISPLAY SUBSYSTEM
    // ==========================================

    hdmi_display_top u_display (
        .clk(clk),
        .rst(rst),

        .sample_en(display_sample_en),
        .mixed_sample(audio_sample),

        .keys_down(keys_down),
        .octave(3'd4),
        .sustain(sus_sync),

        .voice_note({
            7'd0, 7'd0, n2, n1
        }),

        .voice_stage({
            2'd0, 2'd0, stage2, stage1
        }),

        .voice_level({
            8'd0, 8'd0, level2, level1
        }),

        // both voices use the switch-selected instrument
        .instrument(waveform_sel),
        .voice_instr({
            2'd0, 2'd0, waveform_sel, waveform_sel
        }),

        .hdmi_tmds_clk_p(hdmi_tmds_clk_p),
        .hdmi_tmds_clk_n(hdmi_tmds_clk_n),
        .hdmi_tmds_data_p(hdmi_tmds_data_p),
        .hdmi_tmds_data_n(hdmi_tmds_data_n)
    );

endmodule
