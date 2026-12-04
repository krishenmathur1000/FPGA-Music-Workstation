// waveform_capture.sv  (system / 100 MHz domain)
//
// Captures N_SAMPLES consecutive audio samples into one bank of the two-bank
// waveform_buffer, starting at a rising zero crossing so a periodic waveform
// appears stationary on screen (an oscilloscope "trigger").
//
// ---------------------------------------------------------------------------
// Sample timing (from the synth RTL):
//   edge k   : sample_en seen -> phase / ADSR gain registers update
//   edge k+1 : synth_voice product register updates -> new sample visible
// So a new sample can be read from the cycle after edge k+1. We delay
// sample_en by CAPTURE_DELAY (>= 2) clocks and write on that delayed strobe.
//
// ---------------------------------------------------------------------------
// Two-bank (ping-pong) protocol, which guarantees no tearing and no
// read/write collisions:
//   ready_bank (output, level) : bank holding the newest COMPLETE capture.
//   disp_bank_async (input)    : bank the pixel domain is displaying. The
//                                pixel side only ever switches it to
//                                (synchronized) ready_bank during vblank.
//   1. IDLE    : wait until the reader shows the newest capture
//                (disp == ready_bank), then target = ~ready_bank.
//   2. ARM     : wait for a rising zero crossing (prev < 0, cur >= 0), or
//                TIMEOUT samples without one (silence or DC still refreshes).
//   3. CAPTURE : write N_SAMPLES into target, then ready_bank <= target.
// While writing target, ready_bank == ~target, so the reader can only be
// showing ~target. The writer never touches the displayed bank.
//
// Write address = {bank, index}. Index runs 0 .. N_SAMPLES-1.
module waveform_capture #(
    parameter integer N_SAMPLES     = 640,
    parameter integer TIMEOUT       = 2048,  // samples to wait for a trigger
    parameter integer IDX_W         = 10,    // 2**IDX_W >= N_SAMPLES
    parameter integer CAPTURE_DELAY = 2      // clocks after sample_en (>= 2)
)(
    input  logic                 clk,
    input  logic                 rst,              // active-high, synchronous
    input  logic                 sample_en,
    input  logic signed [15:0]   sample_in,

    input  logic                 disp_bank_async,  // from pixel domain

    output logic                 wr_en,
    output logic [IDX_W:0]       wr_addr,          // {bank, index}
    output logic [15:0]          wr_data,

    output logic                 ready_bank,       // to pixel domain (level)
    output logic                 capturing         // status / debug
);

    // ---------------- sample-valid strobe ----------------
    logic [CAPTURE_DELAY-1:0] en_pipe;
    logic                     sample_valid;

    always_ff @(posedge clk) begin
        if (rst) en_pipe <= '0;
        else     en_pipe <= {en_pipe[CAPTURE_DELAY-2:0], sample_en};
    end
    assign sample_valid = en_pipe[CAPTURE_DELAY-1];

    // ---------------- reader's bank, synchronized ----------------
    logic disp_bank;
    sync_2ff u_sync_disp (.clk(clk), .d_async(disp_bank_async), .q(disp_bank));

    // ---------------- FSM ----------------
    typedef enum logic [1:0] {IDLE, ARM, CAPTURE} state_t;
    state_t state;

    localparam integer TO_W = $clog2(TIMEOUT + 1);

    logic                target;
    logic [IDX_W-1:0]    idx;
    logic [TO_W-1:0]     wait_cnt;
    logic signed [15:0]  prev_sample;
    logic                trigger;
    logic                write_now;

    assign trigger   = (prev_sample < 0) && (sample_in >= 0);

    // A write happens on a valid sample in CAPTURE, or on the triggering
    // sample in ARM (that sample becomes index 0).
    assign write_now = sample_valid &&
                       ((state == CAPTURE) ||
                        (state == ARM && (trigger || wait_cnt == TIMEOUT - 1)));

    assign wr_en     = write_now;
    assign wr_addr   = {target, (state == ARM) ? {IDX_W{1'b0}} : idx};
    assign wr_data   = sample_in;
    assign capturing = (state == CAPTURE);

    always_ff @(posedge clk) begin
        if (rst) begin
            state       <= IDLE;
            target      <= 1'b1;
            ready_bank  <= 1'b0;   // pixel side also resets to bank 0
            idx         <= '0;
            wait_cnt    <= '0;
            prev_sample <= '0;
        end
        else begin
            if (sample_valid)
                prev_sample <= sample_in;

            case (state)
                IDLE: begin
                    if (disp_bank == ready_bank) begin
                        target   <= ~ready_bank;
                        wait_cnt <= '0;
                        state    <= ARM;
                    end
                end

                ARM: begin
                    if (sample_valid) begin
                        if (trigger || wait_cnt == TIMEOUT - 1) begin
                            idx   <= 1;          // index 0 written this cycle
                            state <= CAPTURE;
                        end
                        else
                            wait_cnt <= wait_cnt + 1'b1;
                    end
                end

                CAPTURE: begin
                    if (sample_valid) begin
                        if (idx == N_SAMPLES - 1) begin
                            ready_bank <= target;
                            state      <= IDLE;
                        end
                        else
                            idx <= idx + 1'b1;
                    end
                end

                default: state <= IDLE;
            endcase
        end
    end

    // Elaboration-time parameter checks
    initial begin
        if (CAPTURE_DELAY < 2)
            $fatal(1, "waveform_capture: CAPTURE_DELAY must be >= 2");
        if ((1 << IDX_W) < N_SAMPLES)
            $fatal(1, "waveform_capture: IDX_W too small for N_SAMPLES");
    end

endmodule
