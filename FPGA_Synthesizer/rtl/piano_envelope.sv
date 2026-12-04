module piano_envelope #(
    parameter integer SAMPLE_HZ      = 50_000,
    parameter integer ATTACK_US      = 2_000,
    parameter integer DECAY1_MS      = 600,
    parameter integer DECAY2_MS      = 6_000,
    parameter integer KNEE_SHIFT     = 2,
    parameter integer RELEASE_MS    = 60,
    parameter integer KEYTRACK_SHIFT = 4,
    parameter integer FLOOR_SHIFT    = 14,

    parameter logic [47:0] HARM_DAMP = {
        8'd72, 8'd56, 8'd44,
        8'd32, 8'd24, 8'd16
    }
)(
    input logic clk,
    input logic rst,
    input logic sample_en,
    input logic gate,
    input logic strike,
    input logic sustain,
    input logic [6:0] note_sel,

    output logic [5:0][15:0] gain,
    output logic gain_valid,
    output logic active,
    output logic [1:0] stage,
    output logic [7:0] level
);

    // =========================================
    // CONSTANTS
    // =========================================

    localparam logic [31:0] UNITY = 32'h8000_0000;
    localparam logic [31:0] KNEE  = UNITY >> KNEE_SHIFT;
    localparam logic [31:0] FLOOR = UNITY >> FLOOR_SHIFT;

    localparam integer ATTACK_SAMPLES_RAW =
        (ATTACK_US * (SAMPLE_HZ / 1000)) / 1000;

    localparam integer ATTACK_SAMPLES =
        (ATTACK_SAMPLES_RAW < 1)
        ? 1 : ATTACK_SAMPLES_RAW;

    localparam logic [31:0] ATTACK_INC =
        (UNITY + ATTACK_SAMPLES - 1) / ATTACK_SAMPLES;

    // =========================================
    // DECAY RATE TABLES
    // =========================================

    function automatic logic [31:0] calc_rate(
        input integer ms,
        input integer damp_x16
    );

        logic [63:0] tau;
        logic [63:0] r;

        tau = (64'(ms) * 64'(SAMPLE_HZ)) / 64'd1000;

        if (tau < 64'd1)
            tau = 64'd1;

        r = ((64'd1 << 32) * 64'(damp_x16))
            / (tau * 64'd16);

        if (r > 64'h7FFF_FFFF)
            r = 64'h7FFF_FFFF;

        return r[31:0];

    endfunction

    function automatic logic [191:0] rate_table(
        input integer ms
    );

        logic [191:0] t;

        for (int k = 0; k < 6; k++)
            t[k*32 +: 32] =
                calc_rate(ms, HARM_DAMP[k*8 +: 8]);

        return t;

    endfunction

    localparam logic [191:0] R_D1 =
        rate_table(DECAY1_MS);

    localparam logic [191:0] R_D2 =
        rate_table(DECAY2_MS);

    localparam logic [191:0] R_REL =
        rate_table(RELEASE_MS);

    // =========================================
    // PER-HARMONIC STATE
    // =========================================

    logic [31:0] g [0:5];
    logic [15:0] res [0:5];
    logic [5:0] attacking;

    logic gate_prev;
    logic strike_pend;
    logic held_s;
    logic [6:0] note_q;

    logic busy;
    logic publish;

    logic [2:0] h;
    logic [3:0] ph;

    // =========================================
    // PIPELINE REGISTERS
    // =========================================

    logic [31:0] g_cur;
    logic [15:0] res_cur;
    logic [31:0] r_sel;

    // Key-tracking multiplication
    (* keep = "true" *)
    logic [22:0] kt_lo, kt_hi;

    (* keep = "true" *)
    logic [38:0] kt_product;

    (* keep = "true" *)
    logic [38:0] r_kt;

    (* keep = "true" *)
    logic [31:0] r_eff;

    // Four unsigned 16 x 16 partial products
    (* keep = "true" *)
    logic [31:0] pp_ll, pp_lh, pp_hl, pp_hh;

    // Product reconstruction
    logic [32:0] cross_sum;
    logic [16:0] mid_sum;
    logic [32:0] hi_base;
    logic [31:0] prod_hi;

    // Envelope update arithmetic
    logic [16:0] res_sum;
    logic [32:0] dec;
    logic [32:0] diff;
    logic [32:0] g_up;

    // Final registered state
    logic [31:0] next_g;
    logic [15:0] next_res;
    logic next_attacking;

    // =========================================
    // PIPELINED ENVELOPE ENGINE
    // =========================================

    always_ff @(posedge clk) begin

        if (rst) begin

            for (int k = 0; k < 6; k++) begin
                g[k]   <= '0;
                res[k] <= '0;
            end

            attacking   <= '0;
            gate_prev   <= 1'b0;
            strike_pend <= 1'b0;
            held_s      <= 1'b0;
            note_q      <= '0;

            busy        <= 1'b0;
            publish     <= 1'b0;

            h           <= '0;
            ph          <= '0;

            g_cur       <= '0;
            res_cur     <= '0;
            r_sel       <= '0;

            kt_lo       <= '0;
            kt_hi       <= '0;
            kt_product  <= '0;
            r_kt        <= '0;
            r_eff       <= '0;

            pp_ll       <= '0;
            pp_lh       <= '0;
            pp_hl       <= '0;
            pp_hh       <= '0;

            cross_sum   <= '0;
            mid_sum     <= '0;
            hi_base     <= '0;
            prod_hi     <= '0;

            res_sum     <= '0;
            dec         <= '0;
            diff        <= '0;
            g_up        <= '0;

            next_g         <= '0;
            next_res       <= '0;
            next_attacking <= 1'b0;

        end else begin

            publish <= 1'b0;

            if (strike)
                strike_pend <= 1'b1;

            // Start processing an audio sample
            if (sample_en && !busy) begin

                held_s      <= gate | sustain;
                gate_prev   <= gate;
                note_q      <= note_sel;
                strike_pend <= 1'b0;

                if ((gate && !gate_prev) ||
                    strike_pend || strike)
                    attacking <= '1;

                busy <= 1'b1;
                h    <= 3'd0;
                ph   <= 4'd0;

            end else if (busy) begin

                ph <= ph + 4'd1;

                case (ph)

                    // =========================
                    // Stage 0: Read state
                    // =========================
                    4'd0: begin

                        g_cur   <= g[h];
                        res_cur <= res[h];

                        if (!held_s)
                            r_sel <= R_REL[h*32 +: 32];

                        else if (g[h] > KNEE)
                            r_sel <= R_D1[h*32 +: 32];

                        else
                            r_sel <= R_D2[h*32 +: 32];

                    end

                    // =========================
                    // Stage 1: Key multiplication
                    // =========================
                    4'd1: begin

                        kt_lo <= r_sel[15:0] * note_q;
                        kt_hi <= r_sel[31:16] * note_q;

                        g_up <= {1'b0, g_cur}
                              + {1'b0, ATTACK_INC};

                    end

                    // =========================
                    // Stage 2: Reconstruct key
                    // tracking product
                    // =========================
                    4'd2: begin

                        kt_product <=
                            {kt_hi, 16'd0}
                            + {16'd0, kt_lo};

                    end

                    // =========================
                    // Stage 3: Key tracking add
                    // =========================
                    4'd3: begin

                        r_kt <= {7'd0, r_sel}
                              + (kt_product
                                 >> KEYTRACK_SHIFT);

                    end

                    // =========================
                    // Stage 4: Clamp rate
                    // =========================
                    4'd4: begin

                        if (!held_s)
                            r_eff <= r_sel;

                        else if (r_kt > 39'h7FFF_FFFF)
                            r_eff <= 32'h7FFF_FFFF;

                        else
                            r_eff <= r_kt[31:0];

                    end

                    // =========================
                    // Stage 5: Partial products
                    // =========================
                    4'd5: begin

                        pp_ll <= g_cur[15:0]
                               * r_eff[15:0];

                        pp_lh <= g_cur[15:0]
                               * r_eff[31:16];

                        pp_hl <= g_cur[31:16]
                               * r_eff[15:0];

                        pp_hh <= g_cur[31:16]
                               * r_eff[31:16];

                    end

                    // =========================
                    // Stage 6: Cross-product sum
                    // =========================
                    4'd6: begin

                        cross_sum <= {1'b0, pp_lh}
                                   + {1'b0, pp_hl};

                    end

                    // =========================
                    // Stage 7: Product segments
                    // =========================
                    4'd7: begin

                        mid_sum <=
                            {1'b0, pp_ll[31:16]}
                            + {1'b0, cross_sum[15:0]};

                        hi_base <=
                            {1'b0, pp_hh}
                            + {16'd0, cross_sum[32:16]};

                    end

                    // =========================
                    // Stage 8: Product carry
                    // and fractional residue
                    // =========================
                    4'd8: begin

                        prod_hi <= hi_base[31:0]
                                 + {31'd0, mid_sum[16]};

                        res_sum <= {1'b0, res_cur}
                                 + {1'b0, mid_sum[15:0]};

                    end

                    // =========================
                    // Stage 9: Decrement
                    // =========================
                    4'd9: begin

                        dec <= {1'b0, prod_hi}
                             + {32'd0, res_sum[16]};

                    end

                    // =========================
                    // Stage 10: Subtraction
                    // =========================
                    4'd10: begin

                        diff <= {1'b0, g_cur} - dec;

                    end

                    // =========================
                    // Stage 11: Attack / decay
                    // selection and clamping
                    // =========================
                    4'd11: begin

                        if (attacking[h]) begin

                            if (g_up >= {1'b0, UNITY}) begin

                                next_g <= UNITY;
                                next_attacking <= 1'b0;

                            end else begin

                                next_g <= g_up[31:0];
                                next_attacking <= 1'b1;

                            end

                            next_res <= '0;

                        end else begin

                            next_attacking <= 1'b0;

                            if (diff[32] ||
                                (diff == 33'd0) ||
                                (diff[31:0] < FLOOR)) begin

                                next_g   <= '0;
                                next_res <= '0;

                            end else begin

                                next_g <= diff[31:0];
                                next_res <= res_sum[15:0];

                            end

                        end

                    end

                    // =========================
                    // Stage 12: Commit state
                    // =========================
                    4'd12: begin

                        g[h]         <= next_g;
                        res[h]       <= next_res;
                        attacking[h] <= next_attacking;

                        ph <= 4'd0;

                        if (h == 3'd5) begin

                            busy    <= 1'b0;
                            publish <= 1'b1;

                        end else begin

                            h <= h + 3'd1;

                        end

                    end

                    default: begin
                        busy <= 1'b0;
                        ph   <= 4'd0;
                    end

                endcase

            end

        end

    end

    // =========================================
    // OUTPUT GENERATION
    // =========================================

    logic any_on;

    always_comb begin

        any_on = 1'b0;

        for (int k = 0; k < 6; k++)
            any_on |= (g[k] != 0);

    end

    always_ff @(posedge clk) begin

        if (rst) begin

            gain       <= '0;
            gain_valid <= 1'b0;
            active     <= 1'b0;
            stage      <= 2'd0;
            level      <= '0;

        end else begin

            gain_valid <= publish;

            if (publish) begin

                for (int k = 0; k < 6; k++)
                    gain[k] <= g[k][31:16];

                active <= any_on || (attacking != 0);

                if (attacking != 0)
                    stage <= 2'd1;

                else if (!any_on)
                    stage <= 2'd0;

                else if (!held_s)
                    stage <= 2'd3;

                else
                    stage <= 2'd2;

                level <= (g[0][31:23] > 9'd255)
                       ? 8'd255
                       : g[0][30:23];

            end

        end

    end

endmodule