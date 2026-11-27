// -----------------------------------------------------------------------------
// frame_buffer.v
// 320x240 frame buffer in the FPGA's own block RAM (no DDR3, no vendor IP).
//
// 320x240 pixels at 16 bit would need 1.2 Mbit; the GW2A-18 has 46 x 18 Kbit.
// So the picture is stored like a JPEG/MPEG frame: full-resolution luma and
// quarter-resolution colour (4:2:0), using the lossless-integer colour
// transform of JPEG 2000 (no multipliers):
//
//     Y = (R + 2G + B) / 4      U = B - G      V = R - G
//     G = Y - (U + V) / 4       R = V + G      B = U + G
//
// One 36-bit word per 2x2 pixel block:  4 x Y (6 bit) + U (6 bit) + V (6 bit)
//   [35:30] Y top-left   [29:24] Y top-right   [23:18] Y bottom-left
//   [17:12] Y bottom-right   [11:6] U avg / 8   [5:0] V avg / 8   (signed)
// 160 x 120 words x 36 bit = 691 Kbit = 38 block RAMs (512x36 each).
// Luma is quantised to 6 bits with a 2x2 ordered dither (exact on average);
// the LCD's green channel has 6 bits, so luma loses nothing visible.
//
// Write side (camera PCLK): pixels in raster order with their (x, y).
//   The top row of each block pair is parked in a 160-entry line buffer;
//   the block word is written when its bottom-right pixel arrives.
// Read side (LCD clock): random access by (x, y), 2-clock latency.
// Single buffered: a frame being written while it is displayed can tear.
// -----------------------------------------------------------------------------
module frame_buffer (
    // write port: camera pixel clock
    input             wclk,
    input             w_de,
    input      [8:0]  w_x,              // 0..319
    input      [7:0]  w_y,              // 0..239
    input      [23:0] w_rgb,
    // read port: LCD pixel clock
    input             rclk,
    input             r_en,
    input      [8:0]  r_x,
    input      [7:0]  r_y,
    output reg        r_valid,          // 2 clocks after r_en
    output reg [23:0] r_rgb
);
    localparam WORDS = 160 * 120;

    // ============================================================ write side
    // ---- stage A: colour transform, luma dither
    wire [7:0] wr = w_rgb[23:16], wg = w_rgb[15:8], wb = w_rgb[7:0];
    wire [9:0] ysum = wr + {wg, 1'b0} + wb;
    wire [1:0] dith = {w_y[0] ^ w_x[0], w_y[0]};     // 2x2 Bayer: 0 2 / 3 1
    wire [8:0] yd   = ysum[9:2] + dith;
    wire [5:0] y6   = yd[8] ? 6'd63 : yd[7:2];

    reg              a_de;
    reg  [8:0]       a_x;
    reg  [7:0]       a_y;
    reg  [5:0]       a_y6;
    reg  signed [8:0] a_u, a_v;

    always @(posedge wclk) begin
        a_de <= w_de && (w_x < 9'd320) && (w_y < 8'd240);
        a_x  <= w_x;
        a_y  <= w_y;
        a_y6 <= y6;
        a_u  <= $signed({1'b0, wb}) - $signed({1'b0, wg});
        a_v  <= $signed({1'b0, wr}) - $signed({1'b0, wg});
    end

    // ---- top-row line buffer: {Y left, Y right, U pair sum, V pair sum}
    reg [31:0] lb [0:255];
    reg [31:0] lbq;
    // read issued as soon as the bottom-row left pixel enters stage A
    always @(posedge wclk)
        if (w_de && w_y[0] && !w_x[0]) lbq <= lb[w_x[8:1]];

    // ---- stage B: pair up, combine with the parked top row
    reg  [5:0]        h_y;                // left pixel of the current pair
    reg  signed [8:0] h_u, h_v;

    wire signed [9:0]  pu = h_u + a_u;                    // pair sums
    wire signed [9:0]  pv = h_v + a_v;
    wire signed [10:0] u4 = $signed(lbq[19:10]) + pu;     // block sums
    wire signed [10:0] v4 = $signed(lbq[9:0])   + pv;
    wire signed [11:0] u4r = u4 + 12'sd16;                // round, / 32
    wire signed [11:0] v4r = v4 + 12'sd16;
    wire signed [6:0]  u7 = u4r[11:5];                    // -32..32
    wire signed [6:0]  v7 = v4r[11:5];
    wire [5:0]         uq = (u7 == 7'sd32) ? 6'd31 : u7[5:0];
    wire [5:0]         vq = (v7 == 7'sd32) ? 6'd31 : v7[5:0];

    reg               fb_we;
    reg  [14:0]       fb_wa;
    reg  [35:0]       fb_wd;
    wire [14:0]       blk_addr = {a_y[7:1], 7'd0} + {2'd0, a_y[7:1], 5'd0} + a_x[8:1]; // (y/2)*160 + x/2

    always @(posedge wclk) begin
        fb_we <= 1'b0;
        if (a_de) begin
            if (!a_x[0]) begin
                h_y <= a_y6; h_u <= a_u; h_v <= a_v;
            end else if (!a_y[0]) begin
                lb[a_x[8:1]] <= {h_y, a_y6, pu, pv};
            end else begin
                fb_we <= 1'b1;
                fb_wa <= blk_addr;
                fb_wd <= {lbq[31:26], lbq[25:20], h_y, a_y6, uq, vq};
            end
        end
    end

    // ============================================================ block RAM
    reg [35:0] mem [0:WORDS-1];
    always @(posedge wclk)
        if (fb_we) mem[fb_wa] <= fb_wd;

    // ============================================================ read side
    wire [14:0] r_addr = {r_y[7:1], 7'd0} + {2'd0, r_y[7:1], 5'd0} + r_x[8:1];
    reg  [35:0] rq;
    reg  [1:0]  sel1;
    reg         en1;
    always @(posedge rclk) begin
        rq   <= mem[r_addr];
        sel1 <= {r_y[0], r_x[0]};
        en1  <= r_en;
    end

    // ---- decode
    reg [5:0] ry6;
    always @(*) begin
        case (sel1)
        2'b00: ry6 = rq[35:30];
        2'b01: ry6 = rq[29:24];
        2'b10: ry6 = rq[23:18];
        2'b11: ry6 = rq[17:12];
        endcase
    end
    wire signed [10:0] dy = {3'b000, ry6, 2'b00};                  // 0..252
    wire signed [10:0] du = {{2{rq[11]}}, rq[11:6], 3'b000};       // -256..248
    wire signed [10:0] dv = {{2{rq[5]}},  rq[5:0],  3'b000};
    wire signed [10:0] uv = du + dv;
    wire signed [10:0] dg = dy - (uv >>> 2);
    wire signed [10:0] dr = dv + dg;
    wire signed [10:0] db = du + dg;

    function [7:0] clamp8;
        input signed [10:0] v;
        clamp8 = v[10] ? 8'd0 : (|v[9:8]) ? 8'd255 : v[7:0];
    endfunction

    always @(posedge rclk) begin
        r_valid <= en1;
        r_rgb   <= {clamp8(dr), clamp8(dg), clamp8(db)};
    end
endmodule
