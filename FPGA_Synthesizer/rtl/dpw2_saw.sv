
module dpw2_saw (
    input  logic clk,
    input  logic rst,
    input  logic sample_en,
    input  logic [31:0] phase,
    input  logic [23:0] norm_gain,
    output logic signed [15:0] sample
);

logic signed [15:0] bipolar_phase;
logic signed [31:0] parabola;
logic signed [31:0] parabola_reg;
logic signed [31:0] prev_parabola;
logic signed [32:0] difference_reg;
logic signed [57:0] product_reg;
logic signed [57:0] normalized;

logic [23:0] gain_reg;
logic [23:0] gain_for_diff;

logic valid1, valid2, valid3;

assign bipolar_phase = $signed(phase[31:16] ^ 16'h8000);
assign parabola = bipolar_phase * bipolar_phase;
assign normalized = product_reg >>> 30;

always_ff @(posedge clk) begin
    if (rst) begin
        parabola_reg   <= 0;
        prev_parabola  <= 32'sd1073741824;
        difference_reg <= 0;
        product_reg    <= 0;
        gain_reg       <= 0;
        gain_for_diff  <= 0;
        valid1 <= 0;
        valid2 <= 0;
        valid3 <= 0;
        sample <= 0;
    end
    else begin
        valid1 <= sample_en;
        valid2 <= valid1;
        valid3 <= valid2;

        // Stage 1: Capture squared phase
        if (sample_en) begin
            parabola_reg <= parabola;
            gain_reg <= norm_gain;
        end

        // Stage 2: Differentiate
        if (valid1) begin
            difference_reg <=
                $signed({parabola_reg[31], parabola_reg})
              - $signed({prev_parabola[31], prev_parabola});

            prev_parabola <= parabola_reg;
            gain_for_diff <= gain_reg;
        end

        // Stage 3: Normalize
        if (valid2) begin
            product_reg <= difference_reg *
                           $signed({1'b0, gain_for_diff});
        end

        // Stage 4: Saturate output
        if (valid3) begin
            if (normalized > 58'sd32767)
                sample <= 16'sh7FFF;
            else if (normalized < -58'sd32768)
                sample <= 16'sh8000;
            else
                sample <= normalized[15:0];
        end
    end
end

endmodule
