// voice_meter.sv
// Display-only level and stage for one voice, measured from its output
// samples, so it works the same for every instrument (piano, guitar, drums,
// synth) without any signal from inside the synth engines.
//
//   level  peak |sample| >> 7 over the last WINDOW samples, 0..255
//   stage  0 off, 1 attack, 2 decay, 3 release (display_engine encoding):
//            gate up   : ATTACK while the level rises by more than
//                        STAGE_MARGIN per window, else DECAY
//            gate down : RELEASE while the level is above 0, else off
//
// sample_tick must come when 'sample' is settled for the current audio
// sample (the workstation top uses a strobe just before the next sample_en,
// valid for every instrument's pipeline latency). |sample| is registered
// every clock, so 'sample' must already be settled 1 clock before the tick
// (it is: the strobe is 8 clocks before the next sample_en). This keeps the
// absolute value out of the compare/add path for timing.
module voice_meter #(
    parameter integer WINDOW       = 1024,   // samples (~20 ms at 50 kHz)
    parameter integer STAGE_MARGIN = 4
)(
    input  logic               clk,
    input  logic               rst,
    input  logic               sample_tick,
    input  logic               gate,
    input  logic signed [15:0] sample,
    output logic [7:0]         level,
    output logic [1:0]         stage
);

    localparam integer WIN_W = (WINDOW > 1) ? $clog2(WINDOW) : 1;

    function automatic logic [7:0] mag(input logic signed [15:0] s);
        logic [15:0] a;
        a = s[15] ? 16'(-s) : 16'(s);                    // |-32768| = 32768
        return (a[15:7] > 9'd255) ? 8'd255 : a[14:7];
    endfunction

    logic [WIN_W-1:0] cnt;
    logic [7:0]       peak, m, new_lvl;

    always_ff @(posedge clk) m <= rst ? 8'd0 : mag(sample);   // registered |sample|
    assign new_lvl = (m > peak) ? m : peak;

    always_ff @(posedge clk) begin
        if (rst) begin
            cnt   <= '0;
            peak  <= '0;
            level <= '0;
            stage <= 2'd0;
        end
        else if (sample_tick) begin
            cnt <= cnt + 1'b1;
            if (cnt == WIN_W'(WINDOW - 1)) begin
                level <= new_lvl;
                if (gate)
                    stage <= ({1'b0, new_lvl} > {1'b0, level} + 9'(STAGE_MARGIN)) ? 2'd1 : 2'd2;
                else
                    stage <= (new_lvl != 0) ? 2'd3 : 2'd0;
                peak <= '0;
                cnt  <= '0;
            end
            else begin
                peak <= new_lvl;
            end
        end
    end

endmodule
