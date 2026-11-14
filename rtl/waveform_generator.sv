module waveform_generator(
    input logic [31:0] phase,
    input logic [1:0] waveform_sel,
    output logic signed [15:0] sample
);

logic [15:0] triangle_unsigned;
logic signed [15:0] sine_sample;

sine_lut sine_inst (
    .address(phase[31:24]),
    .sample(sine_sample)
);

always_comb begin
    if (phase[31] == 1'b0)
    triangle_unsigned = phase[30:15];
    else
        triangle_unsigned = ~phase[30:15];

        case (waveform_sel)
        2'b00: sample = sine_sample; //for sine wave
        2'b01: sample = phase[31] ? 16'sh8000 : 16'sh7FFF; //for square wave
        2'b10: sample = $signed(triangle_unsigned ^ 16'h8000); //for triangle wave
        2'b11: sample = $signed (phase [31:16] ^ 16'h8000); //for sawtooth wave
        default:sample = 16'sd0; //for default case

        endcase

    end

endmodule

    
