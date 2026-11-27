#!/usr/bin/env python3
"""Generates src/osd_rom.v (font, screen layout and on-screen text) for the
Tang Primer 20K image lab. Edit the layout / strings / glyphs below and re-run:
    python3 tools/gen_osd.py
"""
import os

# 5x7 glyphs, drawn in an 8x8 cell (column 1..5, rows 0..6)
G = {
'0':["01110","10001","10011","10101","11001","10001","01110"],
'1':["00100","01100","00100","00100","00100","00100","01110"],
'2':["01110","10001","00001","00010","00100","01000","11111"],
'3':["11110","00001","00001","01110","00001","00001","11110"],
'4':["00010","00110","01010","10010","11111","00010","00010"],
'5':["11111","10000","11110","00001","00001","10001","01110"],
'6':["00110","01000","10000","11110","10001","10001","01110"],
'7':["11111","00001","00010","00100","01000","01000","01000"],
'8':["01110","10001","10001","01110","10001","10001","01110"],
'9':["01110","10001","10001","01111","00001","00010","01100"],
'A':["01110","10001","10001","11111","10001","10001","10001"],
'B':["11110","10001","10001","11110","10001","10001","11110"],
'C':["01110","10001","10000","10000","10000","10001","01110"],
'D':["11100","10010","10001","10001","10001","10010","11100"],
'E':["11111","10000","10000","11110","10000","10000","11111"],
'F':["11111","10000","10000","11110","10000","10000","10000"],
'G':["01110","10001","10000","10111","10001","10001","01111"],
'H':["10001","10001","10001","11111","10001","10001","10001"],
'I':["01110","00100","00100","00100","00100","00100","01110"],
'J':["00111","00010","00010","00010","00010","10010","01100"],
'K':["10001","10010","10100","11000","10100","10010","10001"],
'L':["10000","10000","10000","10000","10000","10000","11111"],
'M':["10001","11011","10101","10101","10001","10001","10001"],
'N':["10001","10001","11001","10101","10011","10001","10001"],
'O':["01110","10001","10001","10001","10001","10001","01110"],
'P':["11110","10001","10001","11110","10000","10000","10000"],
'Q':["01110","10001","10001","10001","10101","10010","01101"],
'R':["11110","10001","10001","11110","10100","10010","10001"],
'S':["01111","10000","10000","01110","00001","00001","11110"],
'T':["11111","00100","00100","00100","00100","00100","00100"],
'U':["10001","10001","10001","10001","10001","10001","01110"],
'V':["10001","10001","10001","10001","10001","01010","00100"],
'W':["10001","10001","10001","10101","10101","10101","01010"],
'X':["10001","10001","01010","00100","01010","10001","10001"],
'Y':["10001","10001","10001","01010","00100","00100","00100"],
'Z':["11111","00001","00010","00100","01000","10000","11111"],
' ':["00000"]*7,
':':["00000","01100","01100","00000","01100","01100","00000"],
'-':["00000","00000","00000","11111","00000","00000","00000"],
'.':["00000","00000","00000","00000","00000","01100","01100"],
'/':["00000","00001","00010","00100","01000","10000","00000"],
'+':["00000","00100","00100","11111","00100","00100","00000"],
'>':["01000","00100","00010","00001","00010","00100","01000"],
}
CHARS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ :-./+>"
CODE = {c:i for i,c in enumerate(CHARS)}
SP = CODE[' ']

# ---------------------------------------------------------------- layout
# 480x272 screen. The 320x240 camera picture sits at (4,4) (see lcd_out.v).
# Each text line: (key, x, y, scale_log2, chars, colour). 8x8 cells, scale 1 = 2x.
PX = 334                                       # right-hand panel
LINES = [
    ("title1", PX,   6, 0, 18, "E8ECF2"),
    ("title2", PX,  18, 0, 18, "E8ECF2"),
    ("info1",  PX,  44, 0, 18, "9FD8FF"),
    ("info2",  PX,  56, 0, 18, "9FD8FF"),
    ("info3",  PX,  68, 0, 18, "9FD8FF"),
    ("split",  PX,  80, 0, 18, "9FD8FF"),
    ("hint1",  PX, 104, 0, 18, "7F8AA0"),
    ("hint2",  PX, 116, 0, 18, "7F8AA0"),
    ("hint3",  PX, 128, 0, 18, "7F8AA0"),
    ("hint4",  PX, 140, 0, 18, "7F8AA0"),
    ("hint5",  PX, 152, 0, 18, "7F8AA0"),
    ("face",   PX, 176, 0, 18, None),          # colour depends on face state
    ("status", PX, 236, 0, 18, None),          # colour depends on camera state
    ("fps",    PX, 248, 0, 18, "9FD8FF"),
    ("name",    4, 252, 1, 20, "FFB000"),      # effect name under the picture
]
STATIC = {
    "title1": "TANG PRIMER 20K",
    "title2": "FPGA IMAGE LAB",
    "hint1":  "S2:  NEXT EFFECT",       # button names as printed on the Dock
    "hint2":  "HOLD S2:  SPLIT",
    "hint3":  "S1:  SETTING",
    "hint4":  "HOLD S1:  FACES",
    "hint5":  "S0:  RESET",
}
NAMES = ["COLOR CAMERA","GRAYSCALE","NEGATIVE","GAUSSIAN BLUR","SHARPEN",
         "SOBEL EDGES","PENCIL SKETCH","THRESHOLD","EMBOSS","THERMAL MAP","CARTOON"]
PARAM_LABEL = {5:"GAIN ", 6:"GAIN ", 7:"LEVEL ", 10:"EDGES "}
STATUS = [("CAMERA SETUP...", "FFD040"), ("CAMERA OK", "60E070"),
          ("SCCB ERRORS", "FF5050"), ("CAMERA NO VIDEO", "FF5050")]   # 2: + error count
FACE = [("FACE DETECT OFF", "7F8AA0"), ("NO FACE", "FFD040"), ("FACE FOUND", "60E070")]  # + "nn/S" 

for k,x,y,s,n,c in LINES:
    assert x + (n << (3+s)) <= 480 and y + (8 << s) <= 272, k
    if k in STATIC: assert len(STATIC[k]) <= n, k
assert all(len(f"{i:02d}  {m}") <= 20 for i,m in enumerate(NAMES))
LNO = {k:i for i,(k,*_) in enumerate(LINES)}

def case_str(s, var, indent):
    return "\n".join(f"{indent}{i}: {var} = 6'd{CODE[c]};  // {c}" for i,c in enumerate(s) if c != ' ')

font=[]
for c in CHARS:
    for r,bits in enumerate(G[c]+["00000"]):
        v = int("0"+bits+"00",2)               # columns 1..5 of 8
        if v: font.append(f"        {{6'd{CODE[c]}, 3'd{r}}}: bits <= 8'h{v:02X};")

# layout: first matching box wins
lay=[]
for i,(k,x,y,s,n,c) in enumerate(LINES):
    w = n << (3+s); h = 8 << s
    lay.append(f"""        end else if (x >= 9'd{x} && x < 9'd{x+w} && y >= 9'd{y} && y < 9'd{y+h}) begin   // {k}
            hit <= 1'b1; line <= 4'd{i};
            idx <= (x - 9'd{x}) >> {3+s}; gcol <= (x - 9'd{x}) >> {s}; grow <= (y - 9'd{y}) >> {s};""")
lay_code="\n".join(lay).replace("        end else if","        if",1)

name_cases="\n".join(
    f"            4'd{m}: case (idx)\n{case_str(f'{m:02d}  {n}','nc','                ')}\n"
    f"                default: nc = SP;\n            endcase" for m,n in enumerate(NAMES))
pl_cases="\n".join(
    f"            4'd{m}: case (idx)\n{case_str(l,'pc','                ')}\n"
    f"                {len(l)}: pc = {{3'd0, param}} + 6'd1;   // shown as 1..8\n"
    f"                default: pc = SP;\n            endcase" for m,l in PARAM_LABEL.items())
st_cases="\n".join(
    f"            2'd{i}: case (idx)\n{case_str(t,'sc','                ')}\n"
    f"                default: sc = SP;\n            endcase" for i,(t,_) in enumerate(STATUS))
fa_cases="\n".join(
    f"            2'd{i}: case (idx)\n{case_str(t,'fac','                ')}\n"
    f"                default: fac = SP;\n            endcase" for i,(t,_) in enumerate(FACE))
static_blocks="\n".join(f"""    always @(*) begin                       // {k}
        case (idx)
{case_str(STATIC[k], f's_{k}', '        ')}
        default: s_{k} = SP;
        endcase
    end""" for k in STATIC)
static_regs=", ".join(f"s_{k}" for k in STATIC)

line_mux=[]
for i,(k,*_) in enumerate(LINES):
    src={"info1":"i1c","info2":"i2c","info3":"i3c","split":"spc","status":"sc","fps":"fc","name":"nc","face":"fac"}.get(k, f"s_{k}")
    line_mux.append(f"        4'd{i}: code <= {src};")
col_mux=[]
for i,(k,x,y,s,n,c) in enumerate(LINES):
    if c: col_mux.append(f"        4'd{i}: color <= 24'h{c};")
    elif k == "status": col_mux.append(f"        4'd{i}: case (cam_state)\n" + "\n".join(
            f"                2'd{j}: color <= 24'h{cc};" for j,(_,cc) in enumerate(STATUS)) + "\n                endcase")
    else: col_mux.append(f"        4'd{i}: case (face_st)\n" + "\n".join(
            f"                2'd{j}: color <= 24'h{cc};" for j,(_,cc) in enumerate(FACE)) + "\n                default: color <= 24'hFFFFFF;\n                endcase")

v=f"""// -----------------------------------------------------------------------------
// osd_rom.v  -  GENERATED by tools/gen_osd.py, edit the script instead.
// Character set (6-bit codes): "{CHARS}"
// -----------------------------------------------------------------------------

// 8x8 font, registered output (1 clock latency)
module osd_font_rom (
    input            clk,
    input      [5:0] code,
    input      [2:0] row,
    output reg [7:0] bits      /* synthesis syn_romstyle = "logic" */  // bit 7 = leftmost pixel
);
    // kept in logic (not block RAM): the block RAMs are all in use
    always @(posedge clk) begin
        (* rom_style = "logic" *)
        case ({{code, row}})
{chr(10).join(font)}
        default: bits <= 8'h00;
        endcase
    end
endmodule

// Screen layout: which text line / character cell a pixel falls in.
// Registered output (1 clock latency).
module osd_layout (
    input            clk,
    input      [8:0] x,
    input      [8:0] y,
    output reg       hit,
    output reg [3:0] line,
    output reg [4:0] idx,
    output reg [2:0] gcol,
    output reg [2:0] grow
);
    always @(posedge clk) begin
        hit <= 1'b0; line <= 4'd0; idx <= 5'd0; gcol <= 3'd0; grow <= 3'd0;
{lay_code}
        end
    end
endmodule

// Character codes and colour of the text lines, registered (1 clock latency)
module osd_text (
    input             clk,
    input      [3:0]  line,
    input      [4:0]  idx,
    input      [3:0]  mode,
    input      [2:0]  param,
    input      [2:0]  color_cfg,     // [0] byte swap, [1] red/blue swap, [2] 1 = FPGA WB off
    input             split,
    input      [1:0]  cam_state,     // 0 setup, 1 ok, 2 SCCB errors, 3 no video
    input      [7:0]  fps_bcd,
    input      [11:0] err_bcd,
    input      [11:0] width_bcd,     // measured camera frame size
    input      [11:0] height_bcd,
    input      [1:0]  face_st,       // 0 off, 1 no face, 2 face found
    input      [7:0]  det_bcd,       // detection runs per second
    output reg [5:0]  code,
    output reg [23:0] color
);
    localparam [5:0] SP = 6'd{SP};
    reg [5:0] {static_regs};
    reg [5:0] nc, pc, sc, fc, i1c, i2c, i3c, spc, fac;
    // digit codes are the digit values; a leading zero becomes a space
    function [5:0] dig;  input [3:0] d; dig = {{2'b00, d}}; endfunction
    function [5:0] dlz;  input [3:0] d; dlz = (d == 4'd0) ? SP : {{2'b00, d}}; endfunction

{static_blocks}

    always @(*) begin                       // "NN  EFFECT NAME"
        nc = SP;
        case (mode)
{name_cases}
        default: nc = SP;
        endcase
    end

    always @(*) begin                       // "GAIN n" etc.
        pc = SP;
        case (mode)
{pl_cases}
        default: pc = SP;
        endcase
    end

    always @(*) begin                       // info line 1: byte order or parameter
        if (mode == 4'd0) begin
            if (color_cfg[0]) begin
                case (idx)
{case_str("BYTE ORDER LO-HI",'i1c','                ')}
                default: i1c = SP;
                endcase
            end else begin
                case (idx)
{case_str("BYTE ORDER HI-LO",'i1c','                ')}
                default: i1c = SP;
                endcase
            end
        end else i1c = pc;
    end

    always @(*) begin                       // info line 2: red/blue swap
        i2c = SP;
        if (mode == 4'd0) begin
            case (idx)
{case_str("R/B SWAP O",'i2c','            ')}
            10: i2c = color_cfg[1] ? 6'd{CODE['N']} : 6'd{CODE['F']};
            11: i2c = color_cfg[1] ? SP : 6'd{CODE['F']};
            default: i2c = SP;
            endcase
        end
    end

    always @(*) begin                       // info line 3: FPGA white balance
        i3c = SP;
        if (mode == 4'd0) begin
            case (idx)
{case_str("FPGA AWB O",'i3c','            ')}
            10: i3c = color_cfg[2] ? 6'd{CODE['F']} : 6'd{CODE['N']};
            11: i3c = color_cfg[2] ? 6'd{CODE['F']} : SP;
            default: i3c = SP;
            endcase
        end
    end

    always @(*) begin                       // split screen flag
        spc = SP;
        if (split) begin
            case (idx)
{case_str("SPLIT VIEW",'spc','            ')}
            default: spc = SP;
            endcase
        end
    end

    always @(*) begin                       // camera state (+ SCCB error count)
        sc = SP;
        case (cam_state)
{st_cases}
        endcase
        if (cam_state == 2'd2) begin
            if (idx == 5'd12) sc = dig(err_bcd[11:8]);
            if (idx == 5'd13) sc = dig(err_bcd[7:4]);
            if (idx == 5'd14) sc = dig(err_bcd[3:0]);
        end
    end

    always @(*) begin                       // face detection state + runs per second
        fac = SP;
        case (face_st)
{fa_cases}
        default: fac = SP;
        endcase
        if (face_st != 2'd0) begin
            if (idx == 5'd13) fac = dlz(det_bcd[7:4]);
            if (idx == 5'd14) fac = dig(det_bcd[3:0]);
            if (idx == 5'd15) fac = 6'd{CODE['/']};
            if (idx == 5'd16) fac = 6'd{CODE['S']};
        end
    end

    always @(*) begin                       // "NN FPS  WWWXHHH" (measured camera size)
        case (idx)
        0:  fc = dlz(fps_bcd[7:4]);
        1:  fc = dig(fps_bcd[3:0]);
{case_str("   FPS",'fc','        ')}
        8:  fc = dlz(width_bcd[11:8]);
        9:  fc = dig(width_bcd[7:4]);
        10: fc = dig(width_bcd[3:0]);
        11: fc = 6'd{CODE['X']};
        12: fc = dlz(height_bcd[11:8]);
        13: fc = dig(height_bcd[7:4]);
        14: fc = dig(height_bcd[3:0]);
        default: fc = SP;
        endcase
    end

    always @(posedge clk) begin
        case (line)
{chr(10).join(line_mux)}
        default: code <= SP;
        endcase
        case (line)
{chr(10).join(col_mux)}
        default: color <= 24'hFFFFFF;
        endcase
    end
endmodule
"""
here=os.path.dirname(os.path.abspath(__file__))
open(os.path.join(here,'..','src','osd_rom.v'),'w').write(v)
print("osd_rom.v written:", len(LINES), "text lines")
