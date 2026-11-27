// -----------------------------------------------------------------------------
// cam_pipeline.v
// Real-time image processing on the OV2640 pixel stream.
// Runs entirely in the camera PCLK domain, no frame store:
//
//   RGB565 bytes (320x240, two bytes per pixel, from the camera's own DSP)
//        -> byte pairing -> optional FPGA white balance -> RGB + luma
//        -> 3x3 luma window (line buffer) -> filter bank -> effect mux
//        -> RGB888 pixels with their (x, y) position for the frame buffer
//
// A pixel is complete on every second PCLK of a line: stages 3..8 carry a
// valid flag and the 3x3 window / line buffer only advance on valid pixels.
// Line buffer: 512x16 (two luma lines).
// The output picture is shifted by one pixel/line relative to the camera
// image; the first rows/columns (whose 3x3 window would see stale data) are
// blanked.
//
// The colour setup (S1 in effect 0) can swap the byte order and red/blue,
// in case a camera module sends them the other way round, and switch on a
// gray-world white balance in the FPGA on top of the camera's own.
//
// Effects (mode):
//   0 COLOR        camera colour (+ optional FPGA white balance)
//   1 GRAYSCALE    luma
//   2 NEGATIVE     inverted colour
//   3 BLUR         3x3 Gaussian
//   4 SHARPEN      5-point Laplacian sharpen
//   5 SOBEL        edge magnitude          (param = gain)
//   6 SKETCH       inverted edges          (param = gain)
//   7 THRESHOLD    binary                  (param = level)
//   8 EMBOSS       relief
//   9 THERMAL      false-colour (jet) map
//  10 CARTOON      posterised colour + black outlines (param = edge amount)
// -----------------------------------------------------------------------------
module cam_pipeline #(
    parameter W = 320,                 // output pixels per line
    parameter H = 240                  // output lines per frame
)(
    input             clk,             // camera PCLK
    input             rst_n,           // async assert, sync release in this domain
    input             vsync,
    input             href,
    input      [7:0]  pixdata,         // DVP D7..D0
    // settings from the UI clock domain (re-synchronised here)
    input      [3:0]  mode_a,
    input      [2:0]  param_a,
    input      [2:0]  color_cfg_a,     // [0] byte swap, [1] red/blue swap, [2] 1 = FPGA WB off
    input             split_a,
    // processed stream: one pixel per o_de, at (o_x, o_y), raster order
    output reg        o_vs,            // camera VSYNC, delayed (either polarity)
    output reg        o_de,
    output reg [8:0]  o_x,
    output reg [7:0]  o_y,
    output reg [23:0] o_rgb,           // 8:8:8
    // camera luma stream for the face detector (stage 3, before the effects)
    output            l_v,
    output     [8:0]  l_x,
    output     [8:0]  l_y,
    output     [7:0]  l_y8,
    output            l_frame_evt,     // any camera VSYNC edge
    // measured camera frame geometry (for the status display)
    output reg [10:0] line_bytes,      // bytes (PCLKs with HREF high) in the last line
    output reg [9:0]  frame_lines,     // lines in the last frame
    output     [7:0]  awb_gain_r,      // Q2.6 gains, for debugging
    output     [7:0]  awb_gain_b
);
    localparam M_COLOR = 4'd0,  M_GRAY = 4'd1,  M_NEG    = 4'd2,  M_BLUR   = 4'd3,
               M_SHARP = 4'd4,  M_SOBEL = 4'd5, M_SKETCH = 4'd6,  M_THRESH = 4'd7,
               M_EMBOSS = 4'd8, M_THERMAL = 4'd9, M_CARTOON = 4'd10;

    // ------------------------------------------------------------ settings CDC
    reg [10:0] cfg_s1, cfg_s2;
    always @(posedge clk) begin
        cfg_s1 <= {split_a, color_cfg_a, param_a, mode_a};
        cfg_s2 <= cfg_s1;
    end
    wire [3:0] mode      = cfg_s2[3:0];
    wire [2:0] param     = cfg_s2[6:4];
    wire       byte_swap = cfg_s2[7];
    wire       rb_swap   = cfg_s2[8];
    wire       awb_off   = cfg_s2[9];
    wire       split     = cfg_s2[10];

    // ------------------------------------------------------------ stage 0: input
    reg       href0, vs0;
    reg [7:0] raw0;
    reg [9:0] x0, y0;
    wire      frame_evt = (vsync != vs0);          // any VSYNC edge (polarity-agnostic)

    always @(posedge clk) begin
        href0 <= href;
        vs0   <= vsync;
        raw0  <= pixdata;
        x0    <= href0 ? x0 + 10'd1 : 10'd0;     // byte index of raw0 in its line
        if (frame_evt)          y0 <= 10'd0;
        else if (href0 && !href) y0 <= y0 + 10'd1;
    end

    // ---- frame geometry measurement
    reg [10:0] bcnt;
    reg [9:0]  lcnt;
    always @(posedge clk) begin
        bcnt <= href ? bcnt + 11'd1 : 11'd0;
        if (href0 && !href) line_bytes <= bcnt;
        if (frame_evt) begin
            if (lcnt != 10'd0) frame_lines <= lcnt;
            lcnt <= 10'd0;
        end else if (href0 && !href) lcnt <= lcnt + 10'd1;
    end

    // ------------------------------------------------------------ stage 1: byte pairing
    // RGB565, first byte = R4..R0 G5..G3, second byte = G2..G0 B4..B0
    reg [7:0]  first1;
    reg [15:0] p1;
    reg        v1, vs1;
    reg [8:0]  x1, y1;

    always @(posedge clk) begin
        first1 <= raw0;
        p1     <= byte_swap ? {raw0, first1} : {first1, raw0};
        v1     <= href0 && x0[0];
        x1     <= x0[9:1];
        y1     <= y0[8:0];
        vs1    <= vs0;
    end

    // ------------------------------------------------------------ stage 3: RGB888 + luma
    wire [7:0] e_r = {p1[15:11], p1[15:13]};
    wire [7:0] e_g = {p1[10:5],  p1[10:9]};
    wire [7:0] e_b = {p1[4:0],   p1[4:2]};
    wire [7:0] s_r = rb_swap ? e_b : e_r;
    wire [7:0] s_b = rb_swap ? e_r : e_b;
    wire [9:0] lsum = s_r + {e_g, 1'b0} + s_b;

    reg [7:0] r3, g3, b3, l3;
    reg       v3, vs3;
    reg [8:0] x3;
    reg [8:0] y3;

    always @(posedge clk) begin
        r3 <= s_r; g3 <= e_g; b3 <= s_b;
        l3 <= lsum[9:2];                 // (R + 2G + B) / 4
        v3 <= v1;
        x3 <= x1;
        y3 <= y1;
        vs3 <= vs1;
    end

    assign l_v = v3, l_x = x3, l_y = y3, l_y8 = l3, l_frame_evt = frame_evt;

    // ------------------------------------------------------------ stage 4: white balance
    reg  [7:0] gain_r, gain_b;           // Q2.6 (64 = 1.0)
    wire [7:0] gr = awb_off ? 8'd64 : gain_r;
    wire [7:0] gb = awb_off ? 8'd64 : gain_b;
    wire [15:0] r_mul = r3 * gr;
    wire [15:0] b_mul = b3 * gb;

    reg [7:0] r4, g4, b4, l4;
    reg       v4, vs4;
    reg [8:0] x4, y4;

    always @(posedge clk) begin
        r4 <= (|r_mul[15:14]) ? 8'd255 : r_mul[13:6];
        b4 <= (|b_mul[15:14]) ? 8'd255 : b_mul[13:6];
        g4 <= g3; l4 <= l3;
        v4 <= v3; vs4 <= vs3; x4 <= x3; y4 <= y3;
    end

    // Gray-world AWB: on a sparse 1-in-16 pixel grid (~4800 samples per frame)
    // accumulate (R-G) and (B-G); once per frame nudge the gains. While it is
    // switched off the gains rest at 1.0.
    localparam signed [22:0] AWB_TOL = 23'sd14000;   // ~3 levels avg: dead band
    localparam signed [22:0] AWB_BIG = 23'sd70000;   // ~15 levels avg: big step
    reg signed [22:0] acc_r, acc_b;
    wire sample = v4 && (x4[1:0] == 2'd0) && (y4[1:0] == 2'd0) && (x4 >= 9'd4) && (y4 >= 9'd4)
                     && (x4 < W) && (y4 < H);
    assign awb_gain_r = gain_r;
    assign awb_gain_b = gain_b;

    function [7:0] step_gain;            // acc > 0: channel too strong -> lower gain
        input [7:0]         g;
        input signed [22:0] acc;
        begin
            if      (acc >  AWB_BIG) step_gain = (g > 8'd20)  ? g - 8'd4 : g;
            else if (acc >  AWB_TOL) step_gain = (g > 8'd16)  ? g - 8'd1 : g;
            else if (acc < -AWB_BIG) step_gain = (g < 8'd251) ? g + 8'd4 : g;
            else if (acc < -AWB_TOL) step_gain = (g < 8'd255) ? g + 8'd1 : g;
            else                     step_gain = g;
        end
    endfunction

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            gain_r <= 8'd64; gain_b <= 8'd64;
            acc_r <= 0; acc_b <= 0;
        end else if (awb_off) begin
            gain_r <= 8'd64; gain_b <= 8'd64;
            acc_r <= 0; acc_b <= 0;
        end else if (frame_evt) begin    // in vertical blanking: pipeline is idle
            gain_r <= step_gain(gain_r, acc_r);
            gain_b <= step_gain(gain_b, acc_b);
            acc_r <= 0; acc_b <= 0;
        end else if (sample) begin
            acc_r <= acc_r + ($signed({1'b0, r4}) - $signed({1'b0, g4}));
            acc_b <= acc_b + ($signed({1'b0, b4}) - $signed({1'b0, g4}));
        end
    end

    // ------------------------------------------------------------ stage 5: luma line buffer
    reg [15:0] lb_luma [0:511];          // {luma(y-1), luma(y-2)} per column
    reg [15:0] lq5;
    reg [7:0]  l5;
    reg [23:0] rgb5;
    reg        v5, vs5;
    reg [8:0]  x5, y5;

    always @(posedge clk) begin
        lq5 <= lb_luma[x4];
        if (v5) lb_luma[x5] <= {l5, lq5[15:8]};
        l5 <= l4; rgb5 <= {r4, g4, b4};
        v5 <= v4; vs5 <= vs4; x5 <= x4; y5 <= y4;
    end

    // ------------------------------------------------------------ stage 6: 3x3 window
    // rows: t = y-2, m = y-1, d = y ; columns: 0 = x-2, 1 = x-1, 2 = x
    // Advances only on valid (binned) pixels.
    reg [7:0]  t0, t1, t2, m0, m1, m2, d0, d1, d2;
    reg [23:0] rgb5d, rgb6;              // colour aligned to the centre column
    reg        v6, vs6;
    reg [8:0]  x6, y6;

    always @(posedge clk) begin
        if (v5) begin
            t2 <= lq5[7:0];  t1 <= t2; t0 <= t1;
            m2 <= lq5[15:8]; m1 <= m2; m0 <= m1;
            d2 <= l5;        d1 <= d2; d0 <= d1;
            rgb5d <= rgb5; rgb6 <= rgb5d;
            x6 <= x5; y6 <= y5;
        end
        v6 <= v5; vs6 <= vs5;
    end

    // ------------------------------------------------------------ stage 7: filter bank
    wire signed [11:0] gx = ({2'b0,t2} + {1'b0,m2,1'b0} + {2'b0,d2})
                          - ({2'b0,t0} + {1'b0,m0,1'b0} + {2'b0,d0});
    wire signed [11:0] gy = ({2'b0,d0} + {1'b0,d1,1'b0} + {2'b0,d2})
                          - ({2'b0,t0} + {1'b0,t1,1'b0} + {2'b0,t2});
    wire [10:0] agx = gx[11] ? -gx : gx;
    wire [10:0] agy = gy[11] ? -gy : gy;

    wire [11:0] blur_sum = t0 + {t1,1'b0} + t2 + {m0,1'b0} + {m1,2'b0} + {m2,1'b0}
                         + d0 + {d1,1'b0} + d2;
    wire signed [12:0] sharp = $signed({3'b0, m1, 2'b0}) + $signed({5'b0, m1})
                             - $signed({5'b0, t1}) - $signed({5'b0, m0})
                             - $signed({5'b0, m2}) - $signed({5'b0, d1});
    wire [11:0] emb_hi = m2 + d2 + d1;           // lower-right neighbours
    wire [11:0] emb_lo = t0 + t1 + m0;           // upper-left neighbours
    wire [11:0] emb_e  = emb_hi - emb_lo;        // two's complement, +-765
    wire signed [11:0] emb = $signed({emb_e[11], emb_e[11:1]}) + 12'sd128;

    reg [11:0] mag7;
    reg [7:0]  blur7, sharp7, emb7, c7;
    reg [23:0] rgb7;
    reg        v7, vs7, border7;
    reg [8:0]  x7, xc7;
    reg [8:0]  y7;

    always @(posedge clk) begin
        mag7   <= agx + agy;
        blur7  <= blur_sum[11:4];
        sharp7 <= sharp[12] ? 8'd0 : (|sharp[11:8]) ? 8'd255 : sharp[7:0];
        emb7   <= emb[11] ? 8'd0 : (|emb[10:8]) ? 8'd255 : emb[7:0];
        c7     <= m1;
        rgb7   <= rgb6;
        x7     <= x6;
        y7     <= y6;
        xc7    <= x6 - 9'd1;
        border7 <= (x6 < 9'd3) || (y6 < 9'd3);     // window touches stale data
        v7 <= v6; vs7 <= vs6;
    end

    // ------------------------------------------------------------ stage 8: effect mux
    wire [7:0] r7 = rgb7[23:16], g7 = rgb7[15:8], b7 = rgb7[7:0];

    wire [14:0] edge_scaled = mag7 * ({1'b0, param} + 4'd1);       // gain (param+1)/4
    wire [7:0]  edge8 = (|edge_scaled[14:10]) ? 8'd255 : edge_scaled[9:2];
    wire [8:0]  thresh_lvl = {1'b0, param, 5'b0} + 9'd16;          // 16..240
    wire [11:0] cartoon_thr = {4'b0, ~param, 5'b0} + 12'd32;        // 256..32
    wire [7:0]  tf = {c7[5:0], 2'b00};                               // thermal ramp

    reg [23:0] fx;                       // effect result, 8:8:8
    always @(*) begin
        case (mode)
        M_COLOR:   fx = rgb7;
        M_GRAY:    fx = {3{c7}};
        M_NEG:     fx = ~rgb7;
        M_BLUR:    fx = {3{blur7}};
        M_SHARP:   fx = {3{sharp7}};
        M_SOBEL:   fx = {3{edge8}};
        M_SKETCH:  fx = {3{~edge8}};
        M_THRESH:  fx = ({1'b0, c7} > thresh_lvl) ? 24'hFFFFFF : 24'h000000;
        M_EMBOSS:  fx = {3{emb7}};
        M_THERMAL: case (c7[7:6])                                   // blue>cyan>green>yellow>red
                   2'd0: fx = {8'd0,   tf,       8'd255};
                   2'd1: fx = {8'd0,   8'd255,   ~tf};
                   2'd2: fx = {tf,     8'd255,   8'd0};
                   2'd3: fx = {8'd255, ~tf,      8'd0};
                   endcase
        M_CARTOON: fx = (mag7 > cartoon_thr) ? 24'h000000
                      : {r7[7:6], r7[7:6], r7[7:6], r7[7:6],
                         g7[7:6], g7[7:6], g7[7:6], g7[7:6],
                         b7[7:6], b7[7:6], b7[7:6], b7[7:6]};
        default:   fx = rgb7;
        endcase
    end

    // Split screen: original colour on the left, effect on the right.
    wire [23:0] px = border7                           ? 24'h000000 :
                     (split && xc7 == W/2)             ? 24'hFFFFFF :
                     (split && xc7 <  W/2)             ? rgb7       : fx;

    always @(posedge clk) begin
        o_rgb <= px;
        o_de  <= v7 && (x7 < W) && (y7 < H);
        o_x   <= x7;
        o_y   <= y7[7:0];
        o_vs  <= vs7;
    end
endmodule
