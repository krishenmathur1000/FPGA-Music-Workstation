module audio_mixer(
    input logic signed [15:0] voice1_sample,
    input logic signed [15:0] voice2_sample,
    output logic signed [15:0] mixed_sample
);

    logic signed [16:0] sum;

    assign sum = $signed ({voice1_sample[15], voice1_sample})
               + $signed ({voice2_sample[15], voice2_sample});

   //averaging the two voices to prevent clipping
    assign mixed_sample = sum >>> 1;

endmodule