module sample_enable_generator#(
    parameter integer CYCLES_PER_SAMPLE = 2000
)(
    input logic clk,
    input logic rst,
    output logic sample_en
);

localparam integer COUNTER_WIDTH = 
    (CYCLES_PER_SAMPLE > 1) ? 
    $clog2(CYCLES_PER_SAMPLE) : 1;

logic [COUNTER_WIDTH - 1:0] counter;

assign sample_en = !rst && (counter == CYCLES_PER_SAMPLE - 1);

always_ff @(posedge clk) begin
    if(rst)
        counter <= 0;
    else if (sample_en)
        counter <= 0;
    else
        counter <= counter + 1'b1;
end

endmodule



