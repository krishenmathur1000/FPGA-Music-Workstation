`timescale 1ns / 1ps

module audio_pwm_tb;

    logic clk = 0;
    logic rst;
    logic signed [15:0] audio_sample;
    logic pwm_out;

    audio_pwm dut (
        .clk(clk),
        .rst(rst),
        .audio_sample(audio_sample),
        .pwm_out(pwm_out)
    );

    always #5 clk = ~clk;

    task automatic check_pwm(
        input logic signed [15:0] sample,
        input integer expected_high
    );

        integer high_count;

        @(negedge clk);
        audio_sample = sample;
        high_count = 0;

        // Wait for the next PWM period
        @(posedge clk);
        while (dut.pwm_counter != 10'd1023)
            @(posedge clk);

        // Measure one complete PWM period
        repeat (1024) begin
            @(negedge clk);
            if (pwm_out)
                high_count++;
        end

        if (high_count != expected_high)
            $fatal(1, "FAIL: Sample=%0d High=%0d Expected=%0d",
                   sample, high_count, expected_high);
        else
            $display("PASS: Sample=%0d High=%0d",
                     sample, high_count);

    endtask

    initial begin
        rst = 1;
        audio_sample = 0;

        #20;
        rst = 0;

        check_pwm(-32768, 0);
        check_pwm(-16384, 256);
        check_pwm(0, 512);
        check_pwm(16384, 768);
        check_pwm(32767, 1023);

        $display("ALL PWM TESTS PASSED");
        $finish;
    end

endmodule
