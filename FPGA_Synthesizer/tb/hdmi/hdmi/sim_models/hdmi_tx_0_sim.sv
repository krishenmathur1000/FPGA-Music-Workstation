// hdmi_tx_0_sim.sv -- SIMULATION ONLY stand-in for the RealDigital hdmi_tx_0
// IP (Lab 7 config). It only has the same ports; testbenches read the RGB and
// sync inputs through hierarchy. TMDS outputs are tied off. Do not add to Vivado.
module hdmi_tx_0 (
    input  logic       pix_clk, pix_clkx5, pix_clk_locked, rst,
    input  logic [3:0] red, green, blue,
    input  logic       hsync, vsync, vde,
    input  logic [3:0] aux0_din, aux1_din, aux2_din,
    input  logic       ade,
    output logic       TMDS_CLK_P, TMDS_CLK_N,
    output logic [2:0] TMDS_DATA_P, TMDS_DATA_N
);
    assign TMDS_CLK_P = 1'b0; assign TMDS_CLK_N = 1'b1;
    assign TMDS_DATA_P = 3'b000; assign TMDS_DATA_N = 3'b111;
endmodule
