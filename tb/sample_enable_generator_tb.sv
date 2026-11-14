`timescale 1ns / 1ps

module sample_enable_generator_tb;

    logic clk = 0;
    logic rst = 1;
    logic sample_en;

    always #5 clk = ~clk;

    sample_enable_generator #(
        .CYCLES_PER_SAMPLE(4)

    ) dut (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en)
    );

    initial begin
        repeat (2) @(negedge clk);
        rst = 0;

        //making sure there is a pulse every 4 clock cycles
        for (int i = 1; i <= 20; i++) begin
            @(posedge clk);

            if(sample_en !== (i % 4 == 0))
              $fatal(1, "Failed at cycle %0d", i);
        end

        @(negedge clk);
        rst = 1;

        repeat(2) @(posedge clk);

        if(sample_en !== 0)
            $fatal(1, "Failed after reset");

        $display("All tests passed!!");
        $finish;
    end
        

endmodule
