`timescale 1ns/1ps

module waveform_generator_tb;

    logic [31:0] phase;
    logic [1:0] waveform_sel;
    logic signed [15:0] sample;

    waveform_generator dut(
        .phase(phase),
        .waveform_sel(waveform_sel),
        .sample(sample)
    );

    initial begin
        phase = 0;
        waveform_sel = 0;

        //for testing sine wave functionality
        waveform_sel = 2'b00;
        repeat (512) begin
            #10;
            phase = phase + 32'h01000000;
        end

        //for testing square wave functionality
        phase = 0;
        waveform_sel = 2'b01;
        repeat(512) begin
            #10;
            phase = phase + 32'h01000000;
        end

        //for testing triangle wave functionality
        phase = 0;
        waveform_sel = 2'b10;
        repeat(512) begin
            #10;
            phase = phase + 32'h01000000;
        end

        //for testing sawtooth wave functionality
        phase = 0;
        waveform_sel = 2'b11;
        repeat(512) begin
            #10;
            phase = phase + 32'h01000000;
        end

        #10;
        $finish;
    end



endmodule
