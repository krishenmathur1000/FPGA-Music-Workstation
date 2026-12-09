// key_mapper_tb.sv
// Self-checking testbench for key_mapper.
//
// The expected layout is built here from the HID rule (letter = 0x04 + its
// position in the alphabet, ';' = 0x33) and the key order "AWSEDFTGYHUJKOLP;",
// not copied from the RTL's case table.
//
// Checks
//   1 reset       octave 4, piano, no keys, sustain off
//   2 layout      each of the 17 note keys alone sets exactly its bit
//   3 chord       six keys at once
//   4 other keys  letters/keys outside the layout do nothing
//   5 rollover    an all-0x01 report keeps the previous state
//   6 torn write  channel 1 updated 20 clocks before channel 2: the half-new
//                 report is never accepted
//   7 octave      X/Z step once per press, hold does not repeat, clamps at
//                 6 and 1, Z+X together does nothing
//   8 instrument  1..4 select 00..11, act on press
//   9 sustain     follows the space bar, together with notes
//  10 latency     accepted within 2 + STABLE_CYCLES + 4 clocks
`timescale 1ns/1ps

module key_mapper_tb;

    localparam integer STABLE = 50;

    logic clk = 0;
    always #5 clk = ~clk;

    logic            rst = 1;
    logic [5:0][7:0] keycodes = '0;
    logic [16:0]     note_keys;
    logic [2:0]      octave;
    logic [1:0]      instrument;
    logic            sustain;

    key_mapper #(.STABLE_CYCLES(STABLE)) dut (.*);

    integer errors = 0;
    task automatic err(input string msg);
        errors++;
        if (errors <= 25) $display("ERROR @%0t: %s", $time, msg);
    endtask
    task automatic expect_eq(input string what, input integer got, input integer exp);
        if (got !== exp) err($sformatf("%s = 0x%0h, expected 0x%0h", what, got, exp));
        else             $display("  ok  %-36s = 0x%0h", what, got);
    endtask

    // ---------------- independent keycode model ----------------
    // the layout string "AWSEDFTGYHUJKOLP;", one character per key index
    // (a function because Icarus can't index a string constant)
    localparam integer NKEYS = 17;
    function automatic byte layout(input integer k);
        case (k)
            0: return "A";  1: return "W";  2: return "S";  3: return "E";
            4: return "D";  5: return "F";  6: return "T";  7: return "G";
            8: return "Y";  9: return "H"; 10: return "U"; 11: return "J";
           12: return "K"; 13: return "O"; 14: return "L"; 15: return "P";
           default: return ";";
        endcase
    endfunction

    function automatic logic [7:0] hid(input byte c);
        if (c >= "A" && c <= "Z") return 8'h04 + (c - "A");
        if (c >= "1" && c <= "9") return 8'h1E + (c - "1");
        if (c == ";") return 8'h33;
        if (c == " ") return 8'h2C;
        return 8'h00;
    endfunction

    // put up to 6 characters in the report (unused slots 0)
    task automatic report(input string keys);
        logic [5:0][7:0] r;
        r = '0;
        for (int i = 0; i < keys.len() && i < 6; i++) r[i] = hid(keys[i]);
        @(negedge clk) keycodes = r;
    endtask

    task automatic settle();
        repeat (STABLE + 8) @(posedge clk);
        @(negedge clk);
    endtask

    function automatic logic [16:0] bits_of(input string keys);
        logic [16:0] b;
        b = '0;
        for (int i = 0; i < keys.len(); i++)
            for (int k = 0; k < NKEYS; k++)
                if (keys[i] == layout(k)) b[k] = 1'b1;
        return b;
    endfunction

    // ---------------- torn-write monitor ----------------
    logic watch_torn = 0;
    always @(posedge clk)
        if (watch_torn && note_keys[7] && note_keys[11])   // G (old) with J (new)
            err("half-updated report was accepted");

    // ---------------- stimulus ----------------
    integer lat;

    initial begin
        repeat (5) @(posedge clk);
        rst = 0;
        @(negedge clk);

        $display("1. reset state");
        expect_eq("octave", octave, 4);
        expect_eq("instrument", instrument, 0);
        expect_eq("note_keys", note_keys, 0);
        expect_eq("sustain", sustain, 0);

        $display("2. layout, one key at a time");
        for (int k = 0; k < NKEYS; k++) begin
            @(negedge clk) keycodes = {40'd0, hid(layout(k))};
            settle();
            if (note_keys !== (17'd1 << k))
                err($sformatf("key '%c' gave 0x%05h, expected bit %0d", layout(k), note_keys, k));
        end
        $display("  ok  all 17 note keys map to their own bit");
        report(""); settle();
        expect_eq("all released", note_keys, 0);

        $display("3. six keys at once");
        report("ADGJL;"); settle();
        expect_eq("note_keys", note_keys, bits_of("ADGJL;"));

        $display("4. keys outside the layout");
        report("BQRVNM"); settle();
        expect_eq("note_keys", note_keys, 0);
        expect_eq("octave unchanged", octave, 4);

        $display("5. rollover report ignored");
        report("ASDF"); settle();
        @(negedge clk) keycodes = {6{8'h01}};
        settle();
        expect_eq("note_keys kept", note_keys, bits_of("ASDF"));

        $display("6. torn GPIO write");
        report("ASDFGH"); settle();
        watch_torn = 1;
        @(negedge clk) keycodes[3:0] = {hid("P"), hid("L"), hid("K"), hid("J")};   // channel 1
        repeat (20) @(posedge clk);
        @(negedge clk) keycodes[5:4] = {hid("O"), hid(";")};                       // channel 2
        settle();
        watch_torn = 0;
        expect_eq("note_keys after both writes", note_keys, bits_of("JKLP;O"));

        $display("7. octave");
        report(""); settle();
        for (int i = 0; i < 3; i++) begin report("X"); settle(); report(""); settle(); end
        expect_eq("X x3 from 4 (clamped)", octave, 6);
        report("X"); repeat (10 * STABLE) @(posedge clk); report(""); settle();
        expect_eq("X held long", octave, 6);
        for (int i = 0; i < 7; i++) begin report("Z"); settle(); report(""); settle(); end
        expect_eq("Z x7 (clamped)", octave, 1);
        report("X"); settle(); report(""); settle();
        expect_eq("X once", octave, 2);
        report("ZX"); settle(); report(""); settle();
        expect_eq("Z+X together", octave, 2);
        report("AX"); settle();
        expect_eq("X with a note held", octave, 3);
        expect_eq("note still held", note_keys, bits_of("A"));
        report(""); settle();

        $display("8. instrument");
        report("3"); settle(); expect_eq("3 -> drums", instrument, 2);
        report(""); settle();
        report("4"); settle(); expect_eq("4 -> synth", instrument, 3);
        report("42"); settle(); expect_eq("2 added while 4 held", instrument, 1);
        report(""); settle();
        report("1"); settle(); expect_eq("1 -> piano", instrument, 0);
        report(""); settle();
        report("2"); settle(); expect_eq("2 -> guitar", instrument, 1);
        report("23"); settle(); expect_eq("3 pressed while 2 held", instrument, 2);
        report(""); settle();
        report("1"); settle(); report(""); settle();

        $display("9. sustain");
        report(" AD"); settle();
        expect_eq("sustain held", sustain, 1);
        expect_eq("notes with sustain", note_keys, bits_of("AD"));
        report("AD"); settle();
        expect_eq("sustain released", sustain, 0);
        report(""); settle();

        $display("10. latency");
        report("H");
        lat = 0;
        while (note_keys == 0 && lat < 10 * STABLE) begin @(posedge clk); lat++; end
        if (lat > STABLE + 6) err($sformatf("latency %0d clocks", lat));
        else $display("  ok  accepted after %0d clocks (limit %0d)", lat, STABLE + 6);

        if (errors == 0) $display("KEY_MAPPER_TB PASSED");
        else             $display("KEY_MAPPER_TB FAILED with %0d errors", errors);
        $finish;
    end

endmodule
