// piano_envelope.sv
// Amplitude envelope for one piano voice with six harmonics.
//
// What it models (all per harmonic, h = 0 is the fundamental):
//   hammer attack  linear rise to full level in ATTACK_US (default 2 ms):
//                  short and sharp, but starts from the current level, so it
//                  never steps (no click)
//   two-stage      exponential decay: a faster "prompt" decay (DECAY1_MS)
//   decay          down to the knee (full scale >> KNEE_SHIFT, -12 dB by
//                  default), then a slow "aftersound" decay (DECAY2_MS),
//                  as in a real piano where the string pair/triplet drifts
//                  out of phase
//   harmonic       harmonic h decays HARM_DAMP byte h / 16 times faster than the
//   damping        fundamental, so the tone gets darker as it rings
//   key tracking   while the key is held, decay is (1 + note/2^KEYTRACK_SHIFT)
//                  times faster: high notes ring shorter than low notes
//   release        key up (and pedal up): exponential damper fade, time
//                  constant RELEASE_MS (scaled by HARM_DAMP too)
//   sustain pedal  while 'sustain' is high, key up does not release
//   retrigger      key down again (rising gate) or a 'strike' pulse restarts
//                  the attack from wherever each harmonic currently is
//   short tap      a hammer always completes its strike: a gate shorter than
//                  the attack still rises to full level, then releases
//
// Exponential decay without division:
//   g[n+1] = g[n] - g[n]*r / 2^32,   r = 2^32 * damp / (16 * tau_samples)
// The rates r are constants computed at elaboration; at run time there is
// only one multiply per harmonic, done serially (6 harmonics x 4 clocks)
// on a single shared multiplier after each sample_en. The bits of g*r
// below the decrement are accumulated (16-bit residue per harmonic), so
// slow decays don't stall at small levels.
//
// Interface (PROPOSED, to be agreed with Krishen):
//   gain[h]     unsigned, 32768 = full scale (same format as adsr_envelope:
//               out = (sample * {1'b0, gain}) >>> 15)
//   gain_valid  1-clock pulse when all six gains have been updated, a fixed
//               25 clocks after sample_en; gains hold until the next one
//   stage/level same encoding as the HDMI display: stage 0 off, 1 attack,
//               2 decay (key/pedal held), 3 release; level = fundamental
//               gain, 0..255
//   active      voice is sounding (for voice allocation)
//
// Needs at least 26 clocks between sample_en pulses (2000 at 50 kHz).
module piano_envelope #(
    parameter integer SAMPLE_HZ      = 50_000,
    parameter integer ATTACK_US      = 2_000,
    parameter integer DECAY1_MS      = 600,     // prompt decay time constant, at note 0
    parameter integer DECAY2_MS      = 6_000,   // aftersound time constant, at note 0
    parameter integer KNEE_SHIFT     = 2,       // knee = full scale >> KNEE_SHIFT
    parameter integer RELEASE_MS     = 60,      // damper time constant
    parameter integer KEYTRACK_SHIFT = 4,       // decay x (1 + note / 16)
    parameter integer FLOOR_SHIFT    = 14,      // below full >> 14 (-84 dB) -> 0
    // per-harmonic decay multiplier x16, 8 bits each, h0 in the low byte
    // (h0 = 1.0x, 1.5x, 2.0x, 2.75x, 3.5x, h5 = 4.5x)
    parameter logic [47:0] HARM_DAMP = {8'd72, 8'd56, 8'd44, 8'd32, 8'd24, 8'd16}
)(
    input  logic             clk,
    input  logic             rst,          // active-high, sync
    input  logic             sample_en,    // one pulse per audio sample
    input  logic             gate,         // key held
    input  logic             strike,       // optional 1-clock re-strike pulse
    input  logic             sustain,      // sustain pedal
    input  logic [6:0]       note_sel,     // note_lut index (0 = A0 .. 87 = C8)

    output logic [5:0][15:0] gain,
    output logic             gain_valid,
    output logic             active,
    output logic [1:0]       stage,
    output logic [7:0]       level
);

    localparam logic [31:0] UNITY = 32'h8000_0000;
    localparam logic [31:0] KNEE  = UNITY >> KNEE_SHIFT;
    localparam logic [31:0] FLOOR = UNITY >> FLOOR_SHIFT;

    // ---------------- elaboration-time constants ----------------
    localparam integer ATTACK_SAMPLES_RAW = (ATTACK_US * (SAMPLE_HZ / 1000)) / 1000;
    localparam integer ATTACK_SAMPLES     = (ATTACK_SAMPLES_RAW < 1) ? 1 : ATTACK_SAMPLES_RAW;
    localparam logic [31:0] ATTACK_INC    = (UNITY + ATTACK_SAMPLES - 1) / ATTACK_SAMPLES;

    // r = 2^32 * damp / (16 * tau_samples), clamped below 2^31
    function automatic logic [31:0] calc_rate(input integer ms, input integer damp_x16);
        logic [63:0] tau, r;
        tau = (64'(ms) * 64'(SAMPLE_HZ)) / 64'd1000;
        if (tau < 64'd1) tau = 64'd1;
        r = ((64'd1 << 32) * 64'(damp_x16)) / (tau * 64'd16);
        if (r > 64'h7FFF_FFFF) r = 64'h7FFF_FFFF;
        return r[31:0];
    endfunction

    function automatic logic [6*32-1:0] rate_table(input integer ms);
        logic [6*32-1:0] t;
        for (int k = 0; k < 6; k++) t[k*32 +: 32] = calc_rate(ms, HARM_DAMP[k*8 +: 8]);
        return t;
    endfunction

    localparam logic [6*32-1:0] R_D1  = rate_table(DECAY1_MS);
    localparam logic [6*32-1:0] R_D2  = rate_table(DECAY2_MS);
    localparam logic [6*32-1:0] R_REL = rate_table(RELEASE_MS);

    // ---------------- per-harmonic state ----------------
    logic [31:0] g   [0:5];     // level, UNITY = full scale
    logic [15:0] res [0:5];     // fractional residue of the decrement
    logic [5:0]  attacking;

    // ---------------- events ----------------
    logic gate_prev, strike_pend, held_s;

    // ---------------- serial update engine ----------------
    logic        busy, publish;
    logic [2:0]  h;
    logic [1:0]  ph;
    logic [31:0] g_cur, r_sel, r_eff;
    logic        kt_on;
    logic [63:0] prod;

    // key-tracked rate (combinational from r_sel, registered into r_eff)
    logic [38:0] r_kt;
    assign r_kt = {7'd0, r_sel} + ((r_sel * note_sel) >> KEYTRACK_SHIFT);

    // decrement with residue carry
    logic [16:0] res_sum;
    logic [32:0] dec;
    assign res_sum = {1'b0, res[h]} + {1'b0, prod[31:16]};
    assign dec     = {1'b0, prod[63:32]} + 33'(res_sum[16]);

    logic [32:0] g_up;
    assign g_up = {1'b0, g_cur} + {1'b0, ATTACK_INC};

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
            busy        <= 1'b0;
            publish     <= 1'b0;
            h           <= '0;
            ph          <= '0;
            g_cur       <= '0;
            r_sel       <= '0;
            r_eff       <= '0;
            kt_on       <= 1'b0;
            prod        <= '0;
        end
        else begin
            publish <= 1'b0;
            if (strike) strike_pend <= 1'b1;

            if (sample_en && !busy) begin
                // sample the controls once per audio sample
                held_s      <= gate | sustain;
                gate_prev   <= gate;
                strike_pend <= 1'b0;
                if ((gate && !gate_prev) || strike_pend || strike)
                    attacking <= '1;
                busy <= 1'b1;
                h    <= '0;
                ph   <= '0;
            end
            else if (busy) begin
                ph <= ph + 2'd1;
                case (ph)
                    2'd0: begin                         // pick the rate
                        g_cur <= g[h];
                        kt_on <= held_s;
                        if (!held_s)         r_sel <= R_REL[h*32 +: 32];
                        else if (g[h] > KNEE) r_sel <= R_D1[h*32 +: 32];
                        else                 r_sel <= R_D2[h*32 +: 32];
                    end
                    2'd1: begin                         // key tracking
                        if (!kt_on)                   r_eff <= r_sel;
                        else if (r_kt > 39'h7FFF_FFFF) r_eff <= 32'h7FFF_FFFF;
                        else                          r_eff <= r_kt[31:0];
                    end
                    2'd2: prod <= g_cur * r_eff;        // shared multiplier
                    2'd3: begin                         // update
                        if (attacking[h]) begin
                            if (g_up >= {1'b0, UNITY}) begin
                                g[h]         <= UNITY;
                                attacking[h] <= 1'b0;
                            end
                            else g[h] <= g_up[31:0];
                            res[h] <= '0;
                        end
                        else if (dec >= {1'b0, g_cur} || (g_cur - dec[31:0]) < FLOOR) begin
                            g[h]   <= '0;
                            res[h] <= '0;
                        end
                        else begin
                            g[h]   <= g_cur - dec[31:0];
                            res[h] <= res_sum[15:0];
                        end

                        if (h == 3'd5) begin
                            busy    <= 1'b0;
                            publish <= 1'b1;
                        end
                        else h <= h + 3'd1;
                    end
                endcase
            end
        end
    end

    // ---------------- outputs (all change together, once per sample) ----------------
    logic any_on;
    always_comb begin
        any_on = 1'b0;
        for (int k = 0; k < 6; k++) any_on |= (g[k] != 0);
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            gain       <= '0;
            gain_valid <= 1'b0;
            active     <= 1'b0;
            stage      <= 2'd0;
            level      <= '0;
        end
        else begin
            gain_valid <= publish;
            if (publish) begin
                for (int k = 0; k < 6; k++) gain[k] <= g[k][31:16];
                active <= any_on || (attacking != 0);
                if (attacking != 0)  stage <= 2'd1;
                else if (!any_on)    stage <= 2'd0;
                else if (!held_s)    stage <= 2'd3;
                else                 stage <= 2'd2;
                level <= (g[0][31:23] > 9'd255) ? 8'd255 : g[0][30:23];
            end
        end
    end

endmodule
