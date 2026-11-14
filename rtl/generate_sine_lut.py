import math

with open("sine_lut.sv", "w") as f:
    f.write("""module sine_lut (
    input logic [7:0] address,
    output logic signed [15:0] sample
);

    always_comb begin
        case (address)
""")

    for i in range(256):
        value = round(32767 * math.sin(2 * math.pi * i / 256))
        hex_value = value & 0xFFFF

        f.write(
            f"            8'd{i}: sample = 16'sh{hex_value:04X};\n"
        )

    f.write("""            default: sample = 16'sd0;
        endcase
    end
endmodule
""")
