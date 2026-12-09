// voice_allocator_tb.sv
// Self-checking testbench for voice_allocator (2 voices, GAP = 2).
//
// Monitors (whole run, as the synth sees it: gate sampled on sample_en)
//   - a gate that rises after being high before has been seen low on at
//     least GAP sample_en edges (so every instrument restarts)
//   - note / instrument of a voice only change when its gate rises (release
//     tails never change pitch)
//
// Scenarios (expected notes from 12*octave - 9 + key, C4 = 39)
//   1 reset              both gates low
//   2 one key            one voice, note 39, piano
//   3 second key         other voice
//   4 release            gate drops, note kept for the tail
//   5 third key          goes to the silent voice
//   6 steal              4th key with 2 held: oldest stolen, the lost key
//                        stays silent (no fighting) until released
//   7 re-press           a ringing key re-strikes its own voice
//   8 octave             held note unchanged, new key in the new octave
//   9 drums              octave fixed at 4: A/S -> 39/41, instrument 10
//  10 instrument latch   switching instrument keeps sounding notes
//  11 sustain            key-up keeps the gate; a new key takes the
//                        sustained voice before a held one; pedal up stops
//                        only the voices whose keys are up
//  12 3-key chord        settles to 2 voices and stays put
//  13 reset mid-note
`timescale 1ns/1ps

module voice_allocator_tb;

    localparam integer NV  = 2;
    localparam integer GAP = 2;
    localparam integer CYC = 8;               // clocks per sample (sim only)

    logic clk = 0;
    always #5 clk = ~clk;

    logic                rst = 1, sample_en = 0;
    logic [16:0]         note_keys = '0;
    logic [2:0]          octave = 3'd4;
    logic [1:0]          instrument = 2'b00;
    logic                sustain = 0;
    logic [NV-1:0]       gate;
    logic [NV-1:0][6:0]  note;
    logic [NV-1:0][1:0]  voice_instr;

    voice_allocator #(.NV(NV), .GAP(GAP)) dut (.*);

    integer errors = 0;
    task automatic err(input string msg);
        errors++;
        if (errors <= 25) $display("ERROR @%0t: %s", $time, msg);
    endtask
    task automatic expect_eq(input string what, input integer got, input integer exp);
        if (got !== exp) err($sformatf("%s = %0d, expected %0d", what, got, exp));
        else             $display("  ok  %-40s = %0d", what, got);
    endtask

    // ---------------- sample_en ----------------
    integer cnt = 0;
    always @(posedge clk) begin
        if (cnt == CYC - 1) begin cnt <= 0; sample_en <= 1; end
        else begin cnt <= cnt + 1; sample_en <= 0; end
    end

    task automatic samples(input integer n);
        repeat (n) begin
            @(posedge clk);
            while (!sample_en) @(posedge clk);
        end
        repeat (2) @(posedge clk);
        @(negedge clk);
    endtask

    // ---------------- monitors ----------------
    integer          low_run [0:NV-1];
    integer          rises   [0:NV-1];
    logic [NV-1:0]   gate_q;
    logic [6:0]      note_q  [0:NV-1];
    logic [1:0]      instr_q [0:NV-1];
    logic            ever_high [0:NV-1];

    initial for (int v = 0; v < NV; v++) begin
        low_run[v] = 0; rises[v] = 0; ever_high[v] = 0;
    end

    // what the synth sees: gate at each sample_en edge
    always @(posedge clk) if (!rst && sample_en) begin
        for (int v = 0; v < NV; v++) begin
            if (!gate[v]) low_run[v]++;
            else begin
                if (low_run[v] > 0) begin
                    if (ever_high[v] && low_run[v] < GAP)
                        err($sformatf("voice %0d restarted after only %0d low samples", v, low_run[v]));
                    rises[v]++;
                end
                low_run[v] = 0;
                ever_high[v] = 1;
            end
        end
    end

    // note / instrument only change when the gate rises
    always @(posedge clk) begin
        if (!rst)
            for (int v = 0; v < NV; v++)
                if ((note[v] !== note_q[v] || voice_instr[v] !== instr_q[v]) && !(gate[v] && !gate_q[v]))
                    err($sformatf("voice %0d note/instrument changed without a gate rise (%0d -> %0d)",
                                  v, note_q[v], note[v]));
        gate_q <= gate;
        for (int v = 0; v < NV; v++) begin note_q[v] <= note[v]; instr_q[v] <= voice_instr[v]; end
    end

    // ---------------- helpers ----------------
    function automatic integer nidx(input integer oct, input integer k);
        return 12 * oct - 9 + k;
    endfunction

    // voice sounding note n (gate high), or -1
    function automatic integer voice_of(input integer n);
        for (int v = 0; v < NV; v++) if (gate[v] && note[v] == n) return v;
        return -1;
    endfunction

    task automatic expect_playing(input string what, input integer n);
        if (voice_of(n) < 0) err($sformatf("%s: note %0d not playing (gates %b, notes %0d %0d)", what, n, gate, note[0], note[1]));
        else $display("  ok  %-40s on voice %0d", what, voice_of(n));
    endtask

    task automatic expect_silent(input string what, input integer n);
        if (voice_of(n) >= 0) err($sformatf("%s: note %0d is playing", what, n));
        else $display("  ok  %-40s silent", what);
    endtask

    function automatic integer total_rises();
        integer t; t = 0;
        for (int v = 0; v < NV; v++) t += rises[v];
        return t;
    endfunction

    localparam integer A = 0, S = 2, D = 4, G = 7, J = 11;

    // ---------------- stimulus ----------------
    integer va, vb, r0;

    initial begin
        repeat (5) @(posedge clk);
        rst = 0;

        $display("1. reset");
        samples(3);
        expect_eq("gates", gate, 0);

        $display("2. one key");
        note_keys[A] = 1; samples(6);
        expect_playing("A (C4 = 39)", 39);
        va = voice_of(39);
        expect_eq("instrument of that voice", voice_instr[va], 0);
        expect_eq("voices sounding", $countones(gate), 1);

        $display("3. second key");
        note_keys[D] = 1; samples(6);
        expect_playing("D (E4 = 43)", 43);
        if (voice_of(43) == va) err("second key took the busy voice");

        $display("4. release");
        note_keys[A] = 0; samples(4);
        expect_eq("A voice gate", gate[va], 0);
        expect_eq("A voice keeps its note", note[va], 39);
        expect_playing("D still", 43);

        $display("5. third key goes to the silent voice");
        note_keys[G] = 1; samples(6);
        expect_playing("G (46)", 46);
        expect_eq("G is on the free voice", voice_of(46), va);
        expect_playing("D still", 43);

        $display("6. steal");
        note_keys[J] = 1; samples(8);
        expect_playing("J (50)", 50);
        expect_playing("G kept (newer)", 46);
        expect_silent("D stolen (oldest)", 43);
        r0 = total_rises();
        samples(300);
        expect_eq("no gate restarts while 3 keys held", total_rises() - r0, 0);
        expect_silent("D stays silent while held", 43);
        note_keys[D] = 0; samples(5);
        expect_playing("J after D released", 50);
        expect_playing("G after D released", 46);
        note_keys = '0; samples(5);
        expect_eq("all released", gate, 0);
        samples(50);

        $display("7. re-press strikes the same voice");
        note_keys[A] = 1; samples(6); va = voice_of(39);
        note_keys[S] = 1; samples(6); vb = voice_of(41);
        note_keys[S] = 0; samples(20);          // S's voice released first (longest ago)
        note_keys[A] = 0; samples(20);
        r0 = rises[va];
        note_keys[A] = 1; samples(6);
        expect_eq("A re-struck on its own voice", voice_of(39), va);
        expect_eq("its gate rose again", rises[va] - r0, 1);
        note_keys = '0; samples(20);

        $display("8. octave change");
        note_keys[A] = 1; samples(6);
        octave = 3'd5; samples(3);
        note_keys[D] = 1; samples(6);
        expect_playing("held A stays C4 (39)", 39);
        expect_playing("new D is E5 (55)", nidx(5, D));
        note_keys = '0; octave = 3'd4; samples(20);

        $display("9. drums");
        instrument = 2'b10; octave = 3'd6;
        note_keys[A] = 1; samples(6);
        expect_playing("A -> C4 kick (39)", 39);
        expect_eq("instrument drums", voice_instr[voice_of(39)], 2);
        note_keys[A] = 0; note_keys[S] = 1; samples(8);
        expect_playing("S -> D4 snare (41)", 41);
        note_keys = '0; instrument = 2'b00; octave = 3'd4; samples(20);

        $display("10. instrument latched per voice");
        note_keys[A] = 1; samples(6); va = voice_of(39);
        instrument = 2'b01; samples(10);
        expect_eq("sounding voice keeps piano", voice_instr[va], 0);
        note_keys[D] = 1; samples(6);
        expect_eq("new note is guitar", voice_instr[voice_of(43)], 1);
        note_keys = '0; instrument = 2'b00; samples(20);

        $display("11. sustain");
        sustain = 1;
        note_keys[A] = 1; samples(6); va = voice_of(39);
        note_keys[A] = 0; samples(100);
        expect_playing("A sustained after key-up", 39);
        note_keys[D] = 1; samples(6);
        expect_playing("D on the other voice", 43);
        vb = voice_of(43);
        r0 = rises[vb];
        note_keys[G] = 1; samples(8);
        expect_playing("G takes the sustained voice", 46);
        expect_eq("G is on A's voice", voice_of(46), va);
        expect_eq("held D not interrupted", rises[vb] - r0, 0);
        note_keys[G] = 0; samples(5);
        expect_playing("G sustained", 46);
        sustain = 0; samples(5);
        expect_silent("G off when pedal released", 46);
        expect_playing("D still held", 43);
        note_keys = '0; samples(20);

        $display("12. three-key chord at once");
        r0 = total_rises();
        note_keys[A] = 1; note_keys[D] = 1; note_keys[G] = 1;
        samples(50);
        expect_eq("voices sounding", $countones(gate), 2);
        if (total_rises() - r0 > 3) err($sformatf("%0d gate rises for a 3-key chord", total_rises() - r0));
        else $display("  ok  %0d gate rises to settle", total_rises() - r0);
        r0 = total_rises();
        samples(500);
        expect_eq("no changes while chord held", total_rises() - r0, 0);
        note_keys = '0; samples(20);

        $display("13. reset mid-note");
        note_keys[A] = 1; samples(6);
        rst = 1; repeat (3) @(posedge clk); rst = 0;
        note_keys = '0;
        samples(3);
        expect_eq("gates after reset", gate, 0);

        if (errors == 0) $display("VOICE_ALLOCATOR_TB PASSED");
        else             $display("VOICE_ALLOCATOR_TB FAILED with %0d errors", errors);
        $finish;
    end

endmodule
