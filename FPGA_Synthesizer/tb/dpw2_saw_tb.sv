
`timescale 1ns / 1ps

module dpw2_saw_tb;

    logic clk;
    logic rst;
    logic sample_en;

    logic [31:0] phase_inc;
    logic [31:0] phase;
    logic signed [15:0] dpw_sample;

    integer file_handle;
    integer i;

    initial begin
        clk = 0;
        rst = 1;
        sample_en = 1;
        phase_inc = 32'd687194767; // 8 kHz at 50 kHz Fs
    end

    always #5 clk = ~clk;

    phase_accumulator phase_inst (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .phase_inc(phase_inc),
        .phase(phase)
    );

    dpw2_saw dut (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .phase(phase),
        .sample(dpw_sample)
    );

    initial begin
        repeat (3) @(negedge clk);
        rst = 0;

        file_handle = $fopen("dpw2_samples.txt", "w");

        if (file_handle == 0)
            $fatal(1, "File creation failed");

        for (i = 0; i < 4096; i++) begin
            @(posedge clk);
            #1;

            if ($isunknown(dpw_sample))
                $fatal(1, "Unknown audio sample");

            $fdisplay(file_handle, "%0d", dpw_sample);
        end

        $fclose(file_handle);

        $display("DPW2 CAPTURE COMPLETE");
        $finish;
    end

endmodule
