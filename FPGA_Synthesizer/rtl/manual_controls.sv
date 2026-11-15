module manual_controls#(
    parameter int STABLE_CYCLES = 1_000_000
) (
    input logic clk,
    input logic rst,
    input logic [15:0] sw,

    output logic [6:0] note_sel,
    output logic [1:0] waveform_sel
);

localparam int COUNTER_WIDTH =
    (STABLE_CYCLES > 1) ? 
    $clog2(STABLE_CYCLES) : 1;

//Now we do a two-stage synchronizer
(* ASYNC_REG = "TRUE" *)
logic [8:0] sw_meta, sw_sync;

logic [8:0] candidate;
logic [8:0] sw_stable;

logic [COUNTER_WIDTH-1:0] count;


//Synchronising

always_ff @(posedge clk) begin
    if (rst) begin
        sw_meta <= 0;
        sw_sync <= 0;
    end
    else begin
        sw_meta <= sw[8:0];
        sw_sync <= sw_meta;
    end
end

//now we handle the debouncing
always_ff @(posedge clk) begin
    if (rst) begin
        candidate <= 0;
        sw_stable <= 0;
        count <= 0;
    end
    else if (sw_sync == sw_stable) begin
        candidate <= sw_sync;
        count <= 0;
    end
    else if(STABLE_CYCLES == 1) begin
        sw_stable <= sw_sync;
        count <= 0;
    end
    else if (sw_sync != candidate) begin
        candidate <= sw_sync;
        count <= 1;
    end
    else if (count == STABLE_CYCLES - 1) begin
        sw_stable <= candidate;
        count <= 0;
    end
    else begin
        count <= count + 1'b1;
    end
end
    
assign note_sel = sw_stable[6:0];
assign waveform_sel = sw_stable[8:7];

endmodule