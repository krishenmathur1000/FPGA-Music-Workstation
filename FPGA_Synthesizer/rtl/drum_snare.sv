module drum_snare (
    input  logic clk,
    input  logic rst,
    input  logic sample_en,
    input  logic trigger,

    output logic signed [15:0] audio_sample,
    output logic sample_valid
);

    // 180 Hz resonance at Fs = 50 kHz
    localparam logic [31:0] TONE_INC = 32'd15461882;

    // Q16.16 amplitude envelopes
    localparam logic [31:0] NOISE_ENV_INIT = 32'd655360000;
    localparam logic [31:0] TONE_ENV_INIT  = 32'd294912000;

    logic [31:0] noise_env;
    logic [31:0] tone_env;

    // Pseudorandom noise generator
    logic [15:0] lfsr;
    logic feedback_bit;

    assign feedback_bit =
        lfsr[15] ^ lfsr[13] ^
        lfsr[12] ^ lfsr[10];

    logic signed [15:0] noise_q;

    // First-order high-pass filter
    logic signed [16:0] noise_lp;
    logic signed [16:0] noise_delta;
    logic signed [15:0] filtered_noise;

    assign noise_delta =
        $signed({noise_q[15], noise_q}) - noise_lp;

    // Tonal resonance
    logic [31:0] phase;
    logic signed [15:0] sine_sample;

    sine_lut sine_inst (
        .address(phase[31:24]),
        .sample(sine_sample)
    );

    // Pipeline registers
    logic signed [16:0] noise_gain;
    logic signed [16:0] tone_gain;

    logic signed [32:0] noise_product;
    logic signed [32:0] tone_product;

    logic signed [33:0] mixed_product;

    assign mixed_product =
        $signed({noise_product[32], noise_product})
        + $signed({tone_product[32], tone_product});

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

            lfsr           <= 16'hBEEF;
            noise_q        <= 0;
            noise_lp       <= 0;
            filtered_noise <= 0;

            phase          <= 0;

            noise_env      <= 0;
            tone_env       <= 0;

            noise_gain     <= 0;
            tone_gain      <= 0;

            noise_product  <= 0;
            tone_product   <= 0;

            audio_sample   <= 0;
            sample_valid   <= 0;

        end else begin

            sample_valid <= 0;

            case (state)

                IDLE: begin

                    if (sample_en) begin

                        lfsr <= {lfsr[14:0], feedback_bit};

                        if (trigger) begin

                            noise_env <= NOISE_ENV_INIT;
                            tone_env  <= TONE_ENV_INIT;

                            phase    <= 0;
                            noise_lp <= 0;

                            audio_sample <= 0;
                            sample_valid <= 1;

                        end else if (noise_env != 0 ||
                                     tone_env != 0) begin

                            noise_q <= $signed(lfsr);

                            noise_gain <=
                                $signed({1'b0, noise_env[31:16]});

                            tone_gain <=
                                $signed({1'b0, tone_env[31:16]});

                            state <= FILTER;

                        end else begin

                            audio_sample <= 0;
                            sample_valid <= 1;

                        end
                    end
                end

                // High-pass filter: input minus low-pass
                FILTER: begin

                    noise_lp <= noise_lp +
                                (noise_delta >>> 3);

                    // Divide by two to preserve headroom
                    filtered_noise <= noise_delta >>> 1;

                    state <= MULTIPLY;

                end

                // Independent envelope multiplication
                MULTIPLY: begin

                    noise_product <= filtered_noise *
                                     noise_gain;

                    tone_product <= sine_sample *
                                    tone_gain;

                    state <= OUTPUT_SAMPLE;

                end

                OUTPUT_SAMPLE: begin

                    audio_sample <= mixed_product >>> 15;
                    sample_valid <= 1;

                    phase <= phase + TONE_INC;

                    // Noise envelope decay
                    if (noise_env <= 32'd131072)
                        noise_env <= 0;
                    else
                        noise_env <= noise_env -
                                     (noise_env >> 11) - 1'b1;

                    // Faster tonal envelope decay
                    if (tone_env <= 32'd131072)
                        tone_env <= 0;
                    else
                        tone_env <= tone_env -
                                    (tone_env >> 10) - 1'b1;

                    state <= IDLE;

                end

                default: state <= IDLE;

            endcase
        end
    end

endmodule