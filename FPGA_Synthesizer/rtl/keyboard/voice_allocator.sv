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
//
// Timing: the inputs are latched at each sample_en, and the decision for
// them (which keys are new or released, which voice gets a new key) is
// worked out over the next 3 clocks in registered stages, then applied at
// the following sample_en. So a key change reaches the synth one sample
// (20 us) later than it would with a one-clock decision, and the longest
// path is one stage instead of the whole chain (which was ~17 ns at 100 MHz).
// The state only changes at sample_en, so every stage sees the same state.
// Needs at least 4 clocks between sample_en strobes (synth_top: 2000).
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

    // ---------------- inputs, latched at sample_en ----------------
    logic [16:0] kq;
    logic [2:0]  octq;
    logic [1:0]  instrq;
    logic        susq;

    // ---------------- stage 1: released / off voices, new keys, note base ----------------
    logic [NV-1:0] rel_c, off_c, rel1, off1;
    logic [16:0]   assigned, new_c, new1;
    logic [6:0]    base_c, base1;
    logic [1:0]    instr1;

    always_comb begin
        rel_c = '0; off_c = '0; assigned = '0;
        for (int v = 0; v < NV; v++) begin
            rel_c[v] = held[v] && !kq[key[v]];
            off_c[v] = gate[v] && !held[v] && !pend[v] && !susq;
            if (held[v]) assigned[key[v]] = 1'b1;
        end
        new_c  = kq & ~assigned & ~dropped;
        base_c = 7'(12 * ((instrq == DRUMS) ? 3'd4 : octq) - 9);
    end

    // ---------------- stage 2: lowest new key and its note ----------------
    logic [NV-1:0] rel2, off2;
    logic          any_event2, have_new2;
    logic [4:0]    k_c, k_new2;
    logic [6:0]    n_new2;
    logic [1:0]    instr2;

    always_comb begin
        k_c = '0;
        for (int i = 16; i >= 0; i--) if (new1[i]) k_c = 5'(i);   // lowest set bit
    end

    // pairwise age order, registered: older2[v*NV+w] = voice v older than w.
    // Precomputed so stage 3 needs no comparator chain.
    logic [NV*NV-1:0] older2;

    // ---------------- stage 3: pick the voice for the new key ----------------
    logic [NV-1:0] rel3, off3;
    logic          any_event3, have_new3;
    logic [4:0]    k_new3;
    logic [6:0]    n_new3;
    logic [1:0]    instr3;
    logic [$clog2(NV > 1 ? NV : 2)-1:0] choice_c, choice;
    logic                               stealing_c, stealing;

    always_ff @(posedge clk) begin
        if (rst) begin
            kq <= '0; octq <= 3'd4; instrq <= '0; susq <= 1'b0;
            rel1 <= '0; off1 <= '0; new1 <= '0; base1 <= '0; instr1 <= '0;
            rel2 <= '0; off2 <= '0; any_event2 <= 1'b0; have_new2 <= 1'b0;
            k_new2 <= '0; n_new2 <= '0; instr2 <= '0; older2 <= '0;
            rel3 <= '0; off3 <= '0; any_event3 <= 1'b0; have_new3 <= 1'b0;
            k_new3 <= '0; n_new3 <= '0; instr3 <= '0; choice <= '0; stealing <= 1'b0;
        end
        else begin
            if (sample_en) begin
                kq <= note_keys; octq <= octave; instrq <= instrument; susq <= sustain;
            end
            rel1 <= rel_c;  off1 <= off_c;  new1 <= new_c;  base1 <= base_c;  instr1 <= instrq;

            for (int v = 0; v < NV; v++)
                for (int w = 0; w < NV; w++)
                    older2[v*NV+w] <= (age[v] > age[w]);
            rel2 <= rel1;   off2 <= off1;   any_event2 <= (rel1 != 0) || (off1 != 0);
            have_new2 <= (new1 != 0);       k_new2 <= k_c;
            n_new2 <= base1 + 7'(k_c);      instr2 <= instr1;

            rel3 <= rel2;   off3 <= off2;   any_event3 <= any_event2;  have_new3 <= have_new2;
            k_new3 <= k_new2;  n_new3 <= n_new2;  instr3 <= instr2;
            choice <= choice_c;  stealing <= stealing_c;
        end
    end

    // Candidate voices for each rule, then the oldest candidate (ties: lowest
    // index, as the original sequential search did). With older2 registered,
    // this is a few LUT levels for any rule.
    logic [NV-1:0] m_same, m_silent, m_sus, m_held;
    logic [NV-1:0] w_silent, w_sus, w_held;

    always_comb begin
        for (int v = 0; v < NV; v++) begin
            m_same[v]   = !held[v] && key[v] == k_new2 && note[v] == n_new2 && voice_instr[v] == instr2;
            m_silent[v] = !held[v] && !gate[v];
            m_sus[v]    = !held[v] &&  gate[v];
            m_held[v]   =  held[v];
        end
        // v wins a rule if it is a candidate and no other candidate beats it:
        // an earlier w beats v unless v is strictly older, a later w beats v
        // only if w is strictly older
        w_silent = m_silent; w_sus = m_sus; w_held = m_held;
        for (int v = 0; v < NV; v++)
            for (int w = 0; w < NV; w++)
                if (w != v) begin
                    if ((w < v) ? !older2[v*NV+w] : older2[w*NV+v]) begin
                        if (m_silent[w]) w_silent[v] = 1'b0;
                        if (m_sus[w])    w_sus[v]    = 1'b0;
                        if (m_held[w])   w_held[v]   = 1'b0;
                    end
                end

        choice_c = '0; stealing_c = 1'b0;
        if (m_same != 0) begin                       // 1. same key re-pressed: lowest such voice
            for (int v = NV - 1; v >= 0; v--) if (m_same[v]) choice_c = v;
        end
        else if (m_silent != 0) begin                // 2. silent voice, released longest ago
            for (int v = 0; v < NV; v++) if (w_silent[v]) choice_c = v;
        end
        else if (m_sus != 0) begin                   // 3. voice held up only by sustain, oldest
            for (int v = 0; v < NV; v++) if (w_sus[v]) choice_c = v;
        end
        else if (m_held != 0) begin                  // 4. steal the oldest held voice
            for (int v = 0; v < NV; v++) if (w_held[v]) choice_c = v;
            stealing_c = 1'b1;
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
            dropped <= dropped & kq;                 // released keys may be played again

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

            if (any_event3) begin
                for (int v = 0; v < NV; v++) begin
                    if (rel3[v]) held[v] <= 1'b0;
                    if (off3[v]) begin
                        gate[v] <= 1'b0;
                        age[v]  <= '0;
                    end
                end
            end
            else if (have_new3) begin
                held[choice]       <= 1'b1;
                key[choice]        <= k_new3;
                pend[choice]       <= 1'b1;
                pend_note[choice]  <= n_new3;
                pend_instr[choice] <= instr3;
                if (gate[choice]) begin              // must restart: gap first
                    gate[choice]    <= 1'b0;
                    low_cnt[choice] <= '0;
                    age[choice]     <= '0;
                end
                if (stealing) dropped <= (dropped & kq) | (17'd1 << key[choice]);
            end
        end
    end

endmodule
