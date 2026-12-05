module guitar_voice (
    input logic clk,
    input logic rst,
    input logic sample_en,
    input logic gate,
    input logic [6:0] note_sel,

    output logic signed [15:0] audio_sample,
    output logic sample_valid
);

    // Pitch lookup
    logic [10:0] delay_length;
    logic [11:0] delay_fraction;
    logic [31:0] phase_inc;

    guitar_delay_lut delay_lut_inst (
        .note_sel(note_sel),
        .delay_length(delay_length),
        .delay_fraction(delay_fraction)
    );

    note_lut pitch_lut_inst (
        .note_sel(note_sel),
        .phase_inc(phase_inc)
    );

    logic [10:0] length_q;
    logic [11:0] fraction_q;
    logic [6:0] note_q;
    logic [31:0] phase_inc_q;

    // BRAM delay line
    (* ram_style = "block" *)
    logic signed [15:0] delay_mem [0:2047];

    logic [10:0] ptr;

    // Shaped excitation
    logic [15:0] lfsr;
    logic feedback_bit;
    logic [31:0] excitation_phase;

    logic signed [15:0] sine_sample;
    logic signed [15:0] noise_sample;
    logic signed [15:0] excitation;

    assign feedback_bit =
        lfsr[15] ^ lfsr[13] ^
        lfsr[12] ^ lfsr[10];

    sine_lut excitation_lut (
        .address(excitation_phase[31:24]),
        .sample(sine_sample)
    );

    assign noise_sample = $signed(lfsr) >>> 3;

    assign excitation =
        (sine_sample >>> 2) + noise_sample;

    // Feedback pipeline
    logic signed [15:0] raw_sample;
    logic signed [15:0] prev_raw;
    logic signed [15:0] avg_sample;
    logic signed [15:0] prev_avg;

    logic signed [16:0] avg_sum;
    logic signed [16:0] delta;
    logic signed [29:0] frac_product;
    logic signed [16:0] interpolated;

    logic signed [16:0] damping;
    logic signed [33:0] damp_product;

    // Note-dependent damping
    logic signed [16:0] held_damping;
    logic signed [16:0] release_damping;

    assign held_damping =
        17'sd32768 -
        $signed({6'b0, length_q});

    assign release_damping =
        17'sd32768 -
        $signed({3'b0, length_q, 3'b0});

    assign avg_sum =
        $signed({raw_sample[15], raw_sample})
        + $signed({prev_raw[15], prev_raw});

    // DC blocking filter
    logic signed [31:0] dc_state;
    logic signed [31:0] dc_leak;
    logic signed [31:0] dc_difference;
    logic signed [31:0] dc_next;
    logic signed [31:0] dc_output;

    assign dc_difference =
        $signed({{16{raw_sample[15]}}, raw_sample})
        - $signed({{16{prev_raw[15]}}, prev_raw});

    assign dc_leak =
        (dc_state > 0)
        ? ((dc_state + 32'sd2047) >>> 11)
        : (dc_state >>> 11);

    assign dc_next =
        dc_state - dc_leak
        + (dc_difference <<< 12);

    assign dc_output =
        (dc_state +
        (dc_state[31] ? 32'sd4095 : 32'sd0))
        >>> 12;

    logic gate_q;
    logic active;

    typedef enum logic [3:0] {
        IDLE,
        FILL,
        READ_MEM,
        AVERAGE,
        DIFFERENCE,
        INTERPOLATE_MUL,
        INTERPOLATE_ADD,
        DAMP,
        WRITE_MEM,
        OUTPUT_SAMPLE
    } state_t;

    state_t state;

    always_ff @(posedge clk) begin

        if (rst) begin

            state            <= IDLE;
            ptr              <= 0;
            length_q         <= 0;
            fraction_q       <= 0;
            note_q           <= 0;
            phase_inc_q      <= 0;

            lfsr             <= 16'hACE1;
            excitation_phase <= 0;

            gate_q           <= 0;
            active           <= 0;

            raw_sample       <= 0;
            prev_raw         <= 0;
            avg_sample       <= 0;
            prev_avg         <= 0;

            delta            <= 0;
            frac_product     <= 0;
            interpolated     <= 0;
            damping          <= 0;
            damp_product     <= 0;

            dc_state         <= 0;
            audio_sample     <= 0;
            sample_valid     <= 0;

        end else begin

            sample_valid <= 0;

            case (state)

                IDLE: begin

                    if (sample_en) begin

                        gate_q <= gate;

                        if (gate &&
                            (!gate_q || note_sel != note_q)) begin

                            length_q    <= delay_length;
                            fraction_q  <= delay_fraction;
                            note_q      <= note_sel;
                            phase_inc_q <= phase_inc;

                            excitation_phase <= 0;

                            ptr        <= 0;
                            prev_raw   <= 0;
                            prev_avg   <= 0;
                            dc_state   <= 0;
                            active     <= 0;

                            audio_sample <= 0;
                            sample_valid <= 1;

                            state <= FILL;

                        end else if (active) begin

                            damping <= gate
                                ? held_damping
                                : release_damping;

                            state <= READ_MEM;

                        end else begin

                            audio_sample <= 0;
                            sample_valid <= 1;

                        end
                    end
                end

                FILL: begin

                    delay_mem[ptr] <= excitation;

                    lfsr <= {lfsr[14:0], feedback_bit};

                    excitation_phase <=
                        excitation_phase + phase_inc_q;

                    if (ptr == length_q - 11'd1) begin

                        ptr    <= 0;
                        active <= 1;
                        state  <= IDLE;

                    end else begin

                        ptr <= ptr + 1'b1;

                    end
                end

                READ_MEM: begin

                    raw_sample <= delay_mem[ptr];
                    state <= AVERAGE;

                end

                AVERAGE: begin

                    avg_sample <= avg_sum >>> 1;
                    state <= DIFFERENCE;

                end

                DIFFERENCE: begin

                    delta <=
                        $signed({prev_avg[15], prev_avg})
                        - $signed({avg_sample[15], avg_sample});

                    state <= INTERPOLATE_MUL;

                end

                INTERPOLATE_MUL: begin

                    frac_product <= delta *
                        $signed({1'b0, fraction_q});

                    state <= INTERPOLATE_ADD;

                end

                INTERPOLATE_ADD: begin

                    interpolated <=
                        $signed(avg_sample)
                        + (frac_product >>> 12);

                    state <= DAMP;

                end

                DAMP: begin

                    damp_product <= interpolated * damping;
                    state <= WRITE_MEM;

                end

                WRITE_MEM: begin

                    delay_mem[ptr] <=
                        (damp_product +
                        (damp_product[33]
                            ? 34'sd32767
                            : 34'sd0)) >>> 15;

                    dc_state <= dc_next;

                    prev_raw <= raw_sample;
                    prev_avg <= avg_sample;

                    if (ptr == length_q - 11'd1)
                        ptr <= 0;
                    else
                        ptr <= ptr + 1'b1;

                    state <= OUTPUT_SAMPLE;

                end

                OUTPUT_SAMPLE: begin

                    if (dc_output > 32'sd32767)
                        audio_sample <= 16'sh7FFF;

                    else if (dc_output < -32'sd32768)
                        audio_sample <= 16'sh8000;

                    else
                        audio_sample <= dc_output[15:0];

                    sample_valid <= 1;
                    state <= IDLE;

                end

                default: state <= IDLE;

            endcase
        end
    end

endmodule