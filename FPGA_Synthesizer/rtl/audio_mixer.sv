module audio_mixer(
    input logic signed [15:0] voice1_sample,
    input logic signed [15:0] voice2_sample,
    output logic signed [15:0] mixed_sample
);

    logic signed [16:0] sum;

    assign sum = $signed ({voice1_sample[15], voice1_sample})
               + $signed ({voice2_sample[15], voice2_sample});

    always_comb begin
        if (sum > 17'sd32767)
            mixed_sample = 16'sh7FFF;

        else if (sum < -17'sd32768)
            mixed_sample = 16'sh8000;
            
        else
            mixed_sample = sum[15:0];
    end

endmodule