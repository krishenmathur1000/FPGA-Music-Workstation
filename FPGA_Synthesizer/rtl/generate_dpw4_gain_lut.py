
from pathlib import Path

FS = 50000
NUM_NOTES = 88
TARGET_AMPLITUDE = 32767 * 0.97
POLY_SCALE = 2**40
GAIN_SCALE = 2**32

output = Path(__file__).parent / "dpw4_gain_lut.sv"

with output.open("w") as file:
    file.write("""module dpw4_gain_lut (
    input  logic [6:0] note_sel,
    output logic [31:0] norm_gain
);

    always_comb begin
        case (note_sel)
""")

    for note in range(NUM_NOTES):
        frequency = 27.5 * 2**(note / 12)

        phase_inc = round(frequency * 2**32 / FS)
        delta = 2 * phase_inc / 2**32

        gain = round(
            TARGET_AMPLITUDE * GAIN_SCALE
            / (24 * delta**3 * POLY_SCALE)
        )

        assert 0 <= gain <= 2**32 - 1

        file.write(
            f"            7'd{note}: "
            f"norm_gain = 32'd{gain};\n"
        )

    file.write("""            default: norm_gain = 32'd0;
        endcase
    end

endmodule
""")

print("DPW4 gain LUT generated successfully.")
