// mb_block_sim.sv  -- SIMULATION ONLY, do not add to synthesis.
// Port-compatible stand-in for the mb_block block design (bd/mb_block.tcl):
// no MicroBlaze, no USB. The testbench writes kc0 / kc1 directly, the way
// lw_usb_main.c writes the two keycode GPIO channels.
module mb_block (
    input  logic        clk_100MHz,
    input  logic        reset_rtl_0,
    input  logic [0:0]  gpio_usb_int_tri_i,
    output logic [0:0]  gpio_usb_rst_tri_o,
    output logic [31:0] gpio_usb_keycode_0_tri_o,
    output logic [31:0] gpio_usb_keycode_1_tri_o,
    input  logic        usb_spi_miso,
    output logic        usb_spi_mosi,
    output logic        usb_spi_sclk,
    output logic [0:0]  usb_spi_ss,
    input  logic        uart_rtl_0_rxd,
    output logic        uart_rtl_0_txd
);
    logic [31:0] kc0 = '0, kc1 = '0;      // set by the testbench

    assign gpio_usb_keycode_0_tri_o = kc0;
    assign gpio_usb_keycode_1_tri_o = kc1;
    assign gpio_usb_rst_tri_o       = 1'b0;
    assign usb_spi_mosi             = 1'b0;
    assign usb_spi_sclk             = 1'b0;
    assign usb_spi_ss               = 1'b1;
    assign uart_rtl_0_txd           = 1'b1;
endmodule
