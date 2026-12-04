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

    // Existing DDS and ADSR datapath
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

    logic piano_mode;
    logic piano_mode_q;
    logic output_piano;

    assign piano_mode = (waveform_sel == 2'b00);

    always_ff @(posedge clk) begin
        if (rst)
            piano_mode_q <= 1'b0;
        else if (sample_en)
            piano_mode_q <= piano_mode;
    end

    // Existing waveform generator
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

    // Existing ADSR envelope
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

    // New additive piano voice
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

    // Switch output only when selected data is valid
    always_ff @(posedge clk) begin
        if (rst)
            output_piano <= 1'b0;
        else if (piano_mode_q && piano_valid)
            output_piano <= 1'b1;
        else if (!piano_mode_q && sample_valid)
            output_piano <= 1'b0;
    end

    // Select instrument output
    assign audio_sample = output_piano
                        ? piano_sample
                        : (product >>> 15);

endmodule