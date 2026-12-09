// hex_display.sv
// One 4-digit 7-segment display on the Urbana board (active-low segments
// and digit enables), scanned one digit at a time. Same behaviour as the
// Lab 6.2 hex_driver: digit[0] on the rightmost position (grid 4'b1110),
// segment bit 7 = decimal point (off).
module hex_display (
    input  logic       clk,
    input  logic       rst,
    input  logic [15:0] value,         // digit 3 = value[15:12] ... digit 0 = value[3:0]
    output logic [7:0] hex_seg,
    output logic [3:0] hex_grid
);

    function automatic logic [7:0] seg_of(input logic [3:0] d);   // active-high, bit 0 = a
        case (d)
            4'h0: return 8'h3F;  4'h1: return 8'h06;  4'h2: return 8'h5B;  4'h3: return 8'h4F;
            4'h4: return 8'h66;  4'h5: return 8'h6D;  4'h6: return 8'h7D;  4'h7: return 8'h07;
            4'h8: return 8'h7F;  4'h9: return 8'h6F;  4'hA: return 8'h77;  4'hB: return 8'h7C;
            4'hC: return 8'h39;  4'hD: return 8'h5E;  4'hE: return 8'h79;  default: return 8'h71;
        endcase
    endfunction

    logic [16:0] counter;              // digit changes every 2^15 clocks (~3 kHz scan)
    always_ff @(posedge clk) begin
        if (rst) counter <= '0;
        else     counter <= counter + 1'b1;
    end

    always_comb begin
        if (rst) begin
            hex_seg  = 8'hFF;
            hex_grid = 4'hF;
        end
        else begin
            hex_seg  = ~seg_of(value[4*counter[16:15] +: 4]);
            hex_grid = ~(4'b0001 << counter[16:15]);
        end
    end

endmodule
