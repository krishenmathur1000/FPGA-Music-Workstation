module synth_voice (
    input logic clk,
    input logic rst,
    input logic sample_en,
    input logic gate,
    input logic [31:0] phase_inc,
    input logic [6:0] note_sel,
    input logic [1:0] waveform_sel,

    output logic signed [15:0] audio_sample
);

    // DDS datapath
    logic signed [15:0] dds_sample;
    logic [15:0] gain;
    logic signed [16:0] signed_gain;
    logic signed [32:0] product;
    logic sample_valid;

    // Piano datapath
    logic signed [15:0] piano_sample;
    logic piano_valid;
    logic piano_active;
    logic [1:0] piano_stage;
    logic [7:0] piano_level;

    // Guitar datapath
    logic signed [15:0] guitar_sample;
    logic guitar_valid;

    // Drum datapath
    logic signed [15:0] drum_sample;
    logic drum_valid;

    // Instrument selection
    logic piano_mode;
    logic guitar_mode;
    logic drum_mode;

    logic [1:0] mode_q;
    logic [1:0] output_mode;

    assign piano_mode  = (waveform_sel == 2'b00);
    assign guitar_mode = (waveform_sel == 2'b01);
    assign drum_mode   = (waveform_sel == 2'b10);

    always_ff @(posedge clk) begin
        if (rst)
            mode_q <= 2'b00;
        else if (sample_en)
            mode_q <= waveform_sel;
    end

    // ==============================
    // DDS synthesis
    // ==============================

    dds_oscillator dds_inst (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .phase_inc(phase_inc),
        .waveform_sel(waveform_sel),
        .note_sel(note_sel),
        .audio_sample(dds_sample),
        .sample_valid(sample_valid)
    );

    adsr_envelope adsr_inst (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .gate(gate),
        .gain(gain)
    );

    assign signed_gain = $signed({1'b0, gain});

    always_ff @(posedge clk) begin
        if (rst)
            product <= 33'sd0;
        else if (sample_valid)
            product <= dds_sample * signed_gain;
    end

    // ==============================
    // Additive piano synthesis
    // ==============================

    piano_voice piano_inst (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .gate(gate & piano_mode),
        .strike(1'b0),
        .sustain(1'b0),
        .note_sel(note_sel),
        .phase_inc(phase_inc),
        .audio_sample(piano_sample),
        .sample_valid(piano_valid),
        .active(piano_active),
        .stage(piano_stage),
        .level(piano_level)
    );

    // ==============================
    // Karplus-Strong guitar
    // ==============================

    guitar_voice guitar_inst (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .gate(gate & guitar_mode),
        .note_sel(note_sel),
        .audio_sample(guitar_sample),
        .sample_valid(guitar_valid)
    );

    // ==============================
    // Percussion synthesis
    // ==============================

    drum_voice drum_inst (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .gate(gate & drum_mode),
        .note_sel(note_sel),
        .audio_sample(drum_sample),
        .sample_valid(drum_valid)
    );

    // ==============================
    // Valid-synchronized selection
    // ==============================

    always_ff @(posedge clk) begin
        if (rst) begin
            output_mode <= 2'b00;
        end else begin

            case (mode_q)

                2'b00:
                    if (piano_valid)
                        output_mode <= 2'b00;

                2'b01:
                    if (guitar_valid)
                        output_mode <= 2'b01;

                2'b10:
                    if (drum_valid)
                        output_mode <= 2'b10;

                2'b11:
                    if (sample_valid)
                        output_mode <= 2'b11;

                default:
                    output_mode <= 2'b00;

            endcase
        end
    end

    // ==============================
    // Instrument output selection
    // and fixed-point gain balancing
    // ==============================
    //
    // Piano:  1.0x gain
    // Guitar: 1.0x gain
    // Drums:  2.0x gain (+6.02 dB)
    // DPW:    0.5x gain (-6.02 dB)
    //
    // Drum voice is bounded to
    // [-16384, 16383], so doubling
    // cannot overflow signed 16-bit.

    always_comb begin

        case (output_mode)

            2'b00:
                audio_sample = piano_sample;

            2'b01:
                audio_sample = guitar_sample;

            2'b10:
                audio_sample = drum_sample <<< 1;

            2'b11:
                audio_sample = product >>> 16;

            default:
                audio_sample = 16'sd0;

        endcase

    end

endmodule