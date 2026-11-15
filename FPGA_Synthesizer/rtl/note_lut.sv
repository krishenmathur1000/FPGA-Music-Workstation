
module note_lut (
    input logic [6:0] note_sel,
    output logic [31:0] phase_inc
);

always_comb begin
    case (note_sel)

        7'd0: phase_inc = 32'd2362232;
        7'd1: phase_inc = 32'd2502698;
        7'd2: phase_inc = 32'd2651516;
        7'd3: phase_inc = 32'd2809183;
        7'd4: phase_inc = 32'd2976226;
        7'd5: phase_inc = 32'd3153201;
        7'd6: phase_inc = 32'd3340701;
        7'd7: phase_inc = 32'd3539349;
        7'd8: phase_inc = 32'd3749810;
        7'd9: phase_inc = 32'd3972785;
        7'd10: phase_inc = 32'd4209019;
        7'd11: phase_inc = 32'd4459300;
        7'd12: phase_inc = 32'd4724464;
        7'd13: phase_inc = 32'd5005395;
        7'd14: phase_inc = 32'd5303032;
        7'd15: phase_inc = 32'd5618366;
        7'd16: phase_inc = 32'd5952452;
        7'd17: phase_inc = 32'd6306403;
        7'd18: phase_inc = 32'd6681401;
        7'd19: phase_inc = 32'd7078698;
        7'd20: phase_inc = 32'd7499619;
        7'd21: phase_inc = 32'd7945570;
        7'd22: phase_inc = 32'd8418038;
        7'd23: phase_inc = 32'd8918600;
        7'd24: phase_inc = 32'd9448928;
        7'd25: phase_inc = 32'd10010791;
        7'd26: phase_inc = 32'd10606063;
        7'd27: phase_inc = 32'd11236732;
        7'd28: phase_inc = 32'd11904903;
        7'd29: phase_inc = 32'd12612806;
        7'd30: phase_inc = 32'd13362802;
        7'd31: phase_inc = 32'd14157396;
        7'd32: phase_inc = 32'd14999238;
        7'd33: phase_inc = 32'd15891139;
        7'd34: phase_inc = 32'd16836076;
        7'd35: phase_inc = 32'd17837201;
        7'd36: phase_inc = 32'd18897856;
        7'd37: phase_inc = 32'd20021581;
        7'd38: phase_inc = 32'd21212126;
        7'd39: phase_inc = 32'd22473465;
        7'd40: phase_inc = 32'd23809807;
        7'd41: phase_inc = 32'd25225611;
        7'd42: phase_inc = 32'd26725604;
        7'd43: phase_inc = 32'd28314792;
        7'd44: phase_inc = 32'd29998477;
        7'd45: phase_inc = 32'd31782279;
        7'd46: phase_inc = 32'd33672152;
        7'd47: phase_inc = 32'd35674402;
        7'd48: phase_inc = 32'd37795712;
        7'd49: phase_inc = 32'd40043162;
        7'd50: phase_inc = 32'd42424253;
        7'd51: phase_inc = 32'd44946930;
        7'd52: phase_inc = 32'd47619613;
        7'd53: phase_inc = 32'd50451223;
        7'd54: phase_inc = 32'd53451209;
        7'd55: phase_inc = 32'd56629583;
        7'd56: phase_inc = 32'd59996953;
        7'd57: phase_inc = 32'd63564558;
        7'd58: phase_inc = 32'd67344303;
        7'd59: phase_inc = 32'd71348804;
        7'd60: phase_inc = 32'd75591424;
        7'd61: phase_inc = 32'd80086324;
        7'd62: phase_inc = 32'd84848505;
        7'd63: phase_inc = 32'd89893860;
        7'd64: phase_inc = 32'd95239227;
        7'd65: phase_inc = 32'd100902446;
        7'd66: phase_inc = 32'd106902418;
        7'd67: phase_inc = 32'd113259166;
        7'd68: phase_inc = 32'd119993907;
        7'd69: phase_inc = 32'd127129116;
        7'd70: phase_inc = 32'd134688606;
        7'd71: phase_inc = 32'd142697608;
        7'd72: phase_inc = 32'd151182849;
        7'd73: phase_inc = 32'd160172649;
        7'd74: phase_inc = 32'd169697010;
        7'd75: phase_inc = 32'd179787719;
        7'd76: phase_inc = 32'd190478454;
        7'd77: phase_inc = 32'd201804892;
        7'd78: phase_inc = 32'd213804835;
        7'd79: phase_inc = 32'd226518332;
        7'd80: phase_inc = 32'd239987813;
        7'd81: phase_inc = 32'd254258231;
        7'd82: phase_inc = 32'd269377212;
        7'd83: phase_inc = 32'd285395215;
        7'd84: phase_inc = 32'd302365698;
        7'd85: phase_inc = 32'd320345298;
        7'd86: phase_inc = 32'd339394020;
        7'd87: phase_inc = 32'd359575439;

        default: phase_inc = 32'd2362232;
    endcase
end

endmodule

