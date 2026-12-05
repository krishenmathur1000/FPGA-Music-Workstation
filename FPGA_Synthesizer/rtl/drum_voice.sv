module drum_voice (
    input logic clk,
    input logic rst,
    input logic sample_en,
    input logic gate,
    input logic [6:0] note_sel,

    output logic signed [15:0] audio_sample,
    output logic sample_valid
);

    // Drum note mapping
    localparam logic [6:0] KICK_NOTE  = 7'd39;
    localparam logic [6:0] SNARE_NOTE = 7'd41;
    localparam logic [6:0] HIHAT_NOTE = 7'd43;

    // One-shot trigger generation
    logic gate_q;
    logic [6:0] note_q;
    logic new_hit;

    logic kick_trigger;
    logic snare_trigger;
    logic hihat_trigger;

    assign new_hit = gate &&
                     (!gate_q || note_sel != note_q);

    assign kick_trigger =
        new_hit && (note_sel == KICK_NOTE);

    assign snare_trigger =
        new_hit && (note_sel == SNARE_NOTE);

    assign hihat_trigger =
        new_hit && (note_sel == HIHAT_NOTE);

    always_ff @(posedge clk) begin
        if (rst) begin
            gate_q <= 0;
            note_q <= 0;
        end else if (sample_en) begin
            gate_q <= gate;
            note_q <= note_sel;
        end
    end

    // Drum engine outputs
    logic signed [15:0] kick_sample;
    logic signed [15:0] snare_sample;
    logic signed [15:0] hihat_sample;

    logic kick_valid;
    logic snare_valid;
    logic hihat_valid;

    drum_kick kick_inst (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .trigger(kick_trigger),
        .audio_sample(kick_sample),
        .sample_valid(kick_valid)
    );

    drum_snare snare_inst (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .trigger(snare_trigger),
        .audio_sample(snare_sample),
        .sample_valid(snare_valid)
    );

    drum_hihat hihat_inst (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .trigger(hihat_trigger),
        .audio_sample(hihat_sample),
        .sample_valid(hihat_valid)
    );

    // Sample synchronization
    logic [2:0] valid_mask;
    logic [2:0] incoming_valid;

    assign incoming_valid = {
        hihat_valid,
        snare_valid,
        kick_valid
    };

    logic signed [15:0] kick_q;
    logic signed [15:0] snare_q;
    logic signed [15:0] hihat_q;

    // Extended precision mixer
    logic signed [17:0] mixed_sum;
    logic signed [17:0] scaled_sum;

    assign mixed_sum =
        $signed({{2{kick_q[15]}}, kick_q}) +
        $signed({{2{snare_q[15]}}, snare_q}) +
        $signed({{2{hihat_q[15]}}, hihat_q});

    // Apply approximately 0.375 gain
    // Preserve headroom for overlapping hits
    assign scaled_sum =
        (mixed_sum >>> 2) +
        (mixed_sum >>> 3);

    typedef enum logic [1:0] {
        IDLE,
        WAIT_VALID,
        MIX,
        OUTPUT_SAMPLE
    } state_t;

    state_t state;

    logic signed [17:0] mix_q;

    always_ff @(posedge clk) begin

        if (rst) begin

            state        <= IDLE;
            valid_mask   <= 0;

            kick_q       <= 0;
            snare_q      <= 0;
            hihat_q      <= 0;
            mix_q        <= 0;

            audio_sample <= 0;
            sample_valid <= 0;

        end else begin

            sample_valid <= 0;

            case (state)

                IDLE: begin

                    if (sample_en) begin
                        valid_mask <= 0;
                        state <= WAIT_VALID;
                    end

                end

                WAIT_VALID: begin

                    if (kick_valid)
                        kick_q <= kick_sample;

                    if (snare_valid)
                        snare_q <= snare_sample;

                    if (hihat_valid)
                        hihat_q <= hihat_sample;

                    valid_mask <=
                        valid_mask | incoming_valid;

                    // Wait for all three engines
                    if ((valid_mask | incoming_valid)
                        == 3'b111)
                        state <= MIX;

                end

                MIX: begin

                    mix_q <= scaled_sum;
                    state <= OUTPUT_SAMPLE;

                end

                OUTPUT_SAMPLE: begin

                    // Saturation protection
                    if (mix_q > 18'sd16383)
                        audio_sample <= 16'sd16383;

                    else if (mix_q < -18'sd16384)
                        audio_sample <= -16'sd16384;

                    else
                        audio_sample <= mix_q[15:0];

                    sample_valid <= 1;
                    state <= IDLE;

                end

                default: state <= IDLE;

            endcase
        end
    end

endmodule