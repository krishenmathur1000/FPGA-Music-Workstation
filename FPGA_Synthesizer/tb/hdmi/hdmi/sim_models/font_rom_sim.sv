// font_rom_sim.sv  -- SIMULATION ONLY (Icarus). Same ports and contents as
// rtl/hdmi/font_rom.sv (ECE385 Lab 7), loaded from font_rom.mem, which
// gen_font_mem.py extracts from the RTL file. Do NOT add to Vivado; Vivado
// uses rtl/hdmi/font_rom.sv directly.
module font_rom (
    input  [10:0] addr,
    output [7:0]  data
);
    logic [7:0] ROM [0:2047];
    initial $readmemb(`FONT_MEM_PATH, ROM);
    assign data = ROM[addr];
endmodule
