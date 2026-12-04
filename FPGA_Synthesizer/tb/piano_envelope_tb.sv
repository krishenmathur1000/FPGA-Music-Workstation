`timescale 1ns/1ps

module piano_envelope_tb;

    localparam integer CYC        = 128;
    localparam integer FS         = 50_000;
    localparam integer ATTACK_US  = 1_000;
    localparam integer D1_MS      = 40;
    localparam integer D2_MS      = 200;
    localparam integer REL_MS     = 10;

    localparam integer ATTACK_N =
        ATTACK_US * FS / 1_000_000;

    localparam integer MAX_STEP =
        (32768 + ATTACK_N - 1) / ATTACK_N + 1;

    localparam integer EXPECTED_LATENCY = 79;

    function automatic integer DAMP(input integer k);
        case (k)
            0: return 16;
            1: return 24;
            2: return 32;
            3: return 44;
            4: return 56;
            default: return 72;
        endcase
    endfunction

    logic clk = 0;
    always #5 clk = ~clk;

    logic rst = 1;
    logic sample_en = 0;
    logic gate = 0;
    logic strike = 0;
    logic sustain = 0;

    logic [6:0] note_sel = 0;
    logic [5:0][15:0] gain;

    logic gain_valid;
    logic active;
    logic [1:0] stage;
    logic [7:0] level;

    piano_envelope #(
        .SAMPLE_HZ(FS),
        .ATTACK_US(ATTACK_US),
        .DECAY1_MS(D1_MS),
        .DECAY2_MS(D2_MS),
        .RELEASE_MS(REL_MS)
    ) dut (.*);

    // Default parameter verification

    piano_envelope u_default (
        .clk(clk),
        .rst(rst),
        .sample_en(1'b0),
        .gate(1'b0),
        .strike(1'b0),
        .sustain(1'b0),
        .note_sel(7'd0),
        .gain(),
        .gain_valid(),
        .active(),
        .stage(),
        .level()
    );

    integer errors = 0;

    task automatic err(input string msg);
        errors++;

        if (errors <= 25)
            $display("ERROR @%0t: %s", $time, msg);
    endtask

    // Deep-decay verification instance

    logic gate_d = 0;
    logic rst_d = 1;

    logic [5:0][15:0] gain_d;
    logic valid_d;
    logic active_d;
    logic [1:0] stage_d;
    logic [7:0] level_d;

    piano_envelope #(
        .SAMPLE_HZ(FS),
        .ATTACK_US(ATTACK_US),
        .DECAY1_MS(D1_MS),
        .DECAY2_MS(D2_MS),
        .RELEASE_MS(REL_MS),
        .FLOOR_SHIFT(20)
    ) u_deep (
        .clk(clk),
        .rst(rst_d),
        .sample_en(sample_en),
        .gate(gate_d),
        .strike(1'b0),
        .sustain(1'b0),
        .note_sel(7'd0),
        .gain(gain_d),
        .gain_valid(valid_d),
        .active(active_d),
        .stage(stage_d),
        .level(level_d)
    );

    integer deep_n = 0;
    integer deep_done = 0;

    initial begin
        @(negedge rst);

        rst_d = 0;
        gate_d = 1;

        while (u_deep.g[0] != 0 ||
               deep_n < ATTACK_N + 10) begin

            @(posedge clk);

            if (valid_d)
                deep_n++;

            if (deep_n > 400000)
                break;

        end

        deep_done = 1;
    end

    // Sample enable generator

    integer cyc_cnt = 0;

    always @(posedge clk) begin
        if (cyc_cnt == CYC - 1) begin
            cyc_cnt <= 0;
            sample_en <= 1;
        end else begin
            cyc_cnt <= cyc_cnt + 1;
            sample_en <= 0;
        end
    end

    // Continuous monitors

    integer n_samp = 0;
    integer g [0:5];
    integer gp [0:5];

    logic [5:0][15:0] gain_q;

    integer since_en = 0;
    integer latency = -1;

    logic check_steps = 1;

    always @(posedge clk) begin

        if (sample_en)
            since_en <= 0;
        else
            since_en <= since_en + 1;

        if (!rst && gain_valid) begin

            if (latency < 0)
                latency = since_en;

            else if (since_en != latency)
                err($sformatf(
                    "gain_valid latency %0d, expected %0d",
                    since_en, latency
                ));

        end

        if (!rst &&
            gain !== gain_q &&
            !gain_valid)

            err("gain changed without gain_valid");

        gain_q <= gain;

    end

    always @(posedge clk) begin

        if (!rst && gain_valid) begin

            for (int k = 0; k < 6; k++) begin

                gp[k] = g[k];
                g[k] = gain[k];

                if (check_steps &&
                   (g[k] - gp[k] > MAX_STEP ||
                    gp[k] - g[k] > MAX_STEP))

                    err($sformatf(
                        "h%0d jumped %0d -> %0d",
                        k, gp[k], g[k]
                    ));

                if (g[k] > 32768)
                    err($sformatf(
                        "h%0d above full scale: %0d",
                        k, g[k]
                    ));

            end

            n_samp++;

        end

    end

    // Wait for complete envelope samples

    task automatic samples(input integer n);

        repeat (n) begin
            @(posedge clk);

            while (!gain_valid)
                @(posedge clk);
        end

        @(negedge clk);

    endtask

    // Analytical reference calculations

    function automatic real expected_ratio(
        input integer tau_ms,
        input integer damp,
        input integer note,
        input integer n
    );

        real r;

        r = (real'(damp) / 16.0)
          / (real'(tau_ms) * FS / 1000.0)
          * (1.0 + real'(note) / 16.0);

        return $exp(real'(n) * $ln(1.0 - r));

    endfunction

    task automatic check_ratio(
        input string what,
        input integer a,
        input integer b,
        input real exp_r,
        output real got_r
    );

        got_r = real'(b) / real'(a);

        if (got_r < exp_r * 0.99 ||
            got_r > exp_r * 1.01)

            err($sformatf(
                "%s: ratio %f, expected %f",
                what, got_r, exp_r
            ));

        else
            $display(
                "PASS: %s ratio %f (expected %f)",
                what, got_r, exp_r
            );

    endtask

    task automatic expect_eq(
        input string what,
        input integer got,
        input integer exp
    );

        if (got !== exp)
            err($sformatf(
                "%s = %0d, expected %0d",
                what, got, exp
            ));

        else
            $display(
                "PASS: %s = %0d",
                what, got
            );

    endtask

    task automatic samples_to_full(
        output integer n
    );

        n = 0;

        while (g[0] != 32768 &&
               n < 10 * ATTACK_N) begin

            samples(1);
            n++;

        end

    endtask

    integer a [0:5];
    integer n;
    integer lvl;

    real rr [0:5];
    real r1;
    real r2;
    real r_note0;

    initial begin

        repeat (10) @(negedge clk);
        rst = 0;

        // TEST 12: Default parameters

        $display("TEST 12: Default parameters");

        $display(
            "Attack: %0d samples, increment: %0d",
            u_default.ATTACK_SAMPLES,
            u_default.ATTACK_INC
        );

        expect_eq(
            "Default attack samples",
            u_default.ATTACK_SAMPLES,
            100
        );

        if (u_default.R_D2[31:0] == 0 ||
            u_default.R_REL[5*32 +: 32]
                >= 32'h8000_0000)

            err("Default rates out of range");

        // TEST 1: Idle

        $display("TEST 1: Idle");

        samples(10);

        expect_eq("Idle gain", g[0], 0);
        expect_eq("Idle stage", stage, 0);
        expect_eq("Idle active", active, 0);

        expect_eq(
            "Envelope pipeline latency",
            latency,
            EXPECTED_LATENCY
        );

        // TEST 2: Attack

        $display("TEST 2: Attack");

        note_sel = 0;
        gate = 1;

        samples(1);

        expect_eq("Attack stage", stage, 1);
        expect_eq("Voice active", active, 1);

        n = 1;

        while (g[0] != 32768 &&
               n < 4 * ATTACK_N) begin

            samples(1);
            n++;

            if (g[0] < gp[0])
                err("Attack not monotonic");

        end

        if (n < ATTACK_N - 1 ||
            n > ATTACK_N + 1)

            err($sformatf(
                "Attack took %0d samples, expected %0d",
                n, ATTACK_N
            ));

        else
            $display(
                "PASS: Attack completed in %0d samples", n
            );

        for (int k = 1; k < 6; k++)
            if (g[k] != 32768)
                err($sformatf(
                    "Harmonic %0d not at full gain", k
                ));

        // TEST 3: Prompt decay

        $display("TEST 3: Prompt decay");

        samples(5);

        expect_eq("Decay stage", stage, 2);

        for (int k = 0; k < 6; k++)
            a[k] = g[k];

        samples(100);

        for (int k = 0; k < 6; k++)

            check_ratio(
                $sformatf("Decay1 harmonic %0d", k),
                a[k],
                g[k],
                expected_ratio(
                    D1_MS, DAMP(k), 0, 100
                ),
                rr[k]
            );

        for (int k = 1; k < 6; k++)
            if (!(rr[k] < rr[k-1]))
                err($sformatf(
                    "Harmonic %0d does not decay faster", k
                ));

        r1 = rr[0];

        // TEST 4: Aftersound decay

        $display("TEST 4: Aftersound decay");

        while (g[0] > 8000)
            samples(1);

        samples(2);

        a[0] = g[0];

        samples(100);

        check_ratio(
            "Decay2 fundamental",
            a[0],
            g[0],
            expected_ratio(
                D2_MS, DAMP(0), 0, 100
            ),
            r2
        );

        if (!(r2 > r1))
            err("Aftersound not slower than prompt decay");

        r_note0 = r2;

        // TEST 5: Sustain pedal

        $display("TEST 5: Sustain pedal");

        sustain = 1;
        samples(1);

        gate = 0;
        samples(3);

        expect_eq("Sustain stage", stage, 2);

        a[0] = g[0];
        samples(100);

        check_ratio(
            "Pedal decay",
            a[0],
            g[0],
            expected_ratio(
                D2_MS, DAMP(0), 0, 100
            ),
            r2
        );

        // TEST 6: Release

        $display("TEST 6: Release");

        sustain = 0;
        samples(3);

        expect_eq("Release stage", stage, 3);

        for (int k = 0; k < 6; k++)
            a[k] = g[k];

        samples(50);

        check_ratio(
            "Release fundamental",
            a[0],
            g[0],
            expected_ratio(
                REL_MS, DAMP(0), 0, 50
            ),
            r2
        );

        check_ratio(
            "Release harmonic 2",
            a[2],
            g[2],
            expected_ratio(
                REL_MS, DAMP(2), 0, 50
            ),
            r2
        );

        n = 0;

        while (stage != 0 && n < 20000) begin
            samples(1);
            n++;
        end

        expect_eq("Released stage", stage, 0);
        expect_eq("Released active", active, 0);

        for (int k = 0; k < 6; k++)
            if (g[k] != 0)
                err($sformatf(
                    "Harmonic %0d not silent", k
                ));

        // TEST 7: Retrigger during decay

        $display("TEST 7: Retrigger during decay");

        gate = 1;
        samples(ATTACK_N + 400);

        lvl = g[0];

        gate = 0;
        samples(1);

        gate = 1;
        samples(1);

        if (g[0] < lvl - MAX_STEP)
            err("Level dropped during retrigger");

        samples_to_full(n);

        if (n + 1 >
            ATTACK_N * (32768 - lvl) / 32768 + 3)

            err("Retrigger attack too slow");

        expect_eq("Retrigger stage", stage, 1);

        // TEST 8: Retrigger during release

        $display("TEST 8: Retrigger during release");

        samples(300);

        gate = 0;
        samples(200);

        expect_eq("Stage before retrigger", stage, 3);

        lvl = g[0];

        gate = 1;
        samples(1);

        expect_eq("Stage after retrigger", stage, 1);

        samples_to_full(n);

        samples(500);

        @(negedge clk);
        strike = 1;

        @(negedge clk);
        strike = 0;

        samples(1);

        expect_eq("Strike stage", stage, 1);

        samples_to_full(n);

        expect_eq("Strike full gain", g[0], 32768);

        // TEST 9: Short tap

        $display("TEST 9: Short tap");

        gate = 0;

        while (stage != 0)
            samples(1);

        gate = 1;
        samples(1);

        gate = 0;

        samples_to_full(n);

        expect_eq("Tap reaches full gain", g[0], 32768);

        samples(3);

        expect_eq("Tap release stage", stage, 3);

        while (stage != 0)
            samples(1);

        // TEST 10: Key tracking

        $display("TEST 10: Key tracking");

        note_sel = 60;
        gate = 1;

        samples(ATTACK_N + 5);

        while (g[0] > 8000)
            samples(1);

        samples(2);

        a[0] = g[0];

        samples(100);

        check_ratio(
            "Note 60 decay",
            a[0],
            g[0],
            expected_ratio(
                D2_MS, DAMP(0), 60, 100
            ),
            r1
        );

        r2 = $ln(r1) / $ln(r_note0);

        if (r2 < 4.75 * 0.98 ||
            r2 > 4.75 * 1.02)

            err($sformatf(
                "Key tracking ratio %f, expected 4.75", r2
            ));

        else
            $display(
                "PASS: Key tracking ratio %f", r2
            );

        // TEST 11: Reset

        $display("TEST 11: Reset");

        check_steps = 0;

        rst = 1;
        repeat (3) @(negedge clk);

        rst = 0;
        gate = 0;

        samples(2);

        expect_eq("Reset gain", g[0], 0);
        expect_eq("Reset stage", stage, 0);
        expect_eq("Reset active", active, 0);

        // TEST 13: Deep decay

        $display("TEST 13: Deep decay");

        wait (deep_done == 1);

        begin

            real t_exp;

            t_exp = ATTACK_N
                  + 2000.0 * $ln(4.0)
                  + 10000.0 * $ln(2.0 ** 18);

            if (deep_n < t_exp * 0.97 ||
                deep_n > t_exp * 1.03)

                err($sformatf(
                    "Deep decay %0d samples, expected %0.0f",
                    deep_n, t_exp
                ));

            else
                $display(
                    "PASS: Deep decay %0d samples",
                    deep_n
                );

        end

        // Final results

        $display("==============================");
        $display("Samples simulated: %0d", n_samp);
        $display("Pipeline latency: %0d cycles", latency);
        $display("Total errors: %0d", errors);

        if (errors == 0)
            $display("PIANO_ENVELOPE_TB PASSED");

        else
            $display("PIANO_ENVELOPE_TB FAILED");

        $display("==============================");

        $finish;

    end

    initial begin

        #500ms;

        $display("PIANO_ENVELOPE_TB FAILED: timeout");

        $finish;

    end

endmodule