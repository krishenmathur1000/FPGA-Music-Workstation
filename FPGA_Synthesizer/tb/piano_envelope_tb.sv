// piano_envelope_tb.sv
// Self-checking testbench for piano_envelope.
//
// Short time constants and sample_en every 32 clocks keep it fast; the
// envelope works in samples, so the shapes are the same as with the
// real 2000-clock sample period. Decay rates are compared with the
// analytical exponential (1 - damp/(16*tau) * keytrack)^N computed in real
// arithmetic here, not with a copy of the RTL.
//
// Checks
//   always    gains change only on gain_valid, once per sample, at a fixed
//             latency after sample_en; no gain ever moves by more than one
//             attack step in a sample (no clicks, including at release and
//             retrigger)
//   1 idle    all gains 0, stage 0, not active
//   2 attack  rises monotonically to 32768 in ATTACK samples (+/-1),
//             stage 1, all six harmonics together
//   3 decay1  per-harmonic decay over 100 samples matches the formula
//             within 1 %, and higher harmonics decay faster
//   4 decay2  below the knee the fundamental follows the slower
//             aftersound rate (1 %), slower than decay1
//   5 pedal   gate up with sustain down: still stage 2, still decay2
//   6 release pedal up: stage 3, release rate (1 %), reaches exactly 0,
//             then stage 0 / not active
//   7 retrig  re-press during decay: rises from the current level (no
//             drop), reaches 32768 in (1 - level) * ATTACK samples
//   8 retrig  re-press during release, and a 'strike' pulse while held
//   9 tap     1-sample gate: attack still completes, then releases
//  10 keytrk  note 60 decays (1 + 60/16) times faster than note 0 (1 %)
//  11 reset   mid-note reset clears everything
//  12 default parameters elaborate to sensible rates
//  13 deep decay: a second instance with a -120 dB floor holds a note until
//     it reaches 0; the time must match the two exponentials (+/-3 %). A
//     decay without the fractional residue would stall far above the floor
`timescale 1ns/1ps

module piano_envelope_tb;

    localparam integer CYC        = 32;       // clocks per sample (sim only)
    localparam integer FS         = 50_000;
    localparam integer ATTACK_US  = 1_000;    // 50 samples
    localparam integer D1_MS      = 40;       // tau 2000 samples
    localparam integer D2_MS      = 200;      // tau 10000 samples
    localparam integer REL_MS     = 10;       // tau 500 samples
    localparam integer ATTACK_N   = ATTACK_US * FS / 1_000_000;
    localparam integer MAX_STEP   = (32768 + ATTACK_N - 1) / ATTACK_N + 1;
    // per-harmonic decay multiplier x16 (the RTL default HARM_DAMP)
    function automatic integer DAMP(input integer k);
        case (k) 0: return 16; 1: return 24; 2: return 32; 3: return 44; 4: return 56; default: return 72; endcase
    endfunction

    logic clk = 0;
    always #5 clk = ~clk;

    logic             rst = 1, sample_en = 0, gate = 0, strike = 0, sustain = 0;
    logic [6:0]       note_sel = 0;
    logic [5:0][15:0] gain;
    logic             gain_valid, active;
    logic [1:0]       stage;
    logic [7:0]       level;

    piano_envelope #(
        .SAMPLE_HZ(FS), .ATTACK_US(ATTACK_US), .DECAY1_MS(D1_MS),
        .DECAY2_MS(D2_MS), .RELEASE_MS(REL_MS)
    ) dut (.*);

    // default-parameter instance, only to check its constants
    piano_envelope u_default (
        .clk(clk), .rst(rst), .sample_en(1'b0), .gate(1'b0), .strike(1'b0),
        .sustain(1'b0), .note_sel(7'd0),
        .gain(), .gain_valid(), .active(), .stage(), .level()
    );

    integer errors = 0;
    task automatic err(input string msg);
        errors++;
        if (errors <= 25) $display("ERROR @%0t: %s", $time, msg);
    endtask

    // deep-decay instance (check 13): same rates, floor at full >> 20
    logic             gate_d = 0, rst_d = 1;   // own reset: not hit by check 11
    logic [5:0][15:0] gain_d;
    logic             valid_d, active_d;
    logic [1:0]       stage_d;
    logic [7:0]       level_d;
    piano_envelope #(
        .SAMPLE_HZ(FS), .ATTACK_US(ATTACK_US), .DECAY1_MS(D1_MS),
        .DECAY2_MS(D2_MS), .RELEASE_MS(REL_MS), .FLOOR_SHIFT(20)
    ) u_deep (
        .clk(clk), .rst(rst_d), .sample_en(sample_en), .gate(gate_d), .strike(1'b0),
        .sustain(1'b0), .note_sel(7'd0),
        .gain(gain_d), .gain_valid(valid_d), .active(active_d), .stage(stage_d), .level(level_d)
    );

    integer deep_n = 0, deep_done = 0;
    initial begin
        @(negedge rst);
        rst_d = 0;
        gate_d = 1;
        while (u_deep.g[0] != 0 || deep_n < ATTACK_N + 10) begin
            @(posedge clk);
            if (valid_d) deep_n++;
            if (deep_n > 400000) break;
        end
        deep_done = 1;
    end

    // ---------------- sample_en ----------------
    integer cyc_cnt = 0;
    always @(posedge clk) begin
        if (cyc_cnt == CYC - 1) begin cyc_cnt <= 0; sample_en <= 1; end
        else begin cyc_cnt <= cyc_cnt + 1; sample_en <= 0; end
    end

    // ---------------- monitors ----------------
    integer      n_samp = 0;              // gain_valid count
    integer      g [0:5];                 // latest gains
    integer      gp [0:5];                // previous sample's gains
    logic [5:0][15:0] gain_q;
    integer      since_en = 0, latency = -1;
    logic        check_steps = 1;

    always @(posedge clk) begin
        // fixed latency sample_en -> gain_valid
        if (sample_en) since_en <= 0; else since_en <= since_en + 1;
        if (!rst && gain_valid) begin
            if (latency < 0) latency = since_en;
            else if (since_en != latency) err($sformatf("gain_valid latency %0d, was %0d", since_en, latency));
        end
        // gains only change together with gain_valid
        if (!rst && gain !== gain_q && !gain_valid) err("gain changed without gain_valid");
        gain_q <= gain;
    end

    always @(posedge clk) if (!rst && gain_valid) begin
        for (int k = 0; k < 6; k++) begin
            gp[k] = g[k];
            g[k]  = gain[k];
            if (check_steps && (g[k] - gp[k] > MAX_STEP || gp[k] - g[k] > MAX_STEP))
                err($sformatf("h%0d jumped %0d -> %0d (click)", k, gp[k], g[k]));
            if (g[k] > 32768) err($sformatf("h%0d above full scale: %0d", k, g[k]));
        end
        n_samp++;
    end

    task automatic samples(input integer n);
        repeat (n) begin
            @(posedge clk);
            while (!gain_valid) @(posedge clk);
        end
        @(negedge clk);
    endtask

    // ---------------- helpers ----------------
    function automatic real expected_ratio(input integer tau_ms, input integer damp,
                                           input integer note, input integer n);
        real r;
        r = (real'(damp) / 16.0) / (real'(tau_ms) * FS / 1000.0) * (1.0 + real'(note) / 16.0);
        return $exp(real'(n) * $ln(1.0 - r));
    endfunction

    task automatic check_ratio(input string what, input integer a, input integer b,
                               input real exp_r, output real got_r);
        got_r = real'(b) / real'(a);
        if (got_r < exp_r * 0.99 || got_r > exp_r * 1.01)
            err($sformatf("%s: ratio %f, expected %f", what, got_r, exp_r));
        else
            $display("  ok  %-34s ratio %f (expected %f)", what, got_r, exp_r);
    endtask

    task automatic expect_eq(input string what, input integer got, input integer exp);
        if (got !== exp) err($sformatf("%s = %0d, expected %0d", what, got, exp));
        else             $display("  ok  %-34s = %0d", what, got);
    endtask

    // count samples until gain[0] reaches full scale (or give up)
    task automatic samples_to_full(output integer n);
        n = 0;
        while (g[0] != 32768 && n < 10 * ATTACK_N) begin samples(1); n++; end
    endtask

    // ---------------- stimulus ----------------
    integer a [0:5], n, lvl;
    real    rr [0:5], r1, r2, r_note0;

    initial begin
        repeat (10) @(posedge clk);
        rst = 0;

        // 12. default constants
        $display("12. default parameters");
        $display("      attack %0d samples, inc %0d; D1 r0 %0d, D2 r0 %0d, REL r0 %0d",
                 u_default.ATTACK_SAMPLES, u_default.ATTACK_INC,
                 u_default.R_D1[31:0], u_default.R_D2[31:0], u_default.R_REL[31:0]);
        expect_eq("default attack samples (2 ms)", u_default.ATTACK_SAMPLES, 100);
        if (u_default.R_D2[31:0] == 0 || u_default.R_REL[5*32 +: 32] >= 32'h8000_0000)
            err("default rates out of range");

        // 1. idle
        $display("1. idle");
        samples(10);
        expect_eq("gain h0 idle", g[0], 0);
        expect_eq("stage idle", stage, 0);
        expect_eq("active idle", active, 0);
        if (latency < 0 || latency >= CYC) err($sformatf("latency %0d", latency));
        else $display("  ok  gain_valid latency                 = %0d clocks after sample_en", latency);

        // 2. attack
        $display("2. attack (note 0)");
        note_sel = 0; gate = 1;
        samples(1);
        expect_eq("stage during attack", stage, 1);
        expect_eq("active", active, 1);
        n = 1;
        while (g[0] != 32768 && n < 4 * ATTACK_N) begin
            samples(1); n++;
            if (g[0] < gp[0]) err("attack not monotonic");
        end
        if (n < ATTACK_N - 1 || n > ATTACK_N + 1) err($sformatf("attack took %0d samples, expected %0d", n, ATTACK_N));
        else $display("  ok  attack reached full in %0d samples (expected %0d)", n, ATTACK_N);
        for (int k = 1; k < 6; k++) if (g[k] != 32768) err($sformatf("h%0d at %0d after attack", k, g[k]));

        // 3. decay 1
        $display("3. prompt decay, per harmonic");
        samples(5);
        expect_eq("stage during decay", stage, 2);
        for (int k = 0; k < 6; k++) a[k] = g[k];
        samples(100);
        for (int k = 0; k < 6; k++)
            check_ratio($sformatf("decay1 h%0d over 100", k), a[k], g[k],
                        expected_ratio(D1_MS, DAMP(k), 0, 100), rr[k]);
        for (int k = 1; k < 6; k++)
            if (!(rr[k] < rr[k-1])) err($sformatf("h%0d does not decay faster than h%0d", k, k-1));
        $display("  ok  higher harmonics decay faster");
        r1 = rr[0];

        // 4. decay 2 (below the knee, 8192)
        $display("4. aftersound decay");
        while (g[0] > 8000) samples(1);
        samples(2);
        a[0] = g[0];
        samples(100);
        check_ratio("decay2 h0 over 100", a[0], g[0], expected_ratio(D2_MS, DAMP(0), 0, 100), r2);
        if (!(r2 > r1)) err("aftersound not slower than prompt decay");
        r_note0 = r2;

        // 5. sustain pedal holds
        $display("5. sustain pedal");
        sustain = 1; samples(1); gate = 0;
        samples(3);
        expect_eq("stage, key up + pedal", stage, 2);
        a[0] = g[0];
        samples(100);
        check_ratio("pedal decay h0 over 100", a[0], g[0], expected_ratio(D2_MS, DAMP(0), 0, 100), r2);

        // 6. release
        $display("6. release");
        sustain = 0;
        samples(3);
        expect_eq("stage in release", stage, 3);
        for (int k = 0; k < 6; k++) a[k] = g[k];
        samples(50);
        check_ratio("release h0 over 50", a[0], g[0], expected_ratio(REL_MS, DAMP(0), 0, 50), r2);
        check_ratio("release h2 over 50", a[2], g[2], expected_ratio(REL_MS, DAMP(2), 0, 50), r2);
        n = 0;
        while (stage != 0 && n < 20000) begin samples(1); n++; end
        expect_eq("stage after release", stage, 0);
        expect_eq("active after release", active, 0);
        for (int k = 0; k < 6; k++) if (g[k] != 0) err($sformatf("h%0d not 0 after release", k));
        $display("  ok  silent %0d samples after release started", n + 53);

        // 7. retrigger during decay
        $display("7. retrigger during decay");
        gate = 1; samples(ATTACK_N + 400);           // decays to ~0.8
        lvl = g[0];
        gate = 0; samples(1); gate = 1;              // re-press
        samples(1);
        if (g[0] < lvl - MAX_STEP) err("level dropped at retrigger");
        samples_to_full(n);
        $display("      from %0d: full in %0d samples", lvl, n + 1);
        if (n + 1 > ATTACK_N * (32768 - lvl) / 32768 + 3) err("retrigger attack too slow");
        expect_eq("stage after retrigger", stage, 1);

        // 8. retrigger during release, strike while held
        $display("8. retrigger in release, strike pulse");
        samples(300);
        gate = 0; samples(200);
        expect_eq("stage before re-press", stage, 3);
        lvl = g[0];
        gate = 1; samples(1);
        expect_eq("stage on re-press", stage, 1);
        samples_to_full(n);
        $display("      from %0d: full in %0d samples", lvl, n + 1);
        samples(500);
        @(negedge clk); strike = 1; @(negedge clk); strike = 0;
        samples(1);
        expect_eq("stage after strike pulse", stage, 1);
        samples_to_full(n);
        expect_eq("full after strike", g[0], 32768);

        // 9. short tap
        $display("9. short tap");
        gate = 0;
        while (stage != 0) samples(1);
        gate = 1; samples(1); gate = 0;
        samples_to_full(n);
        expect_eq("tap still reaches full", g[0], 32768);
        samples(3);
        expect_eq("tap then releases", stage, 3);
        while (stage != 0) samples(1);

        // 10. key tracking
        $display("10. key tracking");
        note_sel = 60; gate = 1;
        samples(ATTACK_N + 5);
        while (g[0] > 8000) samples(1);
        samples(2);
        a[0] = g[0];
        samples(100);
        check_ratio("note 60 decay2 h0 over 100", a[0], g[0], expected_ratio(D2_MS, DAMP(0), 60, 100), r1);
        // decay per sample relative to note 0: ln ratios should scale by 1 + 60/16
        r2 = $ln(r1) / $ln(r_note0);
        if (r2 < 4.75 * 0.98 || r2 > 4.75 * 1.02) err($sformatf("note 60 decays %f x note 0, expected 4.75", r2));
        else $display("  ok  note 60 decays %f x faster than note 0 (expected 4.75)", r2);

        // 11. reset
        $display("11. reset mid-note");
        check_steps = 0;
        rst = 1; repeat (3) @(posedge clk); rst = 0;
        gate = 0;
        samples(2);
        expect_eq("gain h0 after reset", g[0], 0);
        expect_eq("stage after reset", stage, 0);

        // 13. deep decay
        $display("13. deep decay to a -120 dB floor (key held)");
        wait (deep_done == 1);
        begin
            real t_exp;
            // attack, then tau 2000 down to the knee (2^29), then tau 10000 to 2^11
            t_exp = ATTACK_N + 2000.0 * $ln(4.0) + 10000.0 * $ln(2.0 ** 18);
            if (deep_n < t_exp * 0.97 || deep_n > t_exp * 1.03)
                err($sformatf("deep decay reached 0 after %0d samples, expected ~%0.0f", deep_n, t_exp));
            else $display("  ok  reached 0 after %0d samples (expected ~%0.0f)", deep_n, t_exp);
        end

        $display("%0d samples simulated", n_samp);
        if (errors == 0) $display("PIANO_ENVELOPE_TB PASSED");
        else             $display("PIANO_ENVELOPE_TB FAILED with %0d errors", errors);
        $finish;
    end

    initial begin
        #500ms;
        $display("PIANO_ENVELOPE_TB FAILED: timeout");
        $finish;
    end

endmodule
