
`timescale 1ns/1ps

module bringup_top_tb;

    logic clk = 0;
    always #5 clk = ~clk;

    logic        reset = 1;
    logic [15:0] sw_i  = '0;
    logic        audio_l, audio_r;
    logic        tmds_clk_p, tmds_clk_n;
    logic [2:0]  tmds_p, tmds_n;

    // ==========================================
    // DUT
    // ==========================================

    urbana_hdmi_bringup_top #(
        .CYCLES_PER_SAMPLE(100),
        .DEBOUNCE_CYCLES(4),
        .WINDOW(64)
    ) dut (
        .clk(clk),
        .reset(reset),
        .sw_i(sw_i),
        .audio_l(audio_l),
        .audio_r(audio_r),
        .hdmi_tmds_clk_p(tmds_clk_p),
        .hdmi_tmds_clk_n(tmds_clk_n),
        .hdmi_tmds_data_p(tmds_p),
        .hdmi_tmds_data_n(tmds_n)
    );

    // ==========================================
    // ERROR HANDLING
    // ==========================================

    integer errors = 0;

    task automatic err(input string msg);
        errors++;
        if (errors <= 15)
            $display("ERROR: %s", msg);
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
            $display("  ok  %-28s = %0d", what, got);
    endtask

    // ==========================================
    // DSP PIPELINE VERIFICATION
    // ==========================================

    integer sample_age = -1;
    integer checked_samples = 0;

    always @(posedge clk) begin
        if (dut.rst) begin
            sample_age = -1;
            checked_samples = 0;
        end else begin

            if (dut.sample_en)
                sample_age = 0;
            else if (sample_age >= 0)
                sample_age = sample_age + 1;

            if (dut.synth.voice1_inst.sample_valid
                !== (sample_age == 25))
                err($sformatf(
                    "DDS voice 1 valid mismatch at age %0d",
                    sample_age
                ));

            if (dut.synth.voice2_inst.sample_valid
                !== (sample_age == 25))
                err($sformatf(
                    "DDS voice 2 valid mismatch at age %0d",
                    sample_age
                ));

            if (dut.display_sample_en
                !== (sample_age == 24))
                err($sformatf(
                    "Display strobe mismatch at age %0d",
                    sample_age
                ));

            if (dut.status_sample_en
                !== (sample_age == 26))
                err($sformatf(
                    "Status strobe mismatch at age %0d",
                    sample_age
                ));

            if (dut.status_sample_en) begin
                checked_samples++;

                if ($isunknown(dut.audio_sample))
                    err("Mixed audio sample contains X/Z");
            end
        end
    end

    // ==========================================
    // HDMI FRAME CAPTURE
    // ==========================================

    wire       pclk = dut.u_display.clk_pix;
    wire [3:0] r    = dut.u_display.u_hdmi_tx.red;
    wire [3:0] g    = dut.u_display.u_hdmi_tx.green;
    wire [3:0] b    = dut.u_display.u_hdmi_tx.blue;
    wire       vs   = dut.u_display.u_hdmi_tx.vsync;
    wire       de   = dut.u_display.u_hdmi_tx.vde;

    localparam integer N_PROBE = 6;

    integer      px [0:N_PROBE-1];
    integer      py [0:N_PROBE-1];
    logic [11:0] pc [0:N_PROBE-1];
    integer      probe_hits;

    string out_path;

    task automatic capture_frame();

        integer fd, x, y, pixels, k;
        logic de_prev;
        logic [11:0] rgb;

        fd = $fopen(out_path, "w");

        if (fd == 0)
            $fatal(1, "Cannot open frame output: %s",
                   out_path);

        $fwrite(fd, "P3\n640 480\n15\n");

        @(negedge vs);
        @(posedge vs);

        x = 0;
        y = -1;
        pixels = 0;
        de_prev = 0;
        probe_hits = 0;

        while (y < 480) begin

            @(posedge pclk);
            #1;

            if (de && !de_prev) begin
                y = y + 1;
                x = 0;
            end

            if (de) begin

                rgb = {r, g, b};

                $fwrite(fd, "%0d %0d %0d\n", r, g, b);

                pixels++;

                for (k = 0; k < N_PROBE; k++)
                    if (x == px[k] && y == py[k]) begin

                        probe_hits++;

                        if (rgb != pc[k])
                            err($sformatf(
                                "probe (%0d,%0d): %03h, expected %03h",
                                x, y, rgb, pc[k]
                            ));
                    end

                x = x + 1;
            end

            if (!de && de_prev && y == 479)
                y = 480;

            de_prev = de;
        end

        $fclose(fd);

        expect_eq(
            "active pixels in frame",
            pixels,
            640 * 480
        );

        expect_eq(
            "probe pixels seen",
            probe_hits,
            N_PROBE
        );

    endtask

    // ==========================================
    // TEST STIMULUS
    // ==========================================

    integer lvl_a, lvl_b;

    initial begin

        if (!$value$plusargs("out=%s", out_path))
            out_path = "bringup.ppm";

        repeat (20) @(posedge clk);

        @(negedge clk);

        reset = 0;

        // ======================================
        // TEST 1: A4, SINGLE VOICE
        // ======================================

        $display("step 1: A4, voice 1 on");

        sw_i = 16'd48 |
               (16'd1 << 9) |
               (16'd1 << 11);

        #250us;

        lvl_a = dut.level1;

        expect_eq(
            "voice1 stage during attack",
            dut.stage1,
            1
        );

        #100us;

        lvl_b = dut.level1;

        if (!(lvl_b > lvl_a))
            err($sformatf(
                "level not rising in attack (%0d -> %0d)",
                lvl_a, lvl_b
            ));
        else
            $display(
                "  ok  level rising in attack %0d -> %0d",
                lvl_a, lvl_b
            );

        #7000us;

        expect_eq(
            "voice1 stage at sustain",
            dut.stage1,
            2
        );

        if (dut.level1 < 125 || dut.level1 > 128)
            err($sformatf(
                "sustain level %0d, expected ~127",
                dut.level1
            ));
        else
            $display(
                "  ok  sustain level = %0d",
                dut.level1
            );

        expect_eq(
            "voice2 stage (gate off)",
            dut.stage2,
            0
        );

        // HDMI clock verification

        expect_eq(
            "clock wizard locked",
            dut.u_display.locked,
            1
        );

        expect_eq(
            "pixel reset released",
            dut.u_display.pix_rst,
            0
        );

        expect_eq(
            "keys_down",
            dut.keys_down,
            1 << 9
        );

        // Verify clock-domain crossing

        wait (dut.u_display.u_engine.drawY == 10'd481);

        expect_eq(
            "pixel-domain keys",
            dut.u_display.u_engine.keys_p,
            1 << 9
        );

        expect_eq(
            "pixel-domain note v1",
            dut.u_display.u_engine.note_p[0],
            48
        );

        expect_eq(
            "pixel-domain note v2",
            dut.u_display.u_engine.note_p[1],
            60
        );

        expect_eq(
            "pixel-domain sustain",
            dut.u_display.u_engine.sustain_p,
            1
        );

        // ======================================
        // TEST 2: A4 + A5, DUAL VOICE
        // ======================================

        $display("step 2: voice 2 on, render frame");

        sw_i[10] = 1'b1;

        #8000us;

        expect_eq(
            "keys_down",
            dut.keys_down,
            (1 << 9) | (1 << 21)
        );

        // A4 pressed
        px[0] = 235;
        py[0] = 470;
        pc[0] = 12'h6D9;

        // A5 pressed
        px[1] = 529;
        py[1] = 470;
        pc[1] = 12'h6D9;

        // B4 not pressed
        px[2] = 277;
        py[2] = 470;
        pc[2] = 12'hEEE;

        // C#5 not pressed
        px[3] = 340;
        py[3] = 380;
        pc[3] = 12'h223;

        // Amplitude bar filled
        px[4] = 288 + 110;
        py[4] = 71;
        pc[4] = 12'h4C8;

        // Amplitude bar empty
        px[5] = 288 + 140;
        py[5] = 71;
        pc[5] = 12'h234;

        capture_frame();

        $display("  frame written to %s", out_path);

        // ======================================
        // TEST 3: RELEASE BOTH VOICES
        // ======================================

        $display("step 3: gates off");

        sw_i[10:9] = 2'b00;

        #300us;

        expect_eq(
            "voice1 stage in release",
            dut.stage1,
            3
        );

        expect_eq(
            "keys_down in release",
            dut.keys_down,
            0
        );

        #2000us;

        expect_eq(
            "voice1 stage after release",
            dut.stage1,
            0
        );

        expect_eq(
            "voice1 level after release",
            dut.level1,
            0
        );

        expect_eq(
            "voice2 stage after release",
            dut.stage2,
            0
        );

        // ======================================
        // FINAL RESULTS
        // ======================================

        if (checked_samples == 0)
            err("No valid mixed audio samples checked");

        $display(
            "Checked %0d mixed audio samples",
            checked_samples
        );

        if (errors == 0)
            $display("BRINGUP_TOP_TB PASSED");
        else
            $fatal(
                1,
                "BRINGUP_TOP_TB FAILED with %0d errors",
                errors
            );

        $finish;

    end

    // ==========================================
    // SIMULATION TIMEOUT
    // ==========================================

    initial begin
        #200ms;
        $fatal(1, "BRINGUP_TOP_TB FAILED: timeout");
    end

endmodule
