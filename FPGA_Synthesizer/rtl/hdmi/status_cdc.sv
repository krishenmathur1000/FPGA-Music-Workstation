// status_cdc.sv
// Moves a multi-bit, slowly changing status bus from the system clock
// domain to another clock domain with a toggle request/acknowledge
// handshake. All bits of one update arrive together, which per-bit
// synchronizers can't guarantee.
//
// Sender (src_clk):
//   when idle (ack == req) : hold <= src_data, req <= ~req
// Receiver (dst_clk):
//   req synchronized (2FF), edge detected -> dst_data <= hold
//   (hold has been stable for >= 2 dst clocks by then)
//   ack = synchronized-req level, sent back through a 2FF sync
//
// Latency is a few clocks of each domain. Updates are continuous, so
// dst_data follows src_data within one handshake round trip.
module status_cdc #(
    parameter integer WIDTH = 11
)(
    input  logic             src_clk,
    input  logic             src_rst,
    input  logic [WIDTH-1:0] src_data,

    input  logic             dst_clk,
    input  logic             dst_rst,
    output logic [WIDTH-1:0] dst_data
);

    // ---------------- source side ----------------
    logic             req;
    logic [WIDTH-1:0] hold;
    logic             ack_sync;

    always_ff @(posedge src_clk) begin
        if (src_rst) begin
            req  <= 1'b0;
            hold <= '0;
        end
        else if (ack_sync == req) begin
            hold <= src_data;
            req  <= ~req;
        end
    end

    // ---------------- destination side ----------------
    logic req_sync, req_seen;

    sync_2ff u_sync_req (.clk(dst_clk), .d_async(req), .q(req_sync));

    always_ff @(posedge dst_clk) begin
        if (dst_rst) begin
            req_seen <= 1'b0;
            dst_data <= '0;
        end
        else begin
            req_seen <= req_sync;
            if (req_sync != req_seen)
                dst_data <= hold;        // hold is stable while req is in flight
        end
    end

    // ack = level of the request the destination has taken
    sync_2ff u_sync_ack (.clk(src_clk), .d_async(req_seen), .q(ack_sync));

endmodule
