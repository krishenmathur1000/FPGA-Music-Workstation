`timescale 1ns / 1ps

module audio_quality_tb;

    logic clk = 0;
    logic rst = 1;
    logic sample_en = 1;

    logic [31:0] phase_inc;
    logic [31:0] phase;
    logic signed [15:0] audio_sample;

    integer file_handle;
    integer i;

    always #5 clk = ~clk;

    dds_oscillator dut(
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .phase_inc(phase_inc),
        .waveform_sel(waveform_sel),
        .audio_sample(audio_sample)
    );

    initial begin
        repeat (3) @(negedge clk);
        rst = 0;

        file_handle = $fopen("saw_samples.txt", "w");

        if (file_handle == 0) 
            $fatal (1, "failed to open the file");

            for (i = 0; i < 4096; i++) begin
                @(posedge clk);
                #1;
                $fdisplay(file_handle, "%0d", audio_sample);

            end

            $fclose(file_handle);

            $display("AUDIo CAPTURED");

            $finish;
            
        end 

endmodule