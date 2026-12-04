module piano_oscillator (
    input  logic clk,
    input  logic rst,
    input  logic sample_en,
    input  logic [31:0] phase_inc,
    // Six unsigned Q1.15 gains, 0 = silence, 16'h8000 = unity.
    // [15:0] = H1, [31:16] = H2, ... [95:80] = H6.
    input  logic [95:0] harmonic_gains,
    output logic signed [15:0] audio_sample,
    output logic sample_valid,
    output logic busy
);
    // floor(0.45 * 2^32): 22.5 kHz at Fs = 50 kHz.
    localparam logic [34:0] HARMONIC_LIMIT = 35'd1932735283;
    typedef enum logic [2:0] {
        IDLE, LOOKUP, WEIGHT, ENVELOPE, ACCUMULATE
    } state_t;
    state_t state;

    logic [31:0] phase, base_phase, base_inc, harmonic_phase;
    logic [34:0] harmonic_inc; // unwrapped: never alias before comparison
    logic [2:0] harmonic_index;
    logic [95:0] gain_shift;
    logic signed [15:0] sine_value, coefficient;
    logic signed [15:0] sine_reg, coefficient_reg;
    logic signed [16:0] gain_reg;
    logic signed [31:0] weighted_product;
    logic signed [15:0] weighted_sample;
    logic signed [32:0] envelope_product;
    logic signed [18:0] term, accumulator, next_sum;

    assign busy = (state != IDLE);

    // Existing phase accumulator. A sample is accepted only when idle.
    phase_accumulator phase_inst (
        .clk(clk), .rst(rst), .sample_en(sample_en && !busy),
        .phase_inc(phase_inc), .phase(phase)
    );
    sine_lut sine_inst (
        .address(harmonic_phase[31:24]), .sample(sine_value)
    );
    piano_harmonic_lut coefficient_inst (
        .harmonic_index(harmonic_index), .coefficient(coefficient)
    );

    assign weighted_sample = weighted_product >>> 15;
    assign term = envelope_product >>> 15;
    assign next_sum = accumulator + term;

    function automatic logic signed [15:0] saturate16(
        input logic signed [18:0] value
    );
        if (value > 19'sd32767)
            saturate16 = 16'sh7fff;
        else if (value < -19'sd32768)
            saturate16 = 16'sh8000;
        else
            saturate16 = value[15:0];
    endfunction

    always_ff @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            base_phase <= '0;
            base_inc <= '0;
            harmonic_phase <= '0;
            harmonic_inc <= '0;
            harmonic_index <= '0;
            gain_shift <= '0;
            sine_reg <= '0;
            coefficient_reg <= '0;
            gain_reg <= '0;
            weighted_product <= '0;
            envelope_product <= '0;
            accumulator <= '0;
            audio_sample <= '0;
            sample_valid <= 1'b0;
        end else begin
            sample_valid <= 1'b0;
            case (state)
                IDLE: if (sample_en) begin
                    // Snapshot all inputs to keep one audio frame coherent.
                    base_phase <= phase;
                    base_inc <= phase_inc;
                    harmonic_phase <= phase;
                    harmonic_inc <= {3'b000, phase_inc};
                    harmonic_index <= 3'd0;
                    gain_shift <= harmonic_gains;
                    accumulator <= '0;
                    state <= LOOKUP;
                end
                LOOKUP: begin
                    sine_reg <= sine_value;
                    // Suppress harmonics near or above Nyquist.
                    coefficient_reg <= (harmonic_inc < HARMONIC_LIMIT)
                                      ? coefficient : 16'sd0;
                    // Clamp malformed envelope gains to unity.
                    gain_reg <= (gain_shift[15:0] > 16'h8000)
                              ? 17'sd32768
                              : $signed({1'b0, gain_shift[15:0]});
                    state <= WEIGHT;
                end
                WEIGHT: begin
                    weighted_product <= sine_reg * coefficient_reg;
                    state <= ENVELOPE;
                end
                ENVELOPE: begin
                    envelope_product <= weighted_sample * gain_reg;
                    state <= ACCUMULATE;
                end
                ACCUMULATE: begin
                    if (harmonic_index == 3'd5) begin
                        audio_sample <= saturate16(next_sum);
                        sample_valid <= 1'b1;
                        state <= IDLE;
                    end else begin
                        accumulator <= next_sum;
                        harmonic_index <= harmonic_index + 3'd1;
                        harmonic_phase <= harmonic_phase + base_phase;
                        harmonic_inc <= harmonic_inc + {3'b000, base_inc};
                        gain_shift <= gain_shift >> 16;
                        state <= LOOKUP;
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
