// waveform_buffer.sv
// Simple dual-port, dual-clock RAM used to move captured audio samples from
// the 100 MHz system domain to the pixel domain.
//
//   write port: wr_clk (system clock), synchronous write
//   read port : rd_clk (pixel clock), synchronous read, 1-cycle latency
//
// Each port is clocked only by its own clock, so this is a safe clock-domain
// crossing as long as the reader never reads an address while it is being
// written. waveform_capture guarantees that with its two-bank protocol.
//
// The default 2048 x 16 (= 32 Kb) is written in the form Vivado infers as
// one RAMB36. Address MSB = bank select, lower bits = sample index.
module waveform_buffer #(
    parameter integer ADDR_W = 11,
    parameter integer DATA_W = 16
)(
    // write side (system domain)
    input  logic              wr_clk,
    input  logic              wr_en,
    input  logic [ADDR_W-1:0] wr_addr,
    input  logic [DATA_W-1:0] wr_data,

    // read side (pixel domain)
    input  logic              rd_clk,
    input  logic [ADDR_W-1:0] rd_addr,
    output logic [DATA_W-1:0] rd_data
);

    (* ram_style = "block" *)
    logic [DATA_W-1:0] mem [0:(1<<ADDR_W)-1];

    // Start from silence (all zero), so the screen shows a flat line until
    // the first capture completes. Vivado turns this into BRAM init values.
    initial begin
        for (int i = 0; i < (1<<ADDR_W); i++)
            mem[i] = '0;
        rd_data = '0;
    end

    always_ff @(posedge wr_clk) begin
        if (wr_en)
            mem[wr_addr] <= wr_data;
    end

    always_ff @(posedge rd_clk) begin
        rd_data <= mem[rd_addr];
    end

endmodule
