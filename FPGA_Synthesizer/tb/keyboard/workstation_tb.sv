// workstation_tb.sv
// End-to-end simulation of urbana_workstation_top: keyboard reports (as
// MicroBlaze would write them) -> key_mapper -> voice_allocator -> Krishen's
// real synth_top (piano, guitar, drums, DPW synth) -> PWM, and the screen.
// Simulation stand-ins: mb_block_sim, clk_wiz_0_sim, hdmi_tx_0_sim,
// font_rom_sim.
//
// Sped up: CYCLES_PER_SAMPLE = SPS (the synth works in samples, so pitch in
// samples is unchanged), 4-clock debounce, 50-clock key stability, 64-sample
// level window.
//
// Checks
//   always   every voice / mixed sample is final before the display takes it
//            (settled_en + 2 clocks); the worst latency per instrument is
//            reported
//   1 idle         gates low, outputs silent
//   2 piano A      C4: gate, note 39, tuning word = 261.63 Hz (computed
//                  here), audible output
//   3 chord A+D    second voice E4; frame rendered: A and D keys lit, F not,
//                  title / voice text values in the pixel domain
//   4 release      gates drop, stage RELEASE, output fading
//   5 guitar       '2' then A: guitar voice audible
//   6 drums        '3': A = kick, S = snare, audible, octave shown as 4
//   7 synth pitch  '4', K = C5: sawtooth period from the output = 523.25 Hz
//                  (+/-1 %)
//   8 octave       X then A = C5 (51)
//   9 manual       SW15: switches drive the synth (SW0-6 = 48 -> A4, SW9),
//                  keyboard ignored
//
// Usage: vvp sim +out=/path/frame.ppm
`timescale 1ns/1ps

module workstation_tb;

    localparam integer SPS    = 400;              // clocks per sample (sim)
    localparam integer MARGIN = 8;                // SETTLE_MARGIN
    localparam real    FS     = 50_000.0;         // nominal rate (note_lut)

    logic clk = 0;
    always #5 clk = ~clk;

    logic        reset = 1;
    logic [15:0] sw_i = '0;
    logic        audio_l, audio_r;
    logic        tclk_p, tclk_n;
    logic [2:0]  td_p, td_n;
    logic [7:0]  segA, segB;
    logic [3:0]  gridA, gridB;
    logic        usb_rst, mosi, sclk, ss, txd;

    urbana_workstation_top #(
        .CYCLES_PER_SAMPLE(SPS), .DEBOUNCE_CYCLES(4),
        .KEY_STABLE_CYCLES(50), .METER_WINDOW(64), .SETTLE_MARGIN(MARGIN)
    ) dut (
        .clk(clk), .reset(reset), .sw_i(sw_i),
        .gpio_usb_int_tri_i(1'b0), .gpio_usb_rst_tri_o(usb_rst),
        .usb_spi_miso(1'b0), .usb_spi_mosi(mosi), .usb_spi_sclk(sclk), .usb_spi_ss(ss),
        .uart_rtl_0_rxd(1'b1), .uart_rtl_0_txd(txd),
        .audio_l(audio_l), .audio_r(audio_r),
        .hdmi_tmds_clk_p(tclk_p), .hdmi_tmds_clk_n(tclk_n),
        .hdmi_tmds_data_p(td_p), .hdmi_tmds_data_n(td_n),
        .hex_segA(segA), .hex_gridA(gridA), .hex_segB(segB), .hex_gridB(gridB)
    );

    integer errors = 0;
    task automatic err(input string msg);
        errors++;
        if (errors <= 25) $display("ERROR @%0t: %s", $time, msg);
    endtask
    task automatic expect_eq(input string what, input integer got, input integer exp);
        if (got !== exp) err($sformatf("%s = %0d, expected %0d", what, got, exp));
        else             $display("  ok  %-40s = %0d", what, got);
    endtask

    // ---------------- keyboard (what lw_usb_main.c writes) ----------------
    function automatic logic [7:0] hid(input byte c);
        if (c >= "A" && c <= "Z") return 8'h04 + (c - "A");
        if (c >= "1" && c <= "9") return 8'h1E + (c - "1");
        if (c == ";") return 8'h33;
        if (c == " ") return 8'h2C;
        return 8'h00;
    endfunction

    task automatic keys(input string s);
        logic [47:0] r;
        r = '0;
        for (int i = 0; i < s.len() && i < 6; i++) r[i*8 +: 8] = hid(s[i]);
        @(negedge clk);
        dut.mb_block_i.kc0 = r[31:0];
        dut.mb_block_i.kc1 = {16'd0, r[47:32]};
    endtask

    task automatic samples(input integer n);
        repeat (n) begin
            @(posedge clk);
            while (!dut.sample_en) @(posedge clk);
        end
        @(negedge clk);
    endtask

    // ---------------- latency monitor ----------------
    integer since = 0;
    integer worst [0:3];                  // per instrument (voice-1 and voice-2 samples)
    logic signed [15:0] v1_q, v2_q, mix_q;
    initial for (int i = 0; i < 4; i++) worst[i] = 0;

    always @(posedge clk) begin
        if (dut.sample_en) since <= 0; else since <= since + 1;
        if (!reset) begin
            if (dut.voice1_sample !== v1_q && since > worst[dut.vinstr[0]]) worst[dut.vinstr[0]] = since;
            if (dut.voice2_sample !== v2_q && since > worst[dut.vinstr[1]]) worst[dut.vinstr[1]] = since;
            if ((dut.voice1_sample !== v1_q || dut.voice2_sample !== v2_q || dut.mixed_sample !== mix_q)
                && since >= SPS - MARGIN + 1)
                err($sformatf("audio changed %0d clocks after sample_en, after the display took it", since));
        end
        v1_q <= dut.voice1_sample; v2_q <= dut.voice2_sample; mix_q <= dut.mixed_sample;
    end

    // ---------------- audio measurements (one value per sample) ----------------
    task automatic peak_over(input integer n, input integer which, output integer pk);
        integer x;
        pk = 0;
        repeat (n) begin
            samples(1);
            x = (which == 0) ? dut.voice1_sample : (which == 1) ? dut.voice2_sample : dut.mixed_sample;
            if (x < 0) x = -x;
            if (x > pk) pk = x;
        end
    endtask

    // upward zero crossings of voice v over n samples -> frequency (nominal 50 kHz)
    task automatic freq_of_voice(input integer v, input integer n, output real hz);
        integer first, last, count, idx;
        logic signed [15:0] prev, cur;
        first = -1; last = -1; count = 0; idx = 0; prev = 0;
        repeat (n) begin
            samples(1);
            cur = (v == 0) ? dut.voice1_sample : dut.voice2_sample;
            if (prev < 0 && cur >= 0) begin
                if (first < 0) first = idx; else count++;
                last = idx;
            end
            prev = cur; idx++;
        end
        hz = (count > 0) ? FS * count / (last - first) : 0.0;
    endtask

    function automatic integer phase_inc_for(input real hz);
        return $rtoi(hz / FS * 4294967296.0 + 0.5);
    endfunction

    // note_lut rounds its own way: allow 1e-5 relative (0.0002 cents)
    task automatic expect_tuning(input string what, input integer got, input real hz);
        integer e; e = phase_inc_for(hz);
        if (got < e - e / 100000 || got > e + e / 100000) err($sformatf("%s: phase_inc %0d, expected %0d (%0.2f Hz)", what, got, e, hz));
        else $display("  ok  %-40s = %0d (%0.2f Hz)", what, got, hz);
    endtask

    // ---------------- frame capture from the hdmi_tx_0 inputs ----------------
    wire       pclk = dut.u_display.clk_pix;
    wire [3:0] r    = dut.u_display.u_hdmi_tx.red;
    wire [3:0] g    = dut.u_display.u_hdmi_tx.green;
    wire [3:0] b    = dut.u_display.u_hdmi_tx.blue;
    wire       vs   = dut.u_display.u_hdmi_tx.vsync;
    wire       de   = dut.u_display.u_hdmi_tx.vde;

    localparam integer N_PROBE = 4;
    integer      px [0:N_PROBE-1];
    integer      py [0:N_PROBE-1];
    logic [11:0] pc [0:N_PROBE-1];
    integer      probe_hits;
    string       out_path;

    task automatic capture_frame();
        integer fd, x, y, pixels;
        logic   de_prev;
        logic [11:0] rgb;
        fd = $fopen(out_path, "w");
        $fwrite(fd, "P3\n640 480\n15\n");
        @(negedge vs); @(posedge vs);
        x = 0; y = -1; pixels = 0; de_prev = 0; probe_hits = 0;
        while (y < 480) begin
            @(posedge pclk); #1;
            if (de && !de_prev) begin y = y + 1; x = 0; end
            if (de) begin
                rgb = {r, g, b};
                $fwrite(fd, "%0d %0d %0d\n", r, g, b);
                pixels++;
                for (int k = 0; k < N_PROBE; k++)
                    if (x == px[k] && y == py[k]) begin
                        probe_hits++;
                        if (rgb != pc[k]) err($sformatf("pixel (%0d,%0d) = %03h, expected %03h", x, y, rgb, pc[k]));
                    end
                x = x + 1;
            end
            if (!de && de_prev && y == 479) y = 480;
            de_prev = de;
        end
        $fclose(fd);
        expect_eq("active pixels in frame", pixels, 640 * 480);
        expect_eq("probe pixels seen", probe_hits, N_PROBE);
    endtask

    // ---------------- stimulus ----------------
    integer pk, pk2;
    real    hz;

    initial begin
        if (!$value$plusargs("out=%s", out_path)) out_path = "workstation.ppm";
        repeat (20) @(posedge clk);
        reset = 0;
        samples(20);

        $display("1. idle");
        expect_eq("gates", dut.gate, 0);
        peak_over(50, 2, pk);
        expect_eq("mixed output peak", pk, 0);

        $display("2. piano, A = C4");
        keys("A"); samples(10);
        expect_eq("voice 1 gate", dut.gate[0], 1);
        expect_eq("voice 1 note", dut.note[0], 39);
        expect_eq("voice 1 instrument", dut.vinstr[0], 0);
        expect_tuning("voice 1 tuning word", dut.phase_inc1, 261.6256);
        peak_over(300, 0, pk);
        if (pk < 500) err($sformatf("piano voice too quiet (peak %0d)", pk));
        else $display("  ok  piano voice 1 audible, peak %0d", pk);

        $display("3. chord A + D, render a frame");
        keys("AD"); samples(10);
        expect_eq("voice 2 note (E4)", dut.note[1], 43);
        expect_tuning("voice 2 tuning word", dut.phase_inc2, 329.6276);
        peak_over(300, 1, pk);
        if (pk < 500) err($sformatf("voice 2 too quiet (peak %0d)", pk));
        else $display("  ok  piano voice 2 audible, peak %0d", pk);
        wait (dut.u_display.u_engine.drawY == 10'd481);
        expect_eq("screen: instrument", dut.u_display.u_engine.instr_p, 0);
        expect_eq("screen: voice 1 note", dut.u_display.u_engine.note_p[0], 39);
        expect_eq("screen: voice 2 note", dut.u_display.u_engine.note_p[1], 43);
        expect_eq("screen: keys", dut.u_display.u_engine.keys_p, 25'h11);
        px[0] = 25;  py[0] = 470; pc[0] = 12'h6D9;   // C4 (A key) pressed
        px[1] = 109; py[1] = 470; pc[1] = 12'h6D9;   // E4 (D key) pressed
        px[2] = 151; py[2] = 470; pc[2] = 12'hEEE;   // F4 not pressed
        px[3] = 46;  py[3] = 380; pc[3] = 12'h223;   // C#4 black, not pressed
        capture_frame();
        $display("  frame written to %s", out_path);

        $display("4. release");
        keys(""); samples(70);
        expect_eq("gates after release", dut.gate, 0);
        expect_eq("voice 1 stage (release)", dut.stage[0], 3);
        peak_over(200, 2, pk);
        samples(3000);
        peak_over(200, 2, pk2);
        if (!(pk2 < pk / 4)) err($sformatf("release not fading (peak %0d -> %0d over 3000 samples)", pk, pk2));
        else $display("  ok  release fading: peak %0d -> %0d over 60 ms", pk, pk2);
        samples(2000);

        $display("5. guitar");
        keys("2"); samples(5); keys(""); samples(5);
        expect_eq("instrument selected", dut.kb_instr, 1);
        keys("A"); samples(10);
        expect_eq("voice instrument", dut.vinstr[0], 1);
        peak_over(400, 0, pk);
        if (pk < 500) err($sformatf("guitar too quiet (peak %0d)", pk));
        else $display("  ok  guitar audible, peak %0d", pk);
        keys(""); samples(2000);

        $display("6. drums");
        keys("X"); samples(5); keys(""); samples(5);             // octave 5: drums ignore it
        keys("3"); samples(5); keys(""); samples(5);
        keys("A"); samples(10);
        expect_eq("kick note (C4)", dut.note[dut.gate[0] ? 0 : 1], 39);
        expect_eq("drum instrument", dut.vinstr[dut.gate[0] ? 0 : 1], 2);
        expect_eq("display octave in drum mode", dut.disp_octave, 4);
        peak_over(400, 2, pk);
        keys(""); samples(20);
        keys("S"); samples(10);
        expect_eq("snare note (D4)", dut.note[dut.gate[0] ? 0 : 1], 41);
        peak_over(400, 2, pk2);
        if (pk < 500 || pk2 < 500) err($sformatf("drums too quiet (kick %0d, snare %0d)", pk, pk2));
        else $display("  ok  kick peak %0d, snare peak %0d", pk, pk2);
        keys(""); samples(3000);
        keys("Z"); samples(5); keys(""); samples(5);             // back to octave 4

        $display("7. synth pitch, K = C5");
        keys("4"); samples(5); keys(""); samples(3000);
        keys("K"); samples(10);
        expect_eq("K on one voice, note C5", dut.gate[0] ? dut.note[0] : dut.note[1], 51);
        samples(300);
        freq_of_voice(dut.gate[0] ? 0 : 1, 3000, hz);
        if (hz < 523.25 * 0.99 || hz > 523.25 * 1.01) err($sformatf("synth C5 measured %0.2f Hz", hz));
        else $display("  ok  synth C5 measured from output: %0.2f Hz (523.25)", hz);
        keys(""); samples(3000);

        $display("8. octave up");
        keys("1"); samples(5); keys(""); samples(5);
        keys("X"); samples(5); keys(""); samples(5);
        keys("A"); samples(10);
        expect_eq("A in octave 5 = C5", dut.note[0] == 51 || dut.note[1] == 51, 1);
        keys(""); samples(3000);

        $display("9. manual fallback (SW15)");
        sw_i = 16'd48 | (16'd1 << 9) | (16'd1 << 15);
        samples(10);
        expect_eq("voice 1 gate from SW9", dut.gate[0], 1);
        expect_eq("voice 1 note from switches (A4)", dut.note[0], 48);
        expect_tuning("voice 1 tuning word", dut.phase_inc1, 440.0);
        keys("D"); samples(20);
        expect_eq("keyboard ignored: voice 2 gate", dut.gate[1], 0);
        peak_over(300, 0, pk);
        if (pk < 500) err($sformatf("manual voice too quiet (peak %0d)", pk));
        else $display("  ok  manual voice audible, peak %0d", pk);

        $display("worst latency after sample_en (clocks): piano %0d, guitar %0d, drums %0d, synth %0d; display takes samples at %0d",
                 worst[0], worst[1], worst[2], worst[3], SPS - MARGIN + 1);
        if (errors == 0) $display("WORKSTATION_TB PASSED");
        else             $display("WORKSTATION_TB FAILED with %0d errors", errors);
        $finish;
    end

    initial begin
        #2s;
        $display("WORKSTATION_TB FAILED: timeout");
        $finish;
    end

endmodule
