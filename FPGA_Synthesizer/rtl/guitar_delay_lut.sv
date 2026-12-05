module guitar_delay_lut (
    input  logic [6:0] note_sel,
    output logic [10:0] delay_length,
    output logic [11:0] delay_fraction
);

    logic [22:0] delay_q;

    // Fixed-point Q11.12 delay values
    // Fs = 50 kHz
    // Compensation for feedback low-pass filter

    always_comb begin
        case (note_sel)
            7'd0:  delay_q = 23'h719AE9;
            7'd1:  delay_q = 23'h6B3A29;
            7'd2:  delay_q = 23'h65350E;
            7'd3:  delay_q = 23'h5F8671;
            7'd4:  delay_q = 23'h5A2978;
            7'd5:  delay_q = 23'h55198F;
            7'd6:  delay_q = 23'h505261;
            7'd7:  delay_q = 23'h4BCFDA;
            7'd8:  delay_q = 23'h478E20;
            7'd9:  delay_q = 23'h43898F;
            7'd10: delay_q = 23'h3FBEB8;
            7'd11: delay_q = 23'h3C2A5F;

            7'd12: delay_q = 23'h38C974;
            7'd13: delay_q = 23'h359915;
            7'd14: delay_q = 23'h329687;
            7'd15: delay_q = 23'h2FBF38;
            7'd16: delay_q = 23'h2D10BC;
            7'd17: delay_q = 23'h2A88C7;
            7'd18: delay_q = 23'h282531;
            7'd19: delay_q = 23'h25E3ED;
            7'd20: delay_q = 23'h23C310;
            7'd21: delay_q = 23'h21C0C7;
            7'd22: delay_q = 23'h1FDB5C;
            7'd23: delay_q = 23'h1E1130;

            7'd24: delay_q = 23'h1C60BA;
            7'd25: delay_q = 23'h1AC88A;
            7'd26: delay_q = 23'h194743;
            7'd27: delay_q = 23'h17DB9C;
            7'd28: delay_q = 23'h16845E;
            7'd29: delay_q = 23'h154064;
            7'd30: delay_q = 23'h140E98;
            7'd31: delay_q = 23'h12EDF7;
            7'd32: delay_q = 23'h11DD88;
            7'd33: delay_q = 23'h10DC64;
            7'd34: delay_q = 23'h0FE9AE;
            7'd35: delay_q = 23'h0F0498;

            7'd36: delay_q = 23'h0E2C5D;
            7'd37: delay_q = 23'h0D6045;
            7'd38: delay_q = 23'h0C9FA2;
            7'd39: delay_q = 23'h0BE9CE;
            7'd40: delay_q = 23'h0B3E2F;
            7'd41: delay_q = 23'h0A9C32;
            7'd42: delay_q = 23'h0A034C;
            7'd43: delay_q = 23'h0972FB;
            7'd44: delay_q = 23'h08EAC4;
            7'd45: delay_q = 23'h086A32;
            7'd46: delay_q = 23'h07F0D7;
            7'd47: delay_q = 23'h077E4C;

            7'd48: delay_q = 23'h07122F;
            7'd49: delay_q = 23'h06AC23;
            7'd50: delay_q = 23'h064BD1;
            7'd51: delay_q = 23'h05F0E7;
            7'd52: delay_q = 23'h059B18;
            7'd53: delay_q = 23'h054A19;
            7'd54: delay_q = 23'h04FDA6;
            7'd55: delay_q = 23'h04B57E;
            7'd56: delay_q = 23'h047162;
            7'd57: delay_q = 23'h043119;
            7'd58: delay_q = 23'h03F46C;
            7'd59: delay_q = 23'h03BB26;

            7'd60: delay_q = 23'h038517;
            7'd61: delay_q = 23'h035211;
            7'd62: delay_q = 23'h0321E8;
            7'd63: delay_q = 23'h02F474;
            7'd64: delay_q = 23'h02C98C;
            7'd65: delay_q = 23'h02A10C;
            7'd66: delay_q = 23'h027AD3;
            7'd67: delay_q = 23'h0256BF;
            7'd68: delay_q = 23'h0234B1;
            7'd69: delay_q = 23'h02148C;
            7'd70: delay_q = 23'h01F636;
            7'd71: delay_q = 23'h01D993;

            7'd72: delay_q = 23'h01BE8C;
            7'd73: delay_q = 23'h01A509;
            7'd74: delay_q = 23'h018CF4;
            7'd75: delay_q = 23'h01763A;
            7'd76: delay_q = 23'h0160C6;
            7'd77: delay_q = 23'h014C86;
            7'd78: delay_q = 23'h01396A;
            7'd79: delay_q = 23'h01275F;
            7'd80: delay_q = 23'h011658;
            7'd81: delay_q = 23'h010646;
            7'd82: delay_q = 23'h00F71B;
            7'd83: delay_q = 23'h00E8C9;
            7'd84: delay_q = 23'h00DB46;
            7'd85: delay_q = 23'h00CE84;
            7'd86: delay_q = 23'h00C27A;
            7'd87: delay_q = 23'h00B71D;

            default: delay_q = 23'h00B71D;
        endcase
    end

    assign delay_length   = delay_q[22:12];
    assign delay_fraction = delay_q[11:0];

endmodule