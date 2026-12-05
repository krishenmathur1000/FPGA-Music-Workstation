module drum_kick (
    input  logic clk,
    input  logic rst,
    input  logic sample_en,
    input  logic trigger,

    output logic signed [15:0] audio_sample,
    output logic sample_valid
);

    // Fs = 50 kHz
    // DDS phase increment = f * 2^32 / Fs

    localparam logic [31:0] BASE_INC  = 32'd4123169;
    localparam logic [31:0] SWEEP_INC = 32'd8761733;

    localparam logic [31:0] INITIAL_ENV =
        32'd917504000;

    logic [31:0] phase;
    logic [31:0] sweep_q;
    logic [31:0] env_q;

    logic active;

    logic signed [15:0] sine_sample;
    logic signed [16:0] gain_q;
    logic signed [32:0] product;

    sine_lut sine_inst (
        .address(phase[31:24]),
        .sample(sine_sample)
    );

    typedef enum logic [1:0] {
        IDLE,
        LOOKUP,
        MULTIPLY,
        OUTPUT_SAMPLE
    } state_t;

    state_t state;

    always_ff @(posedge clk) begin

        if (rst) begin

            phase        <= 0;
            sweep_q      <= 0;
            env_q        <= 0;
            gain_q       <= 0;
            product      <= 0;

            active       <= 0;
            audio_sample <= 0;
            sample_valid <= 0;

            state        <= IDLE;

        end else begin

            sample_valid <= 0;

            case (state)

                IDLE: begin

                    if (sample_en) begin

                        // Start or retrigger drum hit
                        if (trigger) begin

                            phase <= BASE_INC + SWEEP_INC;

                            sweep_q <= SWEEP_INC;
                            env_q   <= INITIAL_ENV;

                            active <= 1;

                            audio_sample <= 0;
                            sample_valid <= 1;

                        end else if (active) begin

                            gain_q <=
                                $signed({1'b0, env_q[31:16]});

                            state <= LOOKUP;

                        end else begin

                            audio_sample <= 0;
                            sample_valid <= 1;

                        end
                    end
                end

                LOOKUP: begin

                    state <= MULTIPLY;

                end

                MULTIPLY: begin

                    product <= sine_sample * gain_q;

                    state <= OUTPUT_SAMPLE;

                end

                OUTPUT_SAMPLE: begin

                    audio_sample <= product >>> 15;
                    sample_valid <= 1;

                    // DDS phase accumulation
                    phase <= phase + BASE_INC + sweep_q;

                    // Exponential pitch decay
                    if (sweep_q != 0)
                        sweep_q <= sweep_q -
                                   (sweep_q >> 10) - 1'b1;

                    // Exponential amplitude decay
                    if (env_q <= 32'd131072) begin

                        env_q  <= 0;
                        active <= 0;

                    end else begin

                        env_q <= env_q -
                                 (env_q >> 11) - 1'b1;

                    end

                    state <= IDLE;

                end

                default: state <= IDLE;

            endcase
        end
    end

endmodule