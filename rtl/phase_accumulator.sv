module phase_accumulator(
    input logic clk,
    input logic rst,
    input logic sample_en,
    input logic [31:0] phase_inc,
    output logic [31:0] phase
);  

always_ff @(posedge clk) begin
    if(rst) 
        phase <= 32'd0;
     else if(sample_en) 
        phase <= phase + phase_inc;
    
end

endmodule
