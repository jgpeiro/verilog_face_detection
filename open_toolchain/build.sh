#!/bin/bash
# Builds the complete image lab with the open-source Gowin flow
# (Yosys + nextpnr-himbaechel + Apicula). No vendor IP is used, so this
# bitstream is the full design, the same as the Gowin IDE build.
#   pip install yowasp-yosys yowasp-nextpnr-himbaechel-gowin apycula
#   ./open_toolchain/build.sh            -> open_toolchain/out/imglab_primer20k.fs
#   openFPGALoader -b tangprimer20k open_toolchain/out/imglab_primer20k.fs        (SRAM)
#   openFPGALoader -b tangprimer20k -f open_toolchain/out/imglab_primer20k.fs     (flash)
# Native yosys / nextpnr-himbaechel (OSS CAD Suite) work too: set YOSYS / NEXTPNR.
set -e
here=$(cd "$(dirname "$0")" && pwd); src="$here/../src"; out="$here/out"
mkdir -p "$out"; cd "$out"
files=""
for f in top.v clocks.v ui_control.v ov2640_config.v ov2640_init_rom.v cam_monitor.v \
         cam_pipeline.v frame_buffer.v osd_rom.v lcd_out.v \
         face_ram.v face_capture.v face_engine.v lbp_detector.v ert_landmarks.v face_rom.v face_overlay.v; do
    files="$files $src/$f"; done
if [ -z "$YOSYS" ];   then command -v yosys >/dev/null && YOSYS=yosys || YOSYS=yowasp-yosys; fi
if [ -z "$NEXTPNR" ]; then command -v nextpnr-himbaechel >/dev/null && NEXTPNR=nextpnr-himbaechel \
                           || NEXTPNR=yowasp-nextpnr-himbaechel-gowin; fi
$YOSYS -q -l yosys.log -p "read_verilog $files; synth_gowin -top top -json imglab.json"
$NEXTPNR --json imglab.json --write imglab_pnr.json --device GW2A-LV18PG256C8/I7 \
    --vopt family=GW2A-18C --vopt cst="$src/imglab.cst" --sdc "$here/clocks.sdc" 2>&1 | tee pnr.log \
    | grep -E "LUT4:|ALU:|DFF:|BSRAM:|rPLL:|Max frequency" || true
grep -q "ERROR" pnr.log && { echo "place and route failed, see $out/pnr.log"; exit 1; }
# R9 (LCD clock), N9 (LCD R2), T10 (reset) and C10 (camera PWDN) are
# dual-purpose configuration pins: release them as user IO.
gowin_pack -d GW2A-18C --sspi_as_gpio --mspi_as_gpio --cpu_as_gpio -o imglab_primer20k.fs imglab_pnr.json
echo "bitstream: $out/imglab_primer20k.fs   (load: openFPGALoader -b tangprimer20k imglab_primer20k.fs)"
