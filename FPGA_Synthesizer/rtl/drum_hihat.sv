module drum_hihat (
    input  logic clk,
    input  logic rst,
    input  logic sample_en,
    input  logic trigger,

    output logic signed [15:0] audio_sample,
    output logic sample_valid
);

    // Q16.16 amplitude envelope
    localparam logic [31:0] ENV_INIT = 32'd655360000;

    logic [31:0] env_q;

    // Pseudorandom noise generator
    logic [15:0] lfsr;
    logic feedback_bit;

    assign feedback_bit =
        lfsr[15] ^ lfsr[13] ^
        lfsr[12] ^ lfsr[10];

    logic signed [15:0] noise_q;
    logic signed [15:0] prev_noise;

    // High-pass FIR filter
    logic signed [16:0] noise_delta;
    logic signed [15:0] filtered_noise;

    assign noise_delta =
        $signed({noise_q[15], noise_q})
        - $signed({prev_noise[15], prev_noise});

    // Envelope multiplication
    logic signed [16:0] gain_q;
    logic signed [32:0] product;

    typedef enum logic [1:0] {
        IDLE,
        FILTER,
        MULTIPLY,
        OUTPUT_SAMPLE
    } state_t;

    state_t state;

    always_ff @(posedge clk) begin

        if (rst) begin

            state          <= IDLE;
            lfsr           <= 16'hCAFE;

            noise_q        <= 0;
            prev_noise     <= 0;
            filtered_noise <= 0;

            env_q          <= 0;
            gain_q         <= 0;
            product        <= 0;

            audio_sample   <= 0;
            sample_valid   <= 0;

        end else begin

            sample_valid <= 0;

            case (state)

                IDLE: begin

                    if (sample_en) begin

                        // Continuously advance noise generator
                        lfsr <= {lfsr[14:0], feedback_bit};

                        noise_q    <= $signed(lfsr);
                        prev_noise <= noise_q;

                        if (trigger) begin

                            env_q <= ENV_INIT;

                            audio_sample <= 0;
                            sample_valid <= 1;

                        end else if (env_q != 0) begin

                            gain_q <=
                                $signed({1'b0, env_q[31:16]});

                            state <= FILTER;

                        end else begin

                            audio_sample <= 0;
                            sample_valid <= 1;

                        end
                    end
                end

                // High-pass filtering
                FILTER: begin

                    filtered_noise <= noise_delta >>> 1;

                    state <= MULTIPLY;

                end

                // Apply amplitude envelope
                MULTIPLY: begin

                    product <= filtered_noise * gain_q;

                    state <= OUTPUT_SAMPLE;

                end

                OUTPUT_SAMPLE: begin

                    audio_sample <= product >>> 15;
                    sample_valid <= 1;

                    // Fast exponential decay
                    if (env_q <= 32'd131072)
                        env_q <= 0;
                    else
                        env_q <= env_q -
                                 (env_q >> 9) - 1'b1;

                    state <= IDLE;

                end

                default: state <= IDLE;

            endcase
        end
    end

endmodule