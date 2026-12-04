// piano_envelope_demo_tb.sv
// Listening demo, not a pass/fail test. Runs four real piano_envelope
// instances (default parameters) and multiplies each harmonic gain by a
// sine computed here, then writes one 16-bit sample per line at 50 kHz.
// tb/samples_to_wav.py turns that into a .wav.
//
// The oscillator part is a STAND-IN for Krishen's additive generator:
// fixed harmonic weights (1, .55, .35, .22, .14, .09) and a small
// inharmonicity (f_h = h f sqrt(1 + B h^2), B = 0.0004). Only the
// envelope is the real RTL.
//
// Score (about 11 s):
//   0.0  C4 D4 E4 F4 G4, 0.4 s each           single notes, key-up release
//   2.2  C3 + E4 + G4 + C5 chord, held 3 s     long decay, harmonics darken
//   5.6  A4 struck 4 times, 0.25 s apart       retrigger on one voice
//   6.8  A1 held 4 s                           low note rings long
//
// Usage:  vvp sim +out=demo.txt ; python3 tb/samples_to_wav.py demo.txt demo.wav
`timescale 1ns/1ps

module piano_envelope_demo_tb;

    localparam integer FS     = 50_000;
    localparam integer CYC    = 32;            // clocks per sample (sim only)
    localparam integer NV     = 4;
    localparam integer TOTAL  = 11 * FS;

    logic clk = 0;
    always #5 clk = ~clk;

    logic             rst = 1, sample_en = 0;
    logic [NV-1:0]    gate = '0;
    logic [6:0]       note [0:NV-1];
    logic [5:0][15:0] gain [0:NV-1];

    for (genvar v = 0; v < NV; v++) begin : voice
        piano_envelope #(.SAMPLE_HZ(FS)) env (
            .clk(clk), .rst(rst), .sample_en(sample_en), .gate(gate[v]),
            .strike(1'b0), .sustain(1'b0), .note_sel(note[v]),
            .gain(gain[v]), .gain_valid(), .active(), .stage(), .level()
        );
    end

    // ---------------- score: (time s, voice, note, on) ----------------
    localparam integer NE = 26;
    real    ev_t [0:NE-1];
    integer ev_v [0:NE-1], ev_n [0:NE-1], ev_on [0:NE-1];
    integer ne = 0;

    task automatic ev(input real t, input integer v, input integer n, input integer on);
        ev_t[ne] = t; ev_v[ne] = v; ev_n[ne] = n; ev_on[ne] = on; ne++;
    endtask

    // note_lut index: A0 = 0, C4 = 39, A4 = 48
    initial begin
        ev(0.0, 0, 39, 1); ev(0.4, 0, 39, 0);   // C4
        ev(0.4, 1, 41, 1); ev(0.8, 1, 41, 0);   // D4
        ev(0.8, 2, 43, 1); ev(1.2, 2, 43, 0);   // E4
        ev(1.2, 3, 44, 1); ev(1.6, 3, 44, 0);   // F4
        ev(1.6, 0, 46, 1); ev(2.0, 0, 46, 0);   // G4
        ev(2.2, 0, 27, 1); ev(2.2, 1, 43, 1);   // C3 E4
        ev(2.2, 2, 46, 1); ev(2.2, 3, 51, 1);   // G4 C5
        ev(5.2, 0, 27, 0); ev(5.2, 1, 43, 0);
        ev(5.2, 2, 46, 0); ev(5.2, 3, 51, 0);
        ev(5.6, 0, 48, 1); ev(5.84, 0, 48, 0);  // A4 x4
        ev(5.85, 0, 48, 1); ev(6.09, 0, 48, 0);
        ev(6.1, 0, 48, 1); ev(6.34, 0, 48, 0);
        ev(6.35, 0, 48, 1); ev(6.8, 0, 48, 0);
        // A1 (index 12) on voice 1, released at 10.8 s
    end

    // ---------------- render ----------------
    function automatic real W(input integer h);   // stand-in harmonic weights
        case (h) 0: return 1.0; 1: return 0.55; 2: return 0.35; 3: return 0.22; 4: return 0.14; default: return 0.09; endcase
    endfunction
    localparam real B = 0.0004;
    localparam real PI2 = 6.283185307179586;

    real    phase [0:NV-1][0:5];
    integer fd;
    string  out_path;

    function automatic real note_hz(input integer n);
        return 440.0 * (2.0 ** ((real'(n) - 48.0) / 12.0));
    endfunction

    initial begin
        real s, f, t;
        integer x, k;
        if (!$value$plusargs("out=%s", out_path)) out_path = "demo.txt";
        fd = $fopen(out_path, "w");
        for (int v = 0; v < NV; v++) begin
            note[v] = 7'd39;
            for (int h = 0; h < 6; h++) phase[v][h] = 0.0;
        end
        repeat (5) @(posedge clk);
        rst = 0;

        for (int n = 0; n < TOTAL; n++) begin
            t = real'(n) / FS;
            for (k = 0; k < ne; k++)
                if (n == $rtoi(ev_t[k] * FS)) begin
                    note[ev_v[k]] = ev_n[k];
                    gate[ev_v[k]] = ev_on[k][0];
                end
            if (n == $rtoi(6.8 * FS))  begin note[1] = 12; gate[1] = 1; end
            if (n == $rtoi(10.8 * FS)) gate[1] = 0;

            @(posedge clk) sample_en <= 1;
            @(posedge clk) sample_en <= 0;
            repeat (CYC - 2) @(posedge clk);      // gains update 25 clocks after sample_en

            s = 0.0;
            for (int v = 0; v < NV; v++) begin
                f = note_hz(note[v]);
                for (int h = 0; h < 6; h++) begin
                    s += W(h) * (real'(gain[v][h]) / 32768.0) * $sin(phase[v][h]);
                    phase[v][h] += PI2 * f * (h + 1) * $sqrt(1.0 + B * (h + 1) * (h + 1)) / FS;
                    if (phase[v][h] > PI2) phase[v][h] -= PI2;
                end
            end
            x = $rtoi(s * 0.22 * 32767.0);
            if (x > 32767) x = 32767; else if (x < -32768) x = -32768;
            $fwrite(fd, "%0d\n", x);
        end
        $fclose(fd);
        $display("wrote %0d samples to %s", TOTAL, out_path);
        $finish;
    end

endmodule
