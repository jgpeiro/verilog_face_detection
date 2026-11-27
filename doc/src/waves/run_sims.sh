#!/bin/bash
# Runs the RTL testbenches with trace windows for the document's timing diagrams.
#   doc/src/waves/run_sims.sh <work dir>      (needs iverilog, python3 with numpy + pillow)
# Writes sys.vcd, sccb.vcd, face.vcd (+ face_sim.log with the handshake events), reset.vcd
set -e
P=$(cd "$(dirname "$0")/../../.." && pwd); S=$P/src; D=$P/doc/src/waves
W=${1:-/tmp/imglab_waves}; mkdir -p "$W"; cd "$W"
cp $P/sim/tb_*.v .
(cd $P/sim && python3 make_scene.py >/dev/null && python3 rom_ref.py >/dev/null && mv scene_rgb565.hex rom_ref.hex "$W/")
python3 - <<PY
import sys; sys.path.insert(0, '$P/sim'); sys.path.insert(0, '$P/tools')
import check_face
p = check_face.camera_frame('$P/sim/astronaut_crop.jpg')
open('face_cam.hex', 'w').write('\n'.join(f'{v:04x}' for v in p.flatten()))
PY
iverilog -g2005 -s tb -o reset_sim $D/tb_reset.v $S/top.v
iverilog -g2005 -s tb -s dump -o sys_sim tb_system.v $D/dump_sys.v $S/cam_pipeline.v $S/frame_buffer.v \
    $S/lcd_out.v $S/osd_rom.v $S/cam_monitor.v $S/face_overlay.v
iverilog -g2005 -s tb -s dump -o sccb_sim tb_sccb.v $D/dump_sccb.v $S/ov2640_config.v $S/ov2640_init_rom.v
iverilog -g2005 -s tb -s dump -o face_sim tb_face.v $D/dump_face.v $S/cam_pipeline.v $S/frame_buffer.v \
    $S/lcd_out.v $S/osd_rom.v $S/cam_monitor.v $S/face_capture.v $S/face_ram.v $S/face_engine.v \
    $S/face_rom.v $S/lbp_detector.v $S/ert_landmarks.v $S/face_overlay.v
vvp -n reset_sim > reset.log
vvp -n sys_sim +MODE=0 +FRAMES=1 > sys.log
vvp -n sccb_sim > sccb.log
vvp -n face_sim > face_sim.log          # ~6 minutes
ls -la *.vcd
