module audio_pwm (
    input logic clk,
    input logic rst,
    input logic signed [15:0] audio_sample,
    output logic pwm_out
);

    logic [15:0] unsigned_sample;
    logic [9:0] pwm_counter;
    logic [9:0] duty_cycle;

    assign unsigned_sample = audio_sample + 16'h8000;

    always_ff @(posedge clk) begin
        if (rst) begin
            pwm_counter <= 10'd0;
            duty_cycle <= 10'd512;
        end
        else begin
            pwm_counter <= pwm_counter + 1'b1;

            if (pwm_counter == 10'd1023)
                duty_cycle <= unsigned_sample[15:6];
        end
    end

    assign pwm_out = pwm_counter < duty_cycle;
endmodule