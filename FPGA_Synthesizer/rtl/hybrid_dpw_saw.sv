
module hybrid_dpw_saw (
    input  logic clk,
    input  logic rst,
    input  logic sample_en,
    input  logic [31:0] phase,
    input  logic [6:0] note_sel,
    output logic signed [15:0] sample
);

    localparam integer DPW4_THRESHOLD = 42;

    typedef enum logic [3:0] {
        IDLE, SQUARE_LOAD, FOURTH_LOAD, NORMALIZE_LOAD,
        MULT_PARTIAL, MULT_PAIR, MULT_COMBINE, MULT_WRITE,
        POLY_SUB, POLY_SHIFT, DIFF_PREP, DIFF_TRIPLE,
        DIFF_SUM, SATURATE
    } state_t;

    typedef enum logic [1:0] {
        OP_SQUARE, OP_FOURTH, OP_NORMALIZE
    } op_t;

    state_t state;
    op_t mult_op;

    logic use_dpw4;
    logic [6:0] previous_note;
    logic note_valid;
    logic [23:0] gain2;
    logic [31:0] gain4, gain_reg;

    logic signed [43:0] phase_reg;
    logic signed [47:0] squared_reg;
    logic signed [31:0] x2;
    logic signed [63:0] polynomial_full;
    logic signed [43:0] polynomial_reg;

    logic signed [43:0] prev1, prev2, prev3;
    logic signed [43:0] diff_base, diff_pair, diff_triple;
    logic signed [43:0] difference_reg;
    logic [1:0] history_count;

    // Shared 44 x 33 signed multiplier.
    // Split into four DSP-sized partial products.

    logic signed [43:0] mult_a;
    logic signed [32:0] mult_b;

    logic signed [22:0] a_lo;
    logic signed [21:0] a_hi;
    logic signed [16:0] b_lo, b_hi;

    logic signed [39:0] pp00, pp10, pp01, pp11;
    logic signed [60:0] pair_lo, pair_hi;
    logic signed [76:0] mult_result, product_reg, normalized;

    dpw2_gain_lut lut2 (
        .note_sel(note_sel),
        .norm_gain(gain2)
    );

    dpw4_gain_lut lut4 (
        .note_sel(note_sel),
        .norm_gain(gain4)
    );

    assign a_lo = $signed({1'b0, mult_a[21:0]});
    assign a_hi = $signed(mult_a[43:22]);

    assign b_lo = $signed({1'b0, mult_b[15:0]});
    assign b_hi = $signed(mult_b[32:16]);

    assign x2 = squared_reg >>> 16;

    assign normalized = use_dpw4
                      ? (product_reg >>> 32)
                      : (product_reg >>> 30);

    always_ff @(posedge clk) begin

        if (rst) begin
            state <= IDLE;
            mult_op <= OP_SQUARE;

            sample <= '0;
            use_dpw4 <= 0;
            previous_note <= '0;
            note_valid <= 0;

            gain_reg <= '0;
            phase_reg <= '0;
            squared_reg <= '0;
            polynomial_full <= '0;
            polynomial_reg <= '0;

            prev1 <= '0;
            prev2 <= '0;
            prev3 <= '0;

            diff_base <= '0;
            diff_pair <= '0;
            diff_triple <= '0;
            difference_reg <= '0;
            history_count <= '0;

            mult_a <= '0;
            mult_b <= '0;

            pp00 <= '0;
            pp10 <= '0;
            pp01 <= '0;
            pp11 <= '0;

            pair_lo <= '0;
            pair_hi <= '0;

            mult_result <= '0;
            product_reg <= '0;

        end else begin

            case (state)

                IDLE: begin
                    if (sample_en) begin

                        use_dpw4 <=
                            (note_sel >= DPW4_THRESHOLD);

                        if (!note_valid ||
                            note_sel != previous_note) begin

                            history_count <= 0;
                            prev1 <= 0;
                            prev2 <= 0;
                            prev3 <= 0;

                        end

                        previous_note <= note_sel;
                        note_valid <= 1;

                        if (note_sel >= DPW4_THRESHOLD) begin

                            phase_reg <= $signed(
                                phase[31:8] ^ 24'h800000
                            );

                            gain_reg <= gain4;

                        end else begin

                            phase_reg <= $signed(
                                phase[31:16] ^ 16'h8000
                            );

                            gain_reg <= {8'b0, gain2};

                        end

                        state <= SQUARE_LOAD;
                    end
                end

                // Stage 1: Register multiplier operands.

                SQUARE_LOAD: begin
                    mult_a <= phase_reg;
                    mult_b <= phase_reg[32:0];
                    mult_op <= OP_SQUARE;
                    state <= MULT_PARTIAL;
                end

                FOURTH_LOAD: begin
                    mult_a <= x2;
                    mult_b <= x2;
                    mult_op <= OP_FOURTH;
                    state <= MULT_PARTIAL;
                end

                NORMALIZE_LOAD: begin
                    mult_a <= difference_reg;
                    mult_b <= $signed({1'b0, gain_reg});
                    mult_op <= OP_NORMALIZE;
                    state <= MULT_PARTIAL;
                end

                // Stage 2: Parallel DSP partial products.

                MULT_PARTIAL: begin
                    pp00 <= a_lo * b_lo;
                    pp10 <= a_hi * b_lo;
                    pp01 <= a_lo * b_hi;
                    pp11 <= a_hi * b_hi;

                    state <= MULT_PAIR;
                end

                // Stage 3: Combine partial products.

                MULT_PAIR: begin

                    pair_lo <=
                        $signed({{21{pp00[39]}}, pp00})
                        + ($signed(
                            {{21{pp10[39]}}, pp10}
                          ) <<< 22);

                    pair_hi <=
                        $signed({{21{pp01[39]}}, pp01})
                        + ($signed(
                            {{21{pp11[39]}}, pp11}
                          ) <<< 22);

                    state <= MULT_COMBINE;
                end

                // Stage 4: Reconstruct the 77-bit product.

                MULT_COMBINE: begin

                    mult_result <=
                        $signed({{16{pair_lo[60]}}, pair_lo})
                        + ($signed(
                            {{16{pair_hi[60]}}, pair_hi}
                          ) <<< 16);

                    state <= MULT_WRITE;
                end

                // Stage 5: Route the registered product.

                MULT_WRITE: begin

                    case (mult_op)

                        OP_SQUARE: begin

                            squared_reg <= mult_result[47:0];

                            if (use_dpw4) begin

                                state <= FOURTH_LOAD;

                            end else begin

                                polynomial_reg <=
                                    $signed(mult_result[31:0]);

                                state <= DIFF_PREP;

                            end
                        end

                        OP_FOURTH: begin
                            state <= POLY_SUB;
                        end

                        OP_NORMALIZE: begin
                            product_reg <= mult_result;
                            state <= SATURATE;
                        end

                        default: state <= IDLE;

                    endcase
                end

                // DPW4 polynomial subtraction.

                POLY_SUB: begin

                    polynomial_full <=
                        $signed(mult_result[63:0])
                        - ($signed(
                            {{32{x2[31]}}, x2}
                          ) <<< 31);

                    state <= POLY_SHIFT;
                end

                // Separate polynomial scaling stage.

                POLY_SHIFT: begin
                    polynomial_reg <= polynomial_full >>> 20;
                    state <= DIFF_PREP;
                end

                // Pipelined differentiation.

                DIFF_PREP: begin

                    if (use_dpw4) begin

                        diff_base <= polynomial_reg - prev3;
                        diff_pair <= prev2 - prev1;

                        prev3 <= prev2;
                        prev2 <= prev1;
                        prev1 <= polynomial_reg;

                        if (history_count != 3) begin

                            history_count <= history_count + 1'b1;
                            sample <= 0;
                            state <= IDLE;

                        end else begin

                            state <= DIFF_TRIPLE;

                        end

                    end else begin

                        diff_base <= polynomial_reg - prev1;
                        prev1 <= polynomial_reg;

                        if (history_count == 0) begin

                            history_count <= 1;
                            sample <= 0;
                            state <= IDLE;

                        end else begin

                            state <= DIFF_SUM;

                        end
                    end
                end

                // Multiply difference pair by three.

                DIFF_TRIPLE: begin

                    diff_triple <=
                        diff_pair + (diff_pair <<< 1);

                    state <= DIFF_SUM;
                end

                // Final differentiation result.

                DIFF_SUM: begin

                    difference_reg <= use_dpw4
                                    ? (diff_base + diff_triple)
                                    : diff_base;

                    state <= NORMALIZE_LOAD;
                end

                // Signed 16-bit saturation.

                SATURATE: begin

                    if (normalized > 77'sd32767)
                        sample <= 16'sh7FFF;

                    else if (normalized < -77'sd32768)
                        sample <= 16'sh8000;

                    else
                        sample <= normalized[15:0];

                    state <= IDLE;
                end

                default: state <= IDLE;

            endcase
        end
    end

endmodule
