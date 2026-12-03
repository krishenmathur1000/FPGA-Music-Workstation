// Frequency-dependent DPW2 normalization for the 88-note piano range.
// Note 0 = A0 (27.5 Hz), note 48 = A4 (440 Hz), note 87 = C8.
// Coefficients: round(0.97 * 2^45 / phase_inc), Fs = 50 kHz.
// Keep this table consistent with note_lut.sv.
module dpw2_gain_lut (
    input  logic [6:0]  note_sel,
    output logic [23:0] norm_gain
);
    always_comb begin
        case (note_sel)
            7'd0: norm_gain = 24'd14447709;
            7'd1: norm_gain = 24'd13636820;
            7'd2: norm_gain = 24'd12871444;
            7'd3: norm_gain = 24'd12149027;
            7'd4: norm_gain = 24'd11467154;
            7'd5: norm_gain = 24'd10823554;
            7'd6: norm_gain = 24'd10216072;
            7'd7: norm_gain = 24'd9642689;
            7'd8: norm_gain = 24'd9101485;
            7'd9: norm_gain = 24'd8590659;
            7'd10: norm_gain = 24'd8108502;
            7'd11: norm_gain = 24'd7653408;
            7'd12: norm_gain = 24'd7223855;
            7'd13: norm_gain = 24'd6818411;
            7'd14: norm_gain = 24'd6435722;
            7'd15: norm_gain = 24'd6074514;
            7'd16: norm_gain = 24'd5733577;
            7'd17: norm_gain = 24'd5411776;
            7'd18: norm_gain = 24'd5108037;
            7'd19: norm_gain = 24'd4821344;
            7'd20: norm_gain = 24'd4550743;
            7'd21: norm_gain = 24'd4295329;
            7'd22: norm_gain = 24'd4054251;
            7'd23: norm_gain = 24'd3826704;
            7'd24: norm_gain = 24'd3611927;
            7'd25: norm_gain = 24'd3409205;
            7'd26: norm_gain = 24'd3217861;
            7'd27: norm_gain = 24'd3037257;
            7'd28: norm_gain = 24'd2866789;
            7'd29: norm_gain = 24'd2705888;
            7'd30: norm_gain = 24'd2554018;
            7'd31: norm_gain = 24'd2410672;
            7'd32: norm_gain = 24'd2275372;
            7'd33: norm_gain = 24'd2147665;
            7'd34: norm_gain = 24'd2027126;
            7'd35: norm_gain = 24'd1913352;
            7'd36: norm_gain = 24'd1805964;
            7'd37: norm_gain = 24'd1704603;
            7'd38: norm_gain = 24'd1608931;
            7'd39: norm_gain = 24'd1518628;
            7'd40: norm_gain = 24'd1433394;
            7'd41: norm_gain = 24'd1352944;
            7'd42: norm_gain = 24'd1277009;
            7'd43: norm_gain = 24'd1205336;
            7'd44: norm_gain = 24'd1137686;
            7'd45: norm_gain = 24'd1073832;
            7'd46: norm_gain = 24'd1013563;
            7'd47: norm_gain = 24'd956676;
            7'd48: norm_gain = 24'd902982;
            7'd49: norm_gain = 24'd852301;
            7'd50: norm_gain = 24'd804465;
            7'd51: norm_gain = 24'd759314;
            7'd52: norm_gain = 24'd716697;
            7'd53: norm_gain = 24'd676472;
            7'd54: norm_gain = 24'd638505;
            7'd55: norm_gain = 24'd602668;
            7'd56: norm_gain = 24'd568843;
            7'd57: norm_gain = 24'd536916;
            7'd58: norm_gain = 24'd506781;
            7'd59: norm_gain = 24'd478338;
            7'd60: norm_gain = 24'd451491;
            7'd61: norm_gain = 24'd426151;
            7'd62: norm_gain = 24'd402233;
            7'd63: norm_gain = 24'd379657;
            7'd64: norm_gain = 24'd358349;
            7'd65: norm_gain = 24'd338236;
            7'd66: norm_gain = 24'd319252;
            7'd67: norm_gain = 24'd301334;
            7'd68: norm_gain = 24'd284421;
            7'd69: norm_gain = 24'd268458;
            7'd70: norm_gain = 24'd253391;
            7'd71: norm_gain = 24'd239169;
            7'd72: norm_gain = 24'd225745;
            7'd73: norm_gain = 24'd213075;
            7'd74: norm_gain = 24'd201116;
            7'd75: norm_gain = 24'd189829;
            7'd76: norm_gain = 24'd179174;
            7'd77: norm_gain = 24'd169118;
            7'd78: norm_gain = 24'd159626;
            7'd79: norm_gain = 24'd150667;
            7'd80: norm_gain = 24'd142211;
            7'd81: norm_gain = 24'd134229;
            7'd82: norm_gain = 24'd126695;
            7'd83: norm_gain = 24'd119584;
            7'd84: norm_gain = 24'd112873;
            7'd85: norm_gain = 24'd106538;
            7'd86: norm_gain = 24'd100558;
            7'd87: norm_gain = 24'd94914;
            default: norm_gain = 24'd14447709;
        endcase
    end
endmodule
