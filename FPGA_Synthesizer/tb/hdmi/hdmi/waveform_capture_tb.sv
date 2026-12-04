// waveform_capture_tb.sv
// Self-checking testbench for waveform_capture + waveform_buffer + sync_2ff.
//
// Two unrelated clocks: clk = 100 MHz (system), pix_clk ~ 25.2 MHz (pixel).
// The "synth" model reproduces Krishen's sample timing: a phase register
// updates on sample_en, then a product register updates one clock later.
// The "reader" model behaves like the pixel side: at each fake vblank it
// adopts the synchronized ready_bank, then reads the whole bank back
// through the BRAM's 1-cycle-latency port and compares.
//
// Checks:
//   1. Every write lands in the bank the reader is NOT displaying.
//   2. Every written sample is the fresh one (no stale product register).
//   3. A capture is exactly N contiguous samples, index 0..N-1, no skips.
//   4. Sine mode: index 0 is a rising zero crossing (prev < 0, cur >= 0).
//   5. DC mode (no crossings): captures still complete via the timeout.
//   6. Pixel-side readback equals what was written, for every bank shown.
`timescale 1ns/1ps

module waveform_capture_tb;

    localparam integer N          = 640;
    localparam integer TIMEOUT    = 100;
    localparam integer SAMPLE_DIV = 8;     // accelerated sample rate
    localparam integer FRAME_PIX  = 1500;  // accelerated "frame" length
    localparam real    PERIOD     = 37.3;  // samples per sine cycle

    // ---------------- clocks ----------------
    logic clk = 0, pix_clk = 0;
    always #5      clk     = ~clk;      // 100 MHz
    always #19.853 pix_clk = ~pix_clk;  // ~25.19 MHz, unrelated phase

    logic rst;

    // ---------------- sample_en ----------------
    integer div_cnt = 0;
    logic   sample_en;
    always_ff @(posedge clk) div_cnt <= rst ? 0 : (div_cnt == SAMPLE_DIV-1 ? 0 : div_cnt + 1);
    assign sample_en = !rst && (div_cnt == SAMPLE_DIV-1);

    // ---------------- synth model ----------------
    logic dc_mode = 0;
    integer n = 0;         // "phase" index, updates on sample_en
    integer out_n = -1;    // index currently held in the product register
    logic signed [15:0] out_val = 0;

    function automatic logic signed [15:0] f(input integer k);
        real x;
        if (dc_mode) return 16'sd1234;
        x = 20000.0 * $sin(2.0 * 3.14159265358979 * k / PERIOD);
        return $rtoi(x >= 0 ? x + 0.5 : x - 0.5);
    endfunction

    always_ff @(posedge clk) begin
        if (sample_en) n <= n + 1;   // phase register
        out_val <= f(n);             // registered product (one clock behind)
        out_n   <= n;
    end

    // ---------------- DUT ----------------
    logic        wr_en;
    logic [10:0] wr_addr;
    logic [15:0] wr_data;
    logic        ready_bank, capturing;
    logic        disp_bank = 0;      // pixel-domain register

    waveform_capture #(.N_SAMPLES(N), .TIMEOUT(TIMEOUT)) dut (
        .clk(clk), .rst(rst), .sample_en(sample_en), .sample_in(out_val),
        .disp_bank_async(disp_bank),
        .wr_en(wr_en), .wr_addr(wr_addr), .wr_data(wr_data),
        .ready_bank(ready_bank), .capturing(capturing)
    );

    logic [10:0] rd_addr = 0;
    logic [15:0] rd_data;

    waveform_buffer buf_inst (
        .wr_clk(clk), .wr_en(wr_en), .wr_addr(wr_addr), .wr_data(wr_data),
        .rd_clk(pix_clk), .rd_addr(rd_addr), .rd_data(rd_data)
    );

    // ---------------- scoreboard ----------------
    integer errors = 0;
    task automatic err(input string msg);
        errors++;
        if (errors <= 15) $display("ERROR t=%0t: %s", $time, msg);
    endtask

    logic signed [15:0] expmem [0:1][0:N-1];
    integer i;
    initial for (i = 0; i < N; i++) begin expmem[0][i] = 0; expmem[1][i] = 0; end

    integer completions = 0, dc_completions = 0, readbacks = 0;
    integer cur_count = 0, last_n = 0;
    integer arm_samples = 0;
    logic   ready_d = 0;

    // Monitor on negedge clk: combinational outputs are settled and show what
    // will be written at the next posedge.
    always @(negedge clk) if (!rst) begin
        if (dut.state == dut.ARM && dut.sample_valid) arm_samples++;

        if (wr_en) begin
            if (wr_addr[10] == disp_bank) err("wrote into the displayed bank");
            if (out_n != n) err($sformatf("stale sample: out_n=%0d n=%0d", out_n, n));

            if (wr_addr[9:0] == 0) begin
                if (cur_count != 0) err("new capture started before previous finished");
                if (!dc_mode && !(f(out_n - 1) < 0 && f(out_n) >= 0))
                    err($sformatf("index 0 is not a rising zero crossing (n=%0d)", out_n));
                if (dc_mode && dc_completions >= 1 && arm_samples < TIMEOUT)
                    err($sformatf("DC capture started after %0d samples (< TIMEOUT)", arm_samples));
            end
            else begin
                if (wr_addr[9:0] != cur_count) err("non-contiguous index");
                if (out_n != last_n + 1) err("skipped or repeated sample");
            end

            expmem[wr_addr[10]][wr_addr[9:0]] = wr_data;
            last_n    = out_n;
            cur_count = cur_count + 1;
            arm_samples = 0;
        end

        // capture completion = ready_bank changed
        ready_d <= ready_bank;
        if (ready_bank != ready_d) begin
            if (cur_count != N) err($sformatf("capture had %0d samples, expected %0d", cur_count, N));
            cur_count = 0;
            completions++;
            if (dc_mode) dc_completions++;
        end
    end

    // ---------------- reader model (pixel domain) ----------------
    logic   ready_sync;
    sync_2ff u_sync_ready (.clk(pix_clk), .d_async(ready_bank), .q(ready_sync));

    integer pix_cnt = 0;
    always @(posedge pix_clk) begin
        if (rst) begin pix_cnt <= 0; disp_bank <= 0; end
        else begin
            pix_cnt <= (pix_cnt == FRAME_PIX-1) ? 0 : pix_cnt + 1;
            if (pix_cnt == FRAME_PIX-1) disp_bank <= ready_sync;   // "vblank"
        end
    end

    // Read the displayed bank back after every switch. Data has 1-cycle latency.
    logic disp_prev = 0;
    integer k;
    initial begin
        @(negedge rst);
        forever begin
            @(posedge pix_clk);
            if (disp_bank != disp_prev) begin
                disp_prev = disp_bank;
                // Address is applied between edges; the RAM registers it on
                // the next edge, and data is checked just after that edge
                // (= 1-cycle read latency).
                for (k = 0; k < N; k++) begin
                    rd_addr <= {disp_bank, k[9:0]};
                    @(posedge pix_clk); #1;
                    if (rd_data !== expmem[disp_bank][k])
                        err($sformatf("readback bank %0d idx %0d: got %0d exp %0d",
                                      disp_bank, k, $signed(rd_data), expmem[disp_bank][k]));
                end
                readbacks++;
            end
        end
    end

    // ---------------- test sequence ----------------
    initial begin
        rst = 1;
        repeat (10) @(posedge clk);
        rst = 0;

        wait (completions >= 6);
        $display("sine phase: %0d captures, %0d readbacks", completions, readbacks);

        @(negedge clk) dc_mode = 1;
        wait (dc_completions >= 3);
        $display("DC phase: %0d captures (timeout path)", dc_completions);

        // let the last bank be displayed and read back
        repeat (4*FRAME_PIX) @(posedge pix_clk);

        if (readbacks < 8) err($sformatf("only %0d readbacks", readbacks));

        $display("completions=%0d readbacks=%0d", completions, readbacks);
        if (errors == 0) $display("WAVEFORM_CAPTURE_TB PASSED");
        else             $display("WAVEFORM_CAPTURE_TB FAILED with %0d errors", errors);
        $finish;
    end

    initial begin
        #50ms;
        $display("WAVEFORM_CAPTURE_TB FAILED: timeout (completions=%0d)", completions);
        $finish;
    end

endmodule
