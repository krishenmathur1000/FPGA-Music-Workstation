// frame_render_tb.sv
// Renders one complete 640x480 frame from display_engine and writes it to a
// PPM image, so the picture can be inspected on a laptop without Vivado or
// the board. It also self-checks the trace position against the buffer.
//
// Stimulus (piano screen): a C major chord, C4 + E4 + G4, computed at the
// real 50 kHz sample rate, with the register timing of synth_voice (new
// value one clock after sample_en). sample_en is accelerated (every
// SAMPLE_DIV clocks), which only changes how fast captures fill.
// Status: octave 4, keys C/E/G held (bits 0, 4, 7), three voices in
// decay/decay/attack with levels 150/130/230, voice 4 idle.
//
// Checks on the dumped frame:
//   - exactly 640 x 480 active pixels between two vsyncs
//   - for every column x, the pixel at y_exp(x) = 240 - (buf[x] >>> 9) is
//     trace-coloured (trace is drawn on top, so it can't be hidden)
//   - no trace-coloured pixel outside the scope area (y 168..311)
//   - the displayed bank holds real data (not the all-zero initial bank)
//   - probe pixels on the piano and level bars have the expected colours
//
// Usage:  vvp sim +out=/path/frame.ppm      (default: frame.ppm)
`timescale 1ns/1ps

module frame_render_tb;

    localparam integer SAMPLE_DIV = 8;
    localparam real    FS         = 50000.0; // real sample rate (Hz)
    localparam real    AMP        = 10000.0; // per note; 3 notes -> < 30000
    localparam logic [11:0] C_TRACE = 12'h3F6;

    logic clk = 0, pix_clk = 0;
    always #5  clk     = ~clk;      // 100 MHz
    always #20 pix_clk = ~pix_clk;  // 25 MHz

    logic rst, pix_rst;

    // ---------------- sample_en + synth model ----------------
    integer div_cnt = 0;
    logic   sample_en;
    always_ff @(posedge clk) div_cnt <= rst ? 0 : (div_cnt == SAMPLE_DIV-1 ? 0 : div_cnt + 1);
    assign sample_en = !rst && (div_cnt == SAMPLE_DIV-1);

    integer n = 0;
    logic signed [15:0] mixed = 0;

    function automatic logic signed [15:0] f(input integer k);
        real x;
        x = AMP * ($sin(2.0 * 3.14159265358979 * 261.6256 * k / FS) +
                   $sin(2.0 * 3.14159265358979 * 329.6276 * k / FS) +
                   $sin(2.0 * 3.14159265358979 * 391.9954 * k / FS));
        return $rtoi(x >= 0 ? x + 0.5 : x - 0.5);
    endfunction

    always_ff @(posedge clk) begin
        if (sample_en) n <= n + 1;
        mixed <= f(n);
    end

    // ---------------- DUT ----------------
    logic [3:0] red, green, blue;
    logic       hsync, vsync, vde;

    display_engine #(.N_SAMPLES(640), .TIMEOUT(2048)) dut (
        .clk(clk), .rst(rst), .sample_en(sample_en), .mixed_sample(mixed),
        .keys_down(25'b0_0000_0000_0000_0000_1001_0001), .octave(3'd4), .sustain(1'b0),
        .voice_note({7'd0, 7'd46, 7'd43, 7'd39}),
        .voice_stage({2'd0, 2'd1, 2'd2, 2'd2}),
        .voice_level({8'd0, 8'd230, 8'd130, 8'd150}),
        .instrument(2'b00), .voice_instr('0),
        .pix_clk(pix_clk), .pix_rst(pix_rst),
        .red(red), .green(green), .blue(blue),
        .hsync(hsync), .vsync(vsync), .vde(vde)
    );

    // ---------------- checking ----------------
    integer errors = 0;
    task automatic err(input string msg);
        errors++;
        if (errors <= 15) $display("ERROR: %s", msg);
    endtask

    function automatic integer y_exp(input integer x, input logic bank);
        logic signed [15:0] s;
        s = dut.u_buffer.mem[{bank, x[9:0]}];
        return 240 - (s >>> 9);
    endfunction

    // Probe pixels: (x, y) -> expected colour
    localparam integer N_PROBE = 10;
    integer      px [0:N_PROBE-1] = '{ 25,  67, 109, 193,  47,  46, 437, 438, 300, 214};
    integer      py [0:N_PROBE-1] = '{470, 470, 470, 470, 380, 470,  71,  71, 119, 380};
    logic [11:0] pc [0:N_PROBE-1] = '{12'h6D9, 12'hEEE, 12'h6D9, 12'h6D9,   // C4 E4 G4 pressed, D4 not
                                      12'h223, 12'h112,                     // C#4 black, gap between keys
                                      12'h4C8, 12'h234,                     // voice 1 bar: last filled px, first empty
                                      12'h112,                              // row 7: no voice row on the 2-voice screen, page colour
                                      12'h223};                             // G#4 black, not pressed
    integer      probe_hits;
    integer      p;

    string  out_path;
    integer fd, x, y, pixels, trace_px, hit_count, nonzero;
    logic   bank, de_prev;
    logic [11:0] rgb;
    logic   hit [0:639];

    initial begin
        if (!$value$plusargs("out=%s", out_path)) out_path = "frame.ppm";

        rst = 1; pix_rst = 1;
        repeat (20) @(posedge clk);
        rst = 0;
        @(posedge pix_clk) pix_rst = 0;

        // Wait until a real capture is on screen (bank 1 = first capture).
        wait (dut.disp_bank == 1'b1);
        // Then wait for the start of the next full frame: vsync pulse ends.
        @(negedge vsync);
        @(posedge vsync);

        bank = dut.disp_bank;
        nonzero = 0;
        for (x = 0; x < 640; x++) begin
            if (dut.u_buffer.mem[{bank, x[9:0]}] != 0) nonzero++;
            hit[x] = 0;
        end
        if (nonzero < 600) err($sformatf("displayed bank looks empty (%0d nonzero)", nonzero));

        fd = $fopen(out_path, "w");
        $fwrite(fd, "P3\n640 480\n15\n");

        x = 0; y = -1; pixels = 0; trace_px = 0; de_prev = 0; probe_hits = 0;
        while (y < 480) begin
            @(posedge pix_clk); #1;
            if (vde && !de_prev) begin y = y + 1; x = 0; end
            if (vde) begin
                rgb = {red, green, blue};
                $fwrite(fd, "%0d %0d %0d\n", red, green, blue);
                pixels++;
                if (rgb == C_TRACE) begin
                    trace_px++;
                    if (y < 168 || y > 311) err($sformatf("trace outside scope at (%0d,%0d)", x, y));
                end
                for (p = 0; p < N_PROBE; p++)
                    if (x == px[p] && y == py[p]) begin
                        probe_hits++;
                        if (rgb != pc[p]) err($sformatf("probe (%0d,%0d): colour %03h, expected %03h",
                                                       x, y, rgb, pc[p]));
                    end
                if (y == y_exp(x, bank)) begin
                    if (rgb == C_TRACE) hit[x] = 1;
                end
                x = x + 1;
                if (x > 640) err("line longer than 640 active pixels");
            end
            if (!vde && de_prev && y == 479) y = 480;   // end of last line
            de_prev = vde;
        end
        $fclose(fd);

        if (dut.disp_bank != bank) err("bank changed during the frame");
        if (pixels != 640*480) err($sformatf("frame has %0d active pixels", pixels));
        if (probe_hits != N_PROBE) err($sformatf("only %0d/%0d probe pixels seen", probe_hits, N_PROBE));
        hit_count = 0;
        for (x = 0; x < 640; x++) if (hit[x]) hit_count++;
        if (hit_count != 640) err($sformatf("trace present at expected row in only %0d/640 columns", hit_count));

        $display("bank=%0d pixels=%0d trace_px=%0d columns_hit=%0d  -> %s",
                 bank, pixels, trace_px, hit_count, out_path);
        if (errors == 0) $display("FRAME_RENDER_TB PASSED");
        else             $display("FRAME_RENDER_TB FAILED with %0d errors", errors);
        $finish;
    end

    initial begin
        #200ms;
        $display("FRAME_RENDER_TB FAILED: timeout");
        $finish;
    end

endmodule
