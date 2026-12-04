`timescale 1ns / 1ps
module piano_oscillator_tb;
    logic clk = 0;
    always #5 clk = ~clk;
    logic rst = 1, sample_en = 0;
    logic [6:0] note_sel = 0;
    logic [31:0] phase_inc;
    logic [95:0] harmonic_gains = '0;
    logic signed [15:0] audio_sample;
    logic sample_valid, busy;
    logic [31:0] reference_phase = 0;
    logic [7:0] ref_address [0:5];
    logic signed [15:0] ref_sine [0:5];
    integer checks = 0;
    localparam logic [95:0] UNITY = {6{16'h8000}};
    localparam logic [95:0] SIXTH_ONLY = {16'h8000, 80'd0};

    note_lut notes (.note_sel(note_sel), .phase_inc(phase_inc));
    piano_oscillator dut (.*);
    // Parallel independent reference, using the existing ROM contents.
    for (genvar h = 0; h < 6; h++) begin : reference_roms
        sine_lut ref_rom (.address(ref_address[h]), .sample(ref_sine[h]));
    end

    function automatic integer coeff(input integer h);
        case (h)
            0: coeff = 15000; 1: coeff = 8000; 2: coeff = 4000;
            3: coeff = 2200;  4: coeff = 1200; 5: coeff = 700;
            default: coeff = 0;
        endcase
    endfunction

    task automatic reset_dut;
        @(negedge clk);
        rst = 1; sample_en = 0;
        repeat (3) @(negedge clk);
        reference_phase = 0;
        rst = 0;
    endtask

    task automatic run_sample(
        input logic [95:0] gains,
        input integer fd,
        input bit change_gains_after_accept
    );
        integer expected, gain, weighted, term_i, h;
        logic [63:0] hi, hp;
        logic signed [15:0] previous;
        @(negedge clk);
        if (busy || sample_valid) begin
            // sample_valid may still be high until the next rising edge.
            if (busy) $fatal(1, "DUT still busy before sample");
        end
        harmonic_gains = gains;
        previous = audio_sample;
        for (h = 0; h < 6; h++) begin
            hp = {32'd0, reference_phase} * (h + 1);
            ref_address[h] = hp[31:24];
        end
        #1;
        expected = 0;
        for (h = 0; h < 6; h++) begin
            hi = {32'd0, phase_inc} * (h + 1);
            gain = int'(gains[h*16 +: 16]);
            if (gain > 32768) gain = 32768;
            if (hi < 64'd1932735283) begin
                weighted = ($signed(ref_sine[h]) * coeff(h)) >>> 15;
                term_i = (weighted * gain) >>> 15;
                expected = expected + term_i;
            end
        end
        if (expected > 32767) expected = 32767;
        if (expected < -32768) expected = -32768;
        sample_en = 1;
        @(posedge clk); #1;
        if (!busy || sample_valid) $fatal(1, "Acceptance handshake failed");
        reference_phase = reference_phase + phase_inc;
        @(negedge clk);
        sample_en = 0;
        if (change_gains_after_accept) harmonic_gains = ~gains;
        for (integer cycle = 1; cycle <= 24; cycle++) begin
            @(posedge clk); #1;
            if (cycle < 24) begin
                if (sample_valid || !busy || audio_sample !== previous)
                    $fatal(1, "Output or handshake changed early at %0d", cycle);
            end else begin
                if (!sample_valid || busy)
                    $fatal(1, "Expected valid at cycle 24");
                if ($signed(audio_sample) !== expected)
                    $fatal(1, "Note %0d, expected %0d, got %0d", note_sel, expected, $signed(audio_sample));
                if (fd != 0) $fdisplay(fd, "%0d", $signed(audio_sample));
                checks++;
            end
        end
        @(posedge clk); #1;
        if (sample_valid) $fatal(1, "sample_valid must be one cycle");
    endtask

    task automatic capture_note(input logic [6:0] note,
                                input string filename, input integer count);
        integer fd;
        note_sel = note;
        reset_dut();
        fd = $fopen(filename, "w");
        if (fd == 0) $fatal(1, "Cannot open %s", filename);
        repeat (count) run_sample(UNITY, fd, 0);
        $fclose(fd);
        $display("PASS: captured note %0d to %s", note, filename);
    endtask

    initial begin
        reset_dut();
        note_sel = 7'd48;
        repeat (64) run_sample('0, 0, 0);
        $display("PASS: zero gains / silence");
        repeat (64) run_sample(UNITY, 0, 1);
        $display("PASS: gain snapshot and 24-cycle latency");
        repeat (64) run_sample({6{16'hffff}}, 0, 0);
        $display("PASS: gain clamping");
        repeat (64) run_sample({16'h1000,16'h2000,16'h3000,
                                16'h4000,16'h5000,16'h6000}, 0, 0);
        $display("PASS: independent harmonic gains");
        repeat (64) run_sample(SIXTH_ONLY, 0, 0);
        note_sel = 7'd87;
        reset_dut();
        repeat (64) begin
            run_sample(SIXTH_ONLY, 0, 0);
            if (audio_sample !== 16'sd0) $fatal(1, "Aliased sixth harmonic");
        end
        $display("PASS: C8 sixth harmonic suppressed");
        for (integer n = 0; n < 88; n++) begin
            note_sel = n[6:0];
            reset_dut();
            repeat (32) run_sample(UNITY, 0, 0);
        end
        $display("PASS: all 88 notes");
        capture_note(7'd0,  "piano_A0.txt", 8192);
        capture_note(7'd48, "piano_A4.txt", 4096);
        capture_note(7'd87, "piano_C8.txt", 4096);
        $display("ALL PIANO OSCILLATOR TESTS PASSED (%0d samples)", checks);
        $finish;
    end
    initial begin
        #20000000;
        $fatal(1, "Testbench watchdog expired");
    end
endmodule
