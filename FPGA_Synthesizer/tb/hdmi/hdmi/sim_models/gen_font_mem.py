#!/usr/bin/env python3
"""Extract the 2048 font bytes from rtl/hdmi/font_rom.sv into font_rom.mem
(one 8-bit binary word per line) for the simulation-only font ROM model.
Icarus Verilog can't parse font_rom.sv's packed-array parameter, but Vivado
can, so the RTL stays untouched and only simulation uses this model.
Run:  python3 gen_font_mem.py
"""
import re
from pathlib import Path

here = Path(__file__).resolve().parent
src = (here / "../../../rtl/hdmi/font_rom.sv").read_text()
words = re.findall(r"8'b([01]{8})", src)
assert len(words) == 2048, len(words)
(here / "font_rom.mem").write_text("\n".join(words) + "\n")
print("wrote font_rom.mem with", len(words), "entries")
