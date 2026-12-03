
module dds_oscillator(
    input logic clk,
    input logic rst,
    input logic sample_en,
    input logic [31:0] phase_inc,
    input logic [1:0] waveform_sel,
    input logic [6:0] note_sel,
    output logic signed [15:0] audio_sample,
    output logic sample_valid
);

    logic [31:0] phase;
    logic signed [15:0] basic_sample;
    logic signed [15:0] basic_reg;
    logic signed [15:0] dpw_sample;
    logic [1:0] waveform_reg;
    logic [4:0] delay_count;

    phase_accumulator phase_inst (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .phase_inc(phase_inc),
        .phase(phase)
    );

    waveform_generator waveform_inst (
        .phase(phase),
        .waveform_sel(waveform_sel),
        .sample(basic_sample)
    );

    hybrid_dpw_saw dpw_inst (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .phase(phase),
        .note_sel(note_sel),
        .sample(dpw_sample)
    );

    always_ff @(posedge clk) begin
        if (rst) begin
            delay_count <= 0;
            audio_sample <= 0;
            sample_valid <= 0;
            waveform_reg <= 0;
            basic_reg <= 0;
        end else begin

            sample_valid <= 0;

            if (sample_en) begin
                delay_count <= 5'd24;
                waveform_reg <= waveform_sel;
                basic_reg <= basic_sample;

            end else if (delay_count != 0) begin

                delay_count <= delay_count - 1'b1;

                if (delay_count == 1) begin

                    if (waveform_reg == 2'b11)
                        audio_sample <= dpw_sample;
                    else
                        audio_sample <= basic_reg;

                    sample_valid <= 1;

                end
            end
        end
    end

endmodule
