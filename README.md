# Tang Primer 20K — FPGA Image Lab, by Opus 5.5

Live camera image processing and face detection on the Sipeed Tang Primer 20K (Gowin GW2A-LV18PG256C8/I7) with the Dock carrier board, in Verilog. Port of the Tang Nano 4K image lab and face lab.

📄 **Design and architecture document:** [doc/Tang_Primer_20K_Image_Lab_Design_and_Architecture.pdf](doc/Tang_Primer_20K_Image_Lab_Design_and_Architecture.pdf): block diagrams, memory maps and timing diagrams from the RTL simulation for every part of the design.

![Simulated LCD with face detection](doc/img/screen_face.png)

*LCD frame captured from the RTL simulation: camera bytes in, face box and 68 landmarks out, over the colour picture.*

An OV2640 camera on the Dock's DVP connector streams 320×240 RGB565 pixels (its own DSP does demosaicing, white balance and exposure). The FPGA runs them through the same filter chain as the 4K version, stores the result in a frame buffer built from the FPGA's own block RAM, and shows it on a 480×272 RGB LCD with an on-screen panel for the effect, its settings and the camera status.

```
OV2640 RGB565 ─► byte    ─► optional FPGA ─► 3×3 window ─► effect ─► frame buffer ─► 480×272 timing ─► RGB LCD
 320×240          pairing    white balance    (2 lines)     mux      (block RAM,      + OSD panel
                     │                                                 4:2:0)         + face overlay
                     │ luma                                                                ▲
                     ▼                                                                     │ 68 points, box
                 face_capture ──► face_ram 64×60 ◄──► face_engine @ 36 MHz ────────────────┘
                 (256×240 → 64×60)                    LBP face detector + dlib 68 landmarks
 camera PCLK domain ──────────────────────────────────────────────────►│◄──────── 9 MHz LCD clock ─────────
```

![Block diagram](doc/img/system.svg)

## What changed from the Tang Nano 4K version

| | Tang Nano 4K | Tang Primer 20K |
|---|---|---|
| Display | HDMI 1280×720, picture 640×480 | 480×272 RGB LCD, picture 320×240 |
| Camera format | RAW Bayer 640×480, demosaic + AWB in the FPGA | RGB565 320×240 from the camera's DSP (register sequence of the esp32-camera driver) |
| Frame buffer | HyperRAM + Gowin Video Frame Buffer IP (encrypted) | FPGA block RAM, 4:2:0, no vendor IP |
| Open-toolchain build | test build only (no camera picture) | **complete design** |
| Camera control | push-pull SCCB at 100 kHz | open-drain SCCB at 50 kHz, checks every ACK, retries failed writes |
| Status | one LED | 4 LEDs + status lines on the LCD (camera state, SCCB errors, frame rate, measured frame size) |

The 11 effects, the split screen and the button logic are unchanged. The gray-world white balance is still there as an option on top of the camera's own.

**Why RGB565 instead of RAW:** the first hardware test showed the RAW Bayer mode of the 4K table delivering only half the expected pixels per line (picture in half the width) and colours that no Bayer order could fix, which points to that mode not delivering a proper Bayer mosaic. The camera's RGB565 output is the mode the common OV2640 drivers use, and it gives the FPGA finished colour pixels.

## Hardware

- Tang Primer 20K core board on the **Dock** (pins follow Dock rev 3714 and Sipeed's `Cam2lcd` example).
- **OV2640** module in the 24-pin DVP connector (J11). The Dock wires 8 data lines (sensor Y2..Y9), which is all the design uses.
- **480×272 RGB LCD** (Sipeed's 4.3" panel or compatible) in the 40-pin connector (J7).
- If the LCD has a touch panel on J4, it is held in reset: its I2C lines are the same wires as the camera's SCCB.
- Nothing needs to be plugged into the PMOD headers (they share pins with the camera and LCD).

## Face detection

Ported from the Tang Nano 4K face lab: real-time face detection with 68 facial landmarks, in plain Verilog with no CPU or soft-core.

![Face detection blocks](doc/img/face_arch.svg)

- **Face detector:** OpenCV's LBP frontal-face cascade (`lbpcascade_frontalface.xml`), first 18 of 20 stages, 6 window sizes, early rejection.
- **Landmarks:** the first 67 regression trees of dlib's 68-point shape predictor (`shape_predictor_68_face_landmarks.dat`), reduced to depth 3 with 3-coefficient leaves.

The detector looks at the centre 256×240 of the camera picture, shrunk to a 64×60 image. The strips left and right of that area are dimmed on the LCD while detection is on. The 68 points are drawn as green dots and the face box in yellow, on top of whatever effect is selected, so you can watch the landmarks over Sobel edges or the thermal map.

- **Hold S1** to switch face detection and the overlay on or off (on at power-up).
- The panel line under the key hints shows `FACE FOUND` / `NO FACE` and how many detection passes run per second (about 10; each pass waits for a fresh camera frame, then takes roughly 50–60 ms).
- **LED5** lights while a face is found.
- Sit about 30–60 cm from the camera. The face should fill **40–90 % of the picture height**, face the camera, and stay inside the undimmed centre.

The landmarks follow the face's position, size and small tilts and roughly track the eyes and mouth, but they are coarse. Measured in the 4K face lab with the same models and ROM (198 camera-like test frames, full dlib as reference): 85 % of faces found, no false alarms in 84 face-free frames, mean landmark error 0.12 of the eye distance (full dlib on the same 64×60 images: 0.02).

The engine, detector, landmark trees and model ROM are the 4K face lab's files unchanged, except that the engine no longer sets up the camera (`ov2640_config.v` does that here) and runs at 36 MHz instead of 74.25 MHz. New for this port: `face_capture.v` (the 320×240 → 64×60 downscaler) and `face_overlay.v` (drawing after the frame buffer, so the dots stay sharp).

## Effects

![All effects on the simulated LCD](doc/img/screen_effects.png)

*Every effect and the split screen (bottom right), each a full LCD frame from the RTL simulation of camera → pipeline → frame buffer → LCD.*

| # | Effect | S1 parameter |
|---|--------|----------------|
| 0 | Colour camera | colour setup: byte order × red/blue swap × FPGA white balance on/off |
| 1 | Grayscale | – |
| 2 | Negative | – |
| 3 | Gaussian blur 3×3 | – |
| 4 | Sharpen (Laplacian) | – |
| 5 | Sobel edges | gain 1–8 |
| 6 | Pencil sketch (inverted edges) | gain 1–8 |
| 7 | Threshold (binary) | level 1–8 |
| 8 | Emboss | – |
| 9 | Thermal false colour | – |
| 10 | Cartoon (posterise + outlines) | edge amount 1–8 |

## Controls

| Button (as printed on the Dock) | Short press | Hold (0.7 s) |
|--------|-------------|--------------|
| S2 (pin T2) | next effect | toggle split screen (left: colour original, right: effect) |
| S1 (pin T3) | next parameter value (in effect 0: next colour setup) | face detection on/off |
| S0 (pin T10) | reset (also restores all defaults) | |

S1 and S2 sit on a 1.5 V bank, which the constraints account for.

**LEDs** (active low): **LED2** slow blink = running, steady = writing camera registers, fast blink = some camera register writes failed · **LED3** toggles every 8 camera frames (video is arriving) · **LED4** on = SCCB errors · **LED5** on = face found.

**LCD status lines** (bottom right):

| Line | Meaning |
|---|---|
| `CAMERA SETUP...` | registers are being written (about 0.3 s after reset) |
| `CAMERA OK` | all writes acknowledged and frames are arriving |
| `SCCB ERRORS nnn` | nnn register writes were not acknowledged even after two retries: check the module's seating in the connector |
| `CAMERA NO VIDEO` | configured, but no VSYNC from the camera |
| `30 FPS  320X240` | measured frame rate and frame size (pixels per line × lines). It should read 320X240; anything else means the camera is not in the expected mode |

**Colour setup** (effect 0, S1 steps through 8 combinations): `BYTE ORDER HI-LO / LO-HI`, `R/B SWAP OFF / ON`, `FPGA AWB OFF / ON`. The default (HI-LO, no swap, FPGA white balance off) matches the OV2640's standard RGB565 output; the others are there in case a module sends its bytes or colours the other way round.

## Programming

A ready-built bitstream is in `bitstreams/imglab_primer20k.fs` (built with the open toolchain below).

```
openFPGALoader -b tangprimer20k bitstreams/imglab_primer20k.fs        # SRAM, lost at power-off
openFPGALoader -b tangprimer20k -f bitstreams/imglab_primer20k.fs     # write to flash
```

If the Gowin Programmer rejects this file (open-toolchain `.fs` files lack the comment header Gowin's tools write), use openFPGALoader or build the project in the Gowin IDE (next section).

## Build with the Gowin IDE

1. Open `imglab.gprj` in the Gowin IDE (V1.9.8 or newer; the free Education edition supports the GW2A-18C).
2. Check the device in *Project → Configuration → Device*: `GW2A-LV18PG256C8/I7` (GW2A-18C).
3. *Place & Route → Dual-Purpose Pin*: *Use SSPI as regular IO* must be ticked (the camera's PWDN line is on the SSPI clock pin). `impl/project_process_config.json` already sets it, the same way Sipeed's camera-to-LCD example does.
4. **Run All**, then program with the Gowin Programmer (*SRAM Program* to try it, *External Flash Mode* to keep it).

No IP cores need to be generated or downloaded: the PLL is instantiated directly and the frame buffer is plain inferred block RAM.

## Build with the open-source toolchain (Yosys + nextpnr + Apicula)

```
pip install yowasp-yosys yowasp-nextpnr-himbaechel-gowin apycula
./open_toolchain/build.sh          # ~7 min with the yowasp tools -> open_toolchain/out/imglab_primer20k.fs
```

Native `yosys` / `nextpnr-himbaechel` from the OSS CAD Suite are used if found. Unlike the 4K version this is the full design.

Measured with this flow (Yosys 0.71, nextpnr 0.11.1, Apicula 0.32):

| Resource | Used | Of |
|---|---|---|
| LUT4 | 8,727 | 20,736 (42 %) |
| Flip-flops | 3,508 | 15,552 (22 %) |
| Block RAM | 46 | 46: frame buffer 38, face model ROM 4, face RAM 2, line buffers 2 |
| PLL | 1 | |

The block RAMs are all in use, so the font and camera-register ROMs are kept in logic (`rom_style` / `syn_romstyle` attributes). Timing has plenty of margin: camera-clock logic 151 MHz (constrained at 40 MHz), face engine 111 MHz (runs at 36 MHz), LCD logic 101 MHz (needs 9 MHz).

**If the Gowin IDE reports too many block RAMs** (its synthesis may place memories differently): in `imglab.gprj` replace `src/face_rom.v` with `src/face_rom_3blk.v`. It is the same detector with 22 instead of 67 landmark trees and costs one block RAM less; the 4K face lab measured its landmark error at 0.127 instead of 0.12.

## The frame buffer

320×240 pixels at 16 bit would need 1.2 Mbit of memory; the GW2A-18 has 828 Kbit of block RAM. So `frame_buffer.v` stores the picture like a video codec does: full-resolution brightness and quarter-resolution colour (4:2:0), using the integer colour transform from JPEG 2000 (adds and shifts only):

- Y = (R + 2G + B) / 4, U = B − G, V = R − G
- one 36-bit word per 2×2 pixel block: four 6-bit Y values plus one 6-bit U and one 6-bit V
- 160 × 120 words = 691 Kbit = 38 block RAMs

![Frame buffer word](doc/img/reg_fbword.svg)

Y is quantised to 6 bits with a 2×2 ordered dither (exact on average); the LCD's green channel has 6 bits anyway. In simulation the brightness survives the round trip at 43 dB PSNR, and the colour test chart is visually unchanged (left before, right after):

![Frame buffer round trip](doc/img/fb_before_after.png)

The write path pairs two camera lines into one block word; this is the RTL doing it, straight from the simulation trace:

![Frame buffer write timing](doc/img/wave_fbwrite.svg)

The buffer is single: when the camera writes a frame while the LCD shows it, fast motion can show a tear line. The Dock's 128 MB DDR3 would allow triple buffering at full 16-bit colour, but that needs Gowin's encrypted DDR3 and Video Frame Buffer IP (Sipeed's `Cam2lcd/OV5640_LCD480_DDR3` example has them), so it would only build in the Gowin IDE.

## Files

| File | Purpose |
|------|---------|
| `src/top.v` | Top level: clocks, resets, wiring, camera reset/power pins, status LEDs |
| `src/cam_pipeline.v` | Image processing: RGB565 byte pairing, optional AWB, line buffer, filter bank, split screen, frame-size measurement |
| `src/frame_buffer.v` | 320×240 block-RAM frame buffer with 4:2:0 encode/decode |
| `src/lcd_out.v` | 480×272 LCD timing, frame-buffer read window, OSD compositor |
| `src/osd_rom.v` | Font, screen layout and OSD text (generated by `tools/gen_osd.py`) |
| `src/ov2640_config.v` | SCCB master: open-drain, ACK check, two retries per write, error count |
| `src/ov2640_init_rom.v` | Camera register table (generated by `tools/gen_cam_rom.py`) |
| `src/cam_monitor.v` | Frame rate, "video present", frame size and error count for the status lines |
| `src/ui_control.v` | Button debounce, short/long press, settings registers (unchanged) |
| `src/clocks.v` | rPLL: 9 MHz LCD clock, 12 MHz camera XCLK and 36 MHz face-engine clock from the 27 MHz oscillator |
| `src/face_capture.v` | Downscales the camera luma (centre 256×240) into the 64×60 detector image, on request |
| `src/face_engine.v` | Face sequencer: capture → detector → landmark trees → results (from the 4K face lab) |
| `src/lbp_detector.v`, `src/ert_landmarks.v` | LBP cascade and regression-tree engines (4K face lab, unchanged) |
| `src/face_rom.v`, `src/face_rom_3blk.v` | Generated model ROM (4 block RAMs) and the smaller fallback (3) |
| `src/face_ram.v` | Shared dual-clock RAM: 64×60 image, detector hits, results |
| `src/face_overlay.v` | Draws the 68 points and the face box on the LCD |
| `src/imglab.cst`, `src/imglab.sdc` | Pins and timing constraints |
| `imglab.gprj`, `impl/` | Gowin IDE project |
| `tools/` | `gen_cam_rom.py` (camera register table), `gen_osd.py` (font, layout, OSD text); from the face lab: `gen_face_rom.py` + `fetch_models.sh` (build the model ROM), `golden.py` (bit-exact model of the face engine), `lbp.py`, `dlib_sp.py` (model readers) |
| `open_toolchain/` | Yosys/nextpnr build script and its clock constraints |
| `sim/` | Icarus Verilog testbenches, synthetic RGB565 camera scene, simulated screens |
| `bitstreams/` | `imglab_primer20k.fs` |
| `doc/` | the design and architecture PDF; `doc/img/` its figures; `doc/src/` the document source and the figure generators |

## Tuning and extending

- **Colours look wrong:** in effect 0 press S1 to step through the colour setups; the panel shows the current one. To make your choice the power-up default, set `COLOR_DEFAULT` in `ui_control.v` (bit 0 = byte swap, bit 1 = red/blue swap, bit 2 = 1 disables the FPGA white balance).
- **Picture upside down or mirrored:** set `HFLIP` / `VFLIP` in `tools/gen_cam_rom.py` and run `python3 tools/gen_cam_rom.py`.
- **LCD shows nothing or a shifted picture:** the timing parameters are at the top of `lcd_out.v` (`H_SYNC`, `H_BP`, …, `SYNC_ACTIVE`), set to Sipeed's values for their 4.3" panel. If your panel latches data on the other clock edge, invert the clock in `top.v` (`assign LCD_CLK = ~clk_lcd;`).
- **Add an effect:** in `cam_pipeline.v`, the 3×3 luma window is `t0..t2 / m0..m2 / d0..d2` (centre `m1`) and the aligned colour pixel is `rgb7`. Compute your result in stage 7, add a case to the `fx` mux, raise `NMODES` in `ui_control.v`, and add its name to `NAMES` in `tools/gen_osd.py` (run `python3 tools/gen_osd.py`).
- **Change the screen layout or texts:** the text lines (position, size, colour) are a table at the top of `tools/gen_osd.py`; the picture position is `IMG_X`/`IMG_Y` in `lcd_out.v`.
- **Camera settings:** edit the tables in `tools/gen_cam_rom.py` (they mirror the esp32-camera driver's) and run it; `CLKRC` there sets the camera's internal clock and so its frame rate.

## Simulation

Face detection on any photo: the Python model and the RTL engine must agree exactly, and `--system` also runs the whole chip from camera bytes to LCD pixels (about 6 minutes):

```
cd sim
python3 check_face.py my_photo.jpg            # model vs RTL engine, preview with landmarks
python3 check_face.py my_photo.jpg --system   # + camera -> downscaler -> engine -> LCD overlay, <photo>_lcd.png
```

`sim/output/screen_face.png` is the simulated LCD for the face lab's sample photo (`sim/astronaut_crop.jpg`): the box, hits and all 68 points match the model bit for bit, and so does the captured 64×60 image.

Image-lab testbenches:

```
python3 make_scene.py                                   # synthetic RGB565 camera frame (scene_rgb565.hex)
# whole picture path: camera -> pipeline -> frame buffer -> LCD, one 480x272 frame
iverilog -g2005 -o tb_sys tb_system.v ../src/cam_pipeline.v ../src/frame_buffer.v ../src/lcd_out.v ../src/osd_rom.v ../src/cam_monitor.v
vvp -n tb_sys +MODE=5 +FRAMES=2 +OUT=m5.hex             # any effect 0..10, +SPLIT=1, +PARAM=n, +CFG=n, +STATE=n +ERR=n
python3 hex2png.py m5.hex m5.png 480 272 panel
# pipeline only (320x240, before the frame buffer)
iverilog -g2005 -o tb_cam tb_cam_pipeline.v ../src/cam_pipeline.v
vvp -n tb_cam +MODE=0 +FRAMES=2 +OUT=p0.hex
python3 hex2png.py p0.hex p0.png 320 240
# SCCB: every register write decoded on the bus and checked against the table
python3 rom_ref.py
iverilog -g2005 -o tb_sccb tb_sccb.v ../src/ov2640_config.v ../src/ov2640_init_rom.v
vvp -n tb_sccb                 # 225 writes, 0 errors
vvp -n tb_sccb +FLAKY=7        # every 7th write not acknowledged once: retried, 0 errors
vvp -n tb_sccb +NACKRESET      # soft-reset write not acknowledged: not counted
vvp -n tb_sccb +NOACK          # no camera: 224 errors
```

## Documentation

`doc/Tang_Primer_20K_Image_Lab_Design_and_Architecture.pdf` describes the whole design: clocks and resets, clock-domain crossings, the block RAM budget, the camera setup and SCCB master, the pipeline stages, the frame buffer format, LCD timing and OSD, the face detection (memory maps, detector, landmark trees, overlay), verification and FPGA results. Its timing diagrams are cycle-by-cycle traces of the RTL, for example the camera's bytes becoming RGB565 pixels and luma:

![DVP capture timing](doc/img/wave_dvp.svg)

To rebuild the figures and the PDF (needs Icarus Verilog, Node.js with the `wavedrom` package, WeasyPrint and the Roboto, Roboto Slab, Roboto Condensed and Roboto Mono fonts):

```
doc/src/waves/run_sims.sh /tmp/waves                                  # RTL simulations with trace windows
NODE_PATH=<node_modules with wavedrom> python3 doc/src/make_waves.py /tmp/waves   # timing diagrams + bitfields
python3 doc/src/diagrams.py                                           # block diagrams
python3 doc/src/build_doc.py                                          # the PDF
```

## Notes

- Verified in simulation (all effects, split screen, colour options, frame-buffer round trip, full LCD frame with OSD and status lines, SCCB protocol, retries and error count, face detection bit-exact against the Python model from camera bytes to LCD overlay), linted with Verilator, and placed and routed with the open toolchain. The image lab (camera, effects, LCD, buttons) runs on the board; the face detection is new since that test.
- The camera register sequence is transcribed from Espressif's esp32-camera driver (checked entry by entry against its source). XCLK is 12 MHz; `CLKRC = 0x81` gives a 12 MHz internal camera clock.
- The SCCB lines (F14/F16) are shared on the Dock with the touch connector, HDMI DDC and the Ethernet PHY's MDC/MDIO. Driving them open-drain at 50 kHz keeps that safe.
- Pin numbers were checked against `Tang_Primer_20K_FPGA_pinout.csv` (Dock rev 3714) and Sipeed's `Cam2lcd` constraint file.
- The face model ROM also holds the 4K face lab's old camera table; this port ignores it. `tools/gen_face_rom.py` regenerates the ROM from the original models (`tools/fetch_models.sh` downloads them).
- **Licences:** dlib's 68-point model is trained on the iBUG 300-W dataset, which is licensed for **non-commercial use only**; the OpenCV cascade comes from the OpenCV repository. Camera register sequence from Espressif's esp32-camera driver (Apache-2.0); LCD timing and pins from Sipeed's TangPrimer-20K-example. The rest is original.
