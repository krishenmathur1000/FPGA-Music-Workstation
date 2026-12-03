
module dpw4_saw (
    input  logic clk,
    input  logic rst,
    input  logic sample_en,
    input  logic [31:0] phase,
    input  logic [31:0] norm_gain,
    output logic signed [15:0] sample
);

    logic signed [23:0] bipolar_phase;
    logic signed [47:0] phase_squared;
    logic signed [31:0] x2;

    logic signed [63:0] x4;
    logic signed [63:0] polynomial_full;
    logic signed [43:0] polynomial_reg;

    logic signed [43:0] prev1, prev2, prev3;
    logic signed [43:0] difference_reg;

    logic signed [76:0] product_reg;
    logic signed [76:0] normalized;

    logic [31:0] gain1, gain2, gain3;
    logic valid1, valid2, valid3, valid4;
    logic [1:0] history_count;

    assign bipolar_phase =
        $signed(phase[31:8] ^ 24'h800000);

    assign x2 = phase_squared >>> 16;
    assign x4 = x2 * x2;

    assign polynomial_full =
        x4 - ($signed({{32{x2[31]}}, x2}) <<< 31);

    assign normalized = product_reg >>> 32;

    always_ff @(posedge clk) begin
        if (rst) begin
            phase_squared  <= 0;
            polynomial_reg <= 0;
            prev1          <= 0;
            prev2          <= 0;
            prev3          <= 0;
            difference_reg <= 0;
            product_reg    <= 0;
            gain1          <= 0;
            gain2          <= 0;
            gain3          <= 0;
            valid1         <= 0;
            valid2         <= 0;
            valid3         <= 0;
            valid4         <= 0;
            history_count  <= 0;
            sample         <= 0;
        end
        else begin
            valid1 <= sample_en;
            valid2 <= valid1;
            valid3 <= valid2 && (history_count == 3);
            valid4 <= valid3;

            // Stage 1: Square the bipolar phase
            if (sample_en) begin
                phase_squared <= bipolar_phase *
                                 bipolar_phase;
                gain1 <= norm_gain;
            end

            // Stage 2: Fourth-order polynomial
            if (valid1) begin
                polynomial_reg <= polynomial_full >>> 20;
                gain2 <= gain1;
            end

            // Stage 3: Third-order differentiation
            if (valid2) begin
                difference_reg <= polynomial_reg
                                - prev1
                                - (prev1 <<< 1)
                                + prev2
                                + (prev2 <<< 1)
                                - prev3;

                prev3 <= prev2;
                prev2 <= prev1;
                prev1 <= polynomial_reg;

                gain3 <= gain2;

                if (history_count != 3)
                    history_count <= history_count + 1'b1;
            end

            // Stage 4: Gain normalization
            if (valid3) begin
                product_reg <= difference_reg *
                               $signed({1'b0, gain3});
            end

            // Stage 5: Saturation
            if (valid4) begin
                if (normalized > 77'sd32767)
                    sample <= 16'sh7FFF;
                else if (normalized < -77'sd32768)
                    sample <= 16'sh8000;
                else
                    sample <= normalized[15:0];
            end
        end
    end

endmodule
