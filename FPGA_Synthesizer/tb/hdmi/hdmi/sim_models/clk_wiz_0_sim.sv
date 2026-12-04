// clk_wiz_0_sim.sv -- SIMULATION ONLY stand-in for the Vivado clk_wiz_0 IP
// (Lab 7 config: 100 MHz in, 25 MHz clk_out1, 125 MHz clk_out2, active-high
// reset, locked). clk_out1 = clk_in1 / 4, locked a few cycles after reset.
// clk_out2 is only used inside hdmi_tx_0, which is not simulated, so it is
// left at 0. Do not add to Vivado.
module clk_wiz_0 (
    input  logic clk_in1,
    input  logic reset,
    output logic clk_out1,
    output logic clk_out2,
    output logic locked
);
    logic [1:0] div = 2'd0;
    logic [3:0] lock_cnt = 4'd0;
    always_ff @(posedge clk_in1) div <= div + 2'd1;
    assign clk_out1 = div[1];
    assign clk_out2 = 1'b0;
    always_ff @(posedge clk_in1 or posedge reset)
        if (reset)              lock_cnt <= 4'd0;
        else if (!lock_cnt[3])  lock_cnt <= lock_cnt + 4'd1;
    assign locked = lock_cnt[3];
endmodule
