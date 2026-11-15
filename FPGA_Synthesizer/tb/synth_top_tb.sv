
`timescale 1ns / 1ps

module synth_top_tb;

    logic clk = 0;
    logic rst;
    logic gate1, gate2;
    logic [31:0] phase_inc1, phase_inc2;
    logic [1:0] waveform_sel1, waveform_sel2;

    logic sample_en;
    logic signed [15:0] voice1_sample;
    logic signed [15:0] voice2_sample;
    logic signed [15:0] mixed_sample;

    synth_top #(
        .CYCLES_PER_SAMPLE(4)
    ) dut (
        .clk(clk),
        .rst(rst),
        .gate1(gate1),
        .gate2(gate2),
        .phase_inc1(phase_inc1),
        .phase_inc2(phase_inc2),
        .waveform_sel1(waveform_sel1),
        .waveform_sel2(waveform_sel2),
        .sample_en(sample_en),
        .voice1_sample(voice1_sample),
        .voice2_sample(voice2_sample),
        .mixed_sample(mixed_sample)
    );

    always #5 clk = ~clk;

    // Verify amplitude scaling and mixing
    task automatic check_audio;
        int signed raw1, raw2;
        int signed gain1, gain2;
        int signed expected1, expected2;
        int signed expected_mix;

        raw1 = dut.voice1_inst.dds_sample;
        raw2 = dut.voice2_inst.dds_sample;

        gain1 = dut.voice1_inst.gain;
        gain2 = dut.voice2_inst.gain;

        expected1 = (raw1 * gain1) >>> 15;
        expected2 = (raw2 * gain2) >>> 15;

        expected_mix = expected1 + expected2;

        if (expected_mix > 32767)
            expected_mix = 32767;
        else if (expected_mix < -32768)
            expected_mix = -32768;

        if (voice1_sample !== expected1[15:0])
            $fatal(1, "Voice 1 scaling failed");

        if (voice2_sample !== expected2[15:0])
            $fatal(1, "Voice 2 scaling failed");

        if (mixed_sample !== expected_mix[15:0])
            $fatal(1, "Mixer output failed");
    endtask

    // Advance by N audio samples
    task automatic advance(input integer n);
        repeat (n) begin
            @(posedge clk);
            while (sample_en !== 1'b1)
                @(posedge clk);

            @(posedge clk);
            #1;
            check_audio();
        end
    endtask

    // Verify both ADSR gains
    task automatic check_gains(
        input integer g1,
        input integer g2
    );
        if (dut.voice1_inst.gain !== g1[15:0] ||
            dut.voice2_inst.gain !== g2[15:0])
            $fatal(1, "ADSR gain mismatch");

        $display("PASS: Gain1 = %0d, Gain2 = %0d",
                 g1, g2);
    endtask

    initial begin
        rst = 1;
        gate1 = 0;
        gate2 = 0;

        phase_inc1 = 32'd37795712;
        phase_inc2 = 32'd75591424;

        waveform_sel1 = 2'b00; // Sine
        waveform_sel2 = 2'b01; // Square

        #20;
        rst = 0;

        // Test 1: Voice 1 only
        gate1 = 1;

        advance(1);
        advance(512);
        check_gains(32768, 0);

        advance(1024);
        check_gains(16384, 0);

        // Test 2: Activate voice 2
        gate2 = 1;

        advance(1);
        advance(512);
        check_gains(16384, 32768);

        advance(1024);
        check_gains(16384, 16384);

        // Test 3: Release voice 1
        gate1 = 0;

        advance(1);
        advance(1024);
        check_gains(0, 16384);

        // Test 4: Release voice 2
        gate2 = 0;

        advance(1);
        advance(1024);
        check_gains(0, 0);

        // Test 5: Reset during attack
        gate1 = 1;
        advance(100);

        rst = 1;
        @(posedge clk);
        #1;

        check_gains(0, 0);
        check_audio();

        $display("ALL SYNTHESIZER TESTS PASSED");
        $finish;
    end

    // Simulation timeout
    initial begin
        #1000000;
        $fatal(1, "Simulation timeout");
    end

endmodule
