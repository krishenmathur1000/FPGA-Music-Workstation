// voice_allocator.sv
// Gives held keys (from key_mapper) to the NV synth voices.
//
// Runs once per sample_en (the synth's 50 kHz strobe, so gates change on
// the same edges the voices sample them). Each step does either the
// releases or one new key, never both, so the rules below never conflict.
//
// Rules
//   new key         goes to, in order of preference:
//                     1. a voice not held whose last note is this same key
//                        (re-pressing a ringing key re-strikes that voice)
//                     2. a silent voice (gate low), released longest ago
//                     3. a voice ringing only because of sustain, oldest
//                     4. the held voice pressed longest ago (stolen); the
//                        key it loses is ignored until it is released, so
//                        a big chord never makes voices fight
//   key released    gate drops, the voice keeps its note and instrument so
//                   the release tail sounds right; with sustain held the
//                   gate stays up until sustain is released
//   retrigger gap   a gate that has to restart (steal, sustained voice,
//                   re-press) is held low for GAP samples first, and a new
//                   note only reaches note[] when its gate rises. Piano
//                   restarts on a rising gate only; guitar and drums also
//                   restart on a note change. With the gap all of them
//                   restart the same way, and no tail ever changes pitch.
//   note            C<octave> + key index (note_lut index, C4 = 39); in
//                   drum mode the octave is fixed at 4, so A/S/D give
//                   C4/D4/E4 = kick/snare/hi-hat
//   instrument      latched per voice when its note starts: switching
//                   instrument doesn't change notes already sounding
//
// Outputs go straight to synth_top: gate[v], note[v] (and note_lut(note[v])
// for phase_inc), voice_instr[v] -> waveform_sel.
module voice_allocator #(
    parameter integer NV  = 2,
    parameter integer GAP = 2               // samples a restarting gate stays low
)(
    input  logic                clk,
    input  logic                rst,         // active-high, sync to clk
    input  logic                sample_en,

    input  logic [16:0]         note_keys,   // from key_mapper
    input  logic [2:0]          octave,
    input  logic [1:0]          instrument,
    input  logic                sustain,

    output logic [NV-1:0]       gate,
    output logic [NV-1:0][6:0]  note,
    output logic [NV-1:0][1:0]  voice_instr
);

    localparam logic [1:0]  DRUMS   = 2'b10;
    localparam integer      AGE_W   = 20;   // ~21 s at 50 kHz before saturating
    localparam integer      CNT_W   = $clog2(GAP + 1) + 1;

    // ---------------- per-voice state ----------------
    logic [NV-1:0]             held;        // a key is assigned (pending or sounding)
    logic [NV-1:0]             pend;        // waiting for the gap before gate rises
    logic [NV-1:0][4:0]        key;
    logic [NV-1:0][6:0]        pend_note;
    logic [NV-1:0][1:0]        pend_instr;
    logic [NV-1:0][AGE_W-1:0]  age;         // samples since gate last changed
    logic [NV-1:0][CNT_W-1:0]  low_cnt;     // samples with gate low (saturates)
    logic [16:0]               dropped;     // keys that lost their voice

    // ---------------- this step's decisions ----------------
    logic [NV-1:0] rel, off;
    logic          any_event;
    logic [16:0]   assigned, new_keys;
    logic          have_new;
    logic [4:0]    k_new;
    logic [6:0]    n_new;
    logic [2:0]    oct_eff;

    always_comb begin
        rel = '0; off = '0; assigned = '0;
        for (int v = 0; v < NV; v++) begin
            rel[v] = held[v] && !note_keys[key[v]];
            off[v] = gate[v] && !held[v] && !pend[v] && !sustain;
            if (held[v]) assigned[key[v]] = 1'b1;
        end
        any_event = (rel != 0) || (off != 0);

        new_keys = note_keys & ~assigned & ~dropped;
        have_new = (new_keys != 0);
        k_new    = '0;
        for (int i = 16; i >= 0; i--) if (new_keys[i]) k_new = 5'(i);   // lowest set bit

        oct_eff = (instrument == DRUMS) ? 3'd4 : octave;
        n_new   = 7'(12 * oct_eff - 9 + k_new);
    end

    // pick the voice for the new key
    logic [$clog2(NV > 1 ? NV : 2)-1:0] choice;
    logic                               stealing;

    always_comb begin
        logic found;
        logic [AGE_W-1:0] best;
        found = 1'b0; best = '0; choice = '0; stealing = 1'b0;

        // 1. same key, same note, same instrument, not held
        for (int v = 0; v < NV; v++)
            if (!found && !held[v] && key[v] == k_new && note[v] == n_new && voice_instr[v] == instrument) begin
                found = 1'b1; choice = v;
            end
        // 2. silent voice, released longest ago
        if (!found)
            for (int v = 0; v < NV; v++)
                if (!held[v] && !gate[v] && (!found || age[v] > best)) begin
                    found = 1'b1; choice = v; best = age[v];
                end
        // 3. voice held up only by sustain, oldest
        if (!found)
            for (int v = 0; v < NV; v++)
                if (!held[v] && gate[v] && (!found || age[v] > best)) begin
                    found = 1'b1; choice = v; best = age[v];
                end
        // 4. steal the oldest held voice
        if (!found)
            for (int v = 0; v < NV; v++)
                if (held[v] && (!found || age[v] > best)) begin
                    found = 1'b1; choice = v; best = age[v]; stealing = 1'b1;
                end
    end

    // ---------------- update, once per sample ----------------
    always_ff @(posedge clk) begin
        if (rst) begin
            gate        <= '0;
            note        <= '0;
            voice_instr <= '0;
            held        <= '0;
            pend        <= '0;
            key         <= '0;
            pend_note   <= '0;
            pend_instr  <= '0;
            age         <= '0;
            low_cnt     <= '0;
            dropped     <= '0;
        end
        else if (sample_en) begin
            dropped <= dropped & note_keys;          // released keys may be played again

            for (int v = 0; v < NV; v++) begin
                if (age[v] != '1) age[v] <= age[v] + 1'b1;
                if (gate[v])                    low_cnt[v] <= '0;
                else if (low_cnt[v] < GAP)      low_cnt[v] <= low_cnt[v] + 1'b1;

                // a pending note starts once its gate has been low long enough
                if (pend[v] && !gate[v] && low_cnt[v] >= GAP) begin
                    gate[v]        <= 1'b1;
                    note[v]        <= pend_note[v];
                    voice_instr[v] <= pend_instr[v];
                    pend[v]        <= 1'b0;
                    age[v]         <= '0;
                end
            end

            if (any_event) begin
                for (int v = 0; v < NV; v++) begin
                    if (rel[v]) held[v] <= 1'b0;
                    if (off[v]) begin
                        gate[v] <= 1'b0;
                        age[v]  <= '0;
                    end
                end
            end
            else if (have_new) begin
                held[choice]       <= 1'b1;
                key[choice]        <= k_new;
                pend[choice]       <= 1'b1;
                pend_note[choice]  <= n_new;
                pend_instr[choice] <= instrument;
                if (gate[choice]) begin              // must restart: gap first
                    gate[choice]    <= 1'b0;
                    low_cnt[choice] <= '0;
                    age[choice]     <= '0;
                end
                if (stealing) dropped <= (dropped & note_keys) | (17'd1 << key[choice]);
            end
        end
    end

endmodule
