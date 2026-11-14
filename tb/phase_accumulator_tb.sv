`timescale 1ns / 1ps

module phase_accumulator_tb;

logic clk = 0;
logic rst;
logic sample_en;
logic [31:0] phase_inc;
logic [31:0] phase;

phase_accumulator dut(
    .clk(clk),
    .rst(rst),
    .sample_en(sample_en),
    .phase_inc(phase_inc),
    .phase(phase)
);

always #5 clk = ~clk;

initial begin
    rst = 1;
    sample_en = 0;
    phase_inc = 32'h40000000;

    #20;
    rst = 0;
    sample_en = 1;

    #70;
    sample_en = 0;

    #40;
    rst = 1;

    #20;
    $finish;

end


endmodule
