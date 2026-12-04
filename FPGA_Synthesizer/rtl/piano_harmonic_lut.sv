module piano_harmonic_lut (
    input  logic [2:0] harmonic_index, // 0 = fundamental
    output logic signed [15:0] coefficient
);
    // Q1.15; total weight = 31100/32768 < 1.
    // Initial piano-like spectrum, subject to listening tests.
    always_comb begin
        case (harmonic_index)
            3'd0: coefficient = 16'sd15000;
            3'd1: coefficient = 16'sd8000;
            3'd2: coefficient = 16'sd4000;
            3'd3: coefficient = 16'sd2200;
            3'd4: coefficient = 16'sd1200;
            3'd5: coefficient = 16'sd700;
            default: coefficient = 16'sd0;
        endcase
    end
endmodule
