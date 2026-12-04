// sync_2ff.sv
// Two-flip-flop synchronizer for a single-bit LEVEL signal crossing into
// the clk domain. Not for pulses, and never for multi-bit buses (use a
// handshake for those).
//
// Latency: 2 clk cycles. No reset is needed: a metastable/unknown value
// resolves within two clocks, and the signals we pass are levels.
module sync_2ff #(
    parameter logic INIT = 1'b0
)(
    input  logic clk,
    input  logic d_async,
    output logic q
);

    (* ASYNC_REG = "TRUE" *) logic meta = INIT;
    (* ASYNC_REG = "TRUE" *) logic sync = INIT;

    always_ff @(posedge clk) begin
        meta <= d_async;
        sync <= meta;
    end

    assign q = sync;

endmodule
