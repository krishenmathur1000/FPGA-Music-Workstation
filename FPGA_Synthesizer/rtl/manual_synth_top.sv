module manual_synth_top (
    input logic clk,
    input logic rst,
    input logic [15:0] sw,

    output logic sample_en,
    output logic signed [15:0] audio_sample,
    output logic pwm_out
);

logic [6:0] note_sel;
logic [1:0] waveform_sel;
logic [31:0] phase_inc;

logic signed [15:0] voice1_sample;
logic signed [15:0] voice2_sample;

(* ASYNC_REG = "TRUE" *)
logic [1:0] gate_meta, gate_sync;

always_ff @(posedge clk) begin
    if (rst) begin
        gate_meta <= 0;
        gate_sync <= 0;
    end
    else begin
        gate_meta <= sw[10:9];
        gate_sync <= gate_meta;
    end
end

manual_controls controls (
    .clk(clk),
    .rst(rst),
    .sw(sw),
    .note_sel(note_sel),
    .waveform_sel(waveform_sel)
);

note_lut notes (
    .note_sel(note_sel),
    .phase_inc(phase_inc)
);

synth_top synth (
    .clk (clk),
    .rst (rst),

    .gate1(gate_sync[0]),
    .phase_inc1(phase_inc),
    .waveform_sel1(waveform_sel),

    .gate2(gate_sync[1]),
    .phase_inc2(phase_inc << 1),
    .waveform_sel2(waveform_sel),


    .sample_en(sample_en),
    .voice1_sample(voice1_sample),
    .voice2_sample(voice2_sample),
    .mixed_sample(audio_sample)
);

audio_pwm pwm_inst(
    .clk(clk),
    .rst(rst),
    .audio_sample(audio_sample),
    .pwm_out(pwm_out)
);

endmodule