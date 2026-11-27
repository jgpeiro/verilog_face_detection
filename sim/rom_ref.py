# Extracts the OV2640 register table from ../src/ov2640_init_rom.v into
# rom_ref.hex, the reference tb_sccb.v checks the SCCB writes against.
import re
t = {}
src = open('../src/ov2640_init_rom.v').read()
for m in re.finditer(r"9'd(\d+)\s*:\s*q <= \{2'd(\d), 8'h([0-9A-Fa-f]{2}), 8'h([0-9A-Fa-f]{2})\}", src):
    t[int(m[1])] = (int(m[2]) << 16) | (int(m[3], 16) << 8) | int(m[4], 16)
open('rom_ref.hex', 'w').write("\n".join(f"{t.get(i, 2 << 16):05x}" for i in range(512)) + "\n")
print(len(t), "table entries")
