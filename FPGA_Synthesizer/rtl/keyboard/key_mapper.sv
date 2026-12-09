// key_mapper.sv
// USB keyboard report -> musical controls.
//
// Input: the six keycodes of a USB HID boot-keyboard report, as MicroBlaze
// writes them to gpio_usb_keycode (Lab 6.2 block design):
//   keycodes[0..3] = gpio_usb_keycode_0_tri_o[7:0], [15:8], [23:16], [31:24]
//   keycodes[4..5] = gpio_usb_keycode_1_tri_o[7:0], [15:8]
// 0x00 = empty slot. A report full of 0x01 (ErrorRollOver: too many keys)
// is ignored, so the last good state is kept.
//
// Clock crossing: MicroBlaze runs from its own clock wizard, so the
// keycodes are synchronised (2 flip-flops per bit) and a report is only
// accepted after it has been unchanged for STABLE_CYCLES clocks. That also
// hides the moment between the two separate GPIO writes (channel 1, then
// channel 2), when half of the report is new and half is old.
//
// Layout ("musical typing"):
//   A W S E D F T G Y H U J K O L P ;     note keys, C up to E (17 keys)
//   (white keys on the home row, black keys on the row above)
//   Z / X      octave down / up, one step per press, range 1..6
//   1 2 3 4    instrument: piano, guitar, drums, synth (synth_voice encoding)
//   space      sustain (held)
//
// Outputs (all registered, clk domain):
//   note_keys[i]  key i semitones above C<octave> is held
//   octave        1..6, 4 after reset (C4 = note_lut index 39)
//   instrument    00 piano, 01 guitar, 10 drums, 11 synth; piano after reset
//   sustain       space bar held
module key_mapper #(
    parameter integer STABLE_CYCLES = 50_000    // 0.5 ms at 100 MHz
)(
    input  logic            clk,
    input  logic            rst,               // active-high, sync to clk
    input  logic [5:0][7:0] keycodes,          // from the MicroBlaze GPIO (other clock)

    output logic [16:0]     note_keys,
    output logic [2:0]      octave,
    output logic [1:0]      instrument,
    output logic            sustain
);

    // ---------------- synchronise + wait until stable ----------------
    (* ASYNC_REG = "TRUE" *) logic [47:0] kc_meta, kc_sync;
    logic [47:0] kc_last;
    logic [5:0][7:0] report;                    // accepted report
    logic [$clog2(STABLE_CYCLES + 1)-1:0] stable_cnt;

    function automatic logic is_rollover(input logic [47:0] r);
        for (int i = 0; i < 6; i++) if (r[i*8 +: 8] == 8'h01) return 1'b1;
        return 1'b0;
    endfunction

    always_ff @(posedge clk) begin
        if (rst) begin
            kc_meta    <= '0;
            kc_sync    <= '0;
            kc_last    <= '0;
            report     <= '0;
            stable_cnt <= '0;
        end
        else begin
            kc_meta <= keycodes;
            kc_sync <= kc_meta;
            if (kc_sync != kc_last) begin
                kc_last    <= kc_sync;
                stable_cnt <= '0;
            end
            else if (stable_cnt < STABLE_CYCLES) begin
                stable_cnt <= stable_cnt + 1'b1;
            end
            else if (!is_rollover(kc_last)) begin
                report <= kc_last;
            end
        end
    end

    // ---------------- decode ----------------
    // HID usage IDs (USB HID Usage Tables, keyboard page 0x07)
    function automatic logic [5:0] note_of(input logic [7:0] kc);   // {valid, offset}
        case (kc)
            8'h04: return {1'b1, 5'd0};    // A  C
            8'h1A: return {1'b1, 5'd1};    // W  C#
            8'h16: return {1'b1, 5'd2};    // S  D
            8'h08: return {1'b1, 5'd3};    // E  D#
            8'h07: return {1'b1, 5'd4};    // D  E
            8'h09: return {1'b1, 5'd5};    // F  F
            8'h17: return {1'b1, 5'd6};    // T  F#
            8'h0A: return {1'b1, 5'd7};    // G  G
            8'h1C: return {1'b1, 5'd8};    // Y  G#
            8'h0B: return {1'b1, 5'd9};    // H  A
            8'h18: return {1'b1, 5'd10};   // U  A#
            8'h0D: return {1'b1, 5'd11};   // J  B
            8'h0E: return {1'b1, 5'd12};   // K  C
            8'h12: return {1'b1, 5'd13};   // O  C#
            8'h0F: return {1'b1, 5'd14};   // L  D
            8'h13: return {1'b1, 5'd15};   // P  D#
            8'h33: return {1'b1, 5'd16};   // ;  E
            default: return 6'd0;
        endcase
    endfunction

    localparam logic [7:0] KC_Z = 8'h1D, KC_X = 8'h1B, KC_SPACE = 8'h2C;
    localparam logic [7:0] KC_1 = 8'h1E, KC_2 = 8'h1F, KC_3 = 8'h20, KC_4 = 8'h21;

    logic [16:0] keys_now;
    logic        z_now, x_now, sp_now;
    logic [3:0]  num_now;                       // 1..4 held
    logic [5:0]  m;

    always_comb begin
        keys_now = '0;
        z_now = 1'b0; x_now = 1'b0; sp_now = 1'b0; num_now = '0;
        m = '0;
        for (int i = 0; i < 6; i++) begin
            m = note_of(report[i]);
            if (m[5]) keys_now[m[4:0]] = 1'b1;
            if (report[i] == KC_Z)     z_now  = 1'b1;
            if (report[i] == KC_X)     x_now  = 1'b1;
            if (report[i] == KC_SPACE) sp_now = 1'b1;
            if (report[i] == KC_1)     num_now[0] = 1'b1;
            if (report[i] == KC_2)     num_now[1] = 1'b1;
            if (report[i] == KC_3)     num_now[2] = 1'b1;
            if (report[i] == KC_4)     num_now[3] = 1'b1;
        end
    end

    // ---------------- state: act on presses, not on holds ----------------
    logic       z_prev, x_prev;
    logic [3:0] num_prev;

    always_ff @(posedge clk) begin
        if (rst) begin
            note_keys  <= '0;
            octave     <= 3'd4;
            instrument <= 2'b00;
            sustain    <= 1'b0;
            z_prev     <= 1'b0;
            x_prev     <= 1'b0;
            num_prev   <= '0;
        end
        else begin
            note_keys <= keys_now;
            sustain   <= sp_now;
            z_prev    <= z_now;
            x_prev    <= x_now;
            num_prev  <= num_now;

            if (z_now && !z_prev && !(x_now && !x_prev)) begin
                if (octave > 3'd1) octave <= octave - 3'd1;
            end
            else if (x_now && !x_prev && !(z_now && !z_prev)) begin
                if (octave < 3'd6) octave <= octave + 3'd1;
            end

            // lowest-numbered newly pressed instrument key wins
            if      (num_now[0] && !num_prev[0]) instrument <= 2'b00;
            else if (num_now[1] && !num_prev[1]) instrument <= 2'b01;
            else if (num_now[2] && !num_prev[2]) instrument <= 2'b10;
            else if (num_now[3] && !num_prev[3]) instrument <= 2'b11;
        end
    end

endmodule
