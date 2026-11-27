// -----------------------------------------------------------------------------
// lbp_detector.v  -  OpenCV LBP cascade face detector on the 64x60 image.
//
// Sliding 24x24..54x54 windows (6 scales, step 2 px). For each window the
// cascade stages are evaluated with early rejection. Every weak classifier is
// a multi-block LBP feature: 3x3 blocks are summed straight from the image RAM
// (one pixel per clock, block by block), the 8-bit LBP code indexes a 256-bit LUT in ROM that
// picks one of two leaf values. Instead of an image pyramid the feature
// rectangles are scaled (x*m/4, m = 4..9).
//
// Up to 32 accepted windows are stored in RAM. The best-scoring one and all
// windows whose centre lies within half a window of it are averaged into the
// face box (Q4 fixed point, 64x60 image units). Bit-exact with tools/golden.py.
// ROM and RAM reads have 2 clocks latency (registered address + registered data).
// -----------------------------------------------------------------------------
module lbp_detector (
    input             clk,
    input             rst_n,
    input             start,
    output reg        done,           // 1-clock pulse
    output reg        found,
    output reg [9:0]  box_x,          // Q4
    output reg [9:0]  box_y,
    output reg [9:0]  box_s,
    // model header
    input      [11:0] stage_base,
    input      [4:0]  n_stages,
    input      [11:0] weak_base,
    input      [2:0]  n_scales,
    input      [4:0]  min_hits,
    // ROM
    output reg [11:0] rom_addr,
    input      [17:0] rom_q,
    // RAM port
    output reg [11:0] ram_addr,
    output reg        ram_we,
    output reg [8:0]  ram_din,
    input      [8:0]  ram_q
);
    localparam [11:0] HIT_BASE = 12'd3984;
    localparam [5:0]  MAX_HITS = 6'd32;

    localparam D_IDLE = 5'd0,  D_SCALE = 5'd1,  D_SCALE2 = 5'd2,  D_WIN = 5'd3,
               D_STAGE = 5'd4, D_STAGE2 = 5'd5, D_HDR = 5'd6,     D_FEAT = 5'd7,
               D_SUM = 5'd8,   D_SUM0 = 5'd9,   D_LUT = 5'd11,
               D_LUT2 = 5'd12, D_STEND = 5'd13, D_HIT = 5'd14,    D_NEXT = 5'd15,
               D_GRP = 5'd16,  D_GRP2 = 5'd17,  D_DIV = 5'd18,    D_FIN = 5'd19,
               D_WAIT = 5'd20;

    reg [4:0]  state, ret_state;
    reg [1:0]  wcnt;

    // scan position
    reg [2:0]  si;
    reg [3:0]  m;
    reg [6:0]  xmax, ymax;
    reg [5:0]  wx, wy;

    // cascade
    reg [4:0]  st, wk, nweak;
    reg signed [12:0] thr;
    reg signed [12:0] acc;
    reg [11:0] wa;
    reg [31:0] hdr;
    reg [4:0]  jiss, jrcv;
    reg        rv1, rv2;

    // scaled feature rectangle
    wire [4:0] h_fx = hdr[17:13], h_fy = hdr[12:8];
    wire [3:0] h_fw = hdr[7:4],   h_fh = hdr[3:0];
    wire signed [6:0] leaf0 = hdr[24:18], leaf1 = hdr[31:25];
    // one small shared multiplier, the 4 fields are scaled one per clock
    reg  [1:0] fsel;
    wire [4:0] fval = (fsel == 2'd0) ? h_fx : (fsel == 2'd1) ? h_fy :
                      (fsel == 2'd2) ? {1'b0, h_fw} : {1'b0, h_fh};
    wire [8:0] fscaled = fval * m + 9'd2;            // (v*m + 2) >> 2
    reg  [5:0] fxs, fys;
    reg  [4:0] fws, fhs;

    // block-sum loop: one 3x3 block at a time, centre first, then the 8
    // neighbours in OpenCV bit order (one accumulator, one comparator)
    reg [3:0]  blk;
    reg [11:0] row_addr;
    reg [4:0]  bc, br;                // column / row inside the block
    reg        last_issue;
    reg        pv1, pv2;
    reg [17:0] bacc, center;
    reg [7:0]  code;
    // block offsets inside the 3x3 grid for blk = 0..8
    wire [1:0] bi = (blk == 4'd0 || blk == 4'd2 || blk == 4'd6) ? 2'd1 :
                    (blk == 4'd3 || blk == 4'd4 || blk == 4'd5) ? 2'd2 : 2'd0;
    wire [1:0] bj = (blk == 4'd0 || blk == 4'd4 || blk == 4'd8) ? 2'd1 :
                    (blk == 4'd5 || blk == 4'd6 || blk == 4'd7) ? 2'd2 : 2'd0;
    wire [5:0] offx = (bi == 2'd0) ? 6'd0 : (bi == 2'd1) ? {1'b0, fws} : {fws, 1'b0};
    wire [5:0] offy = (bj == 2'd0) ? 6'd0 : (bj == 2'd1) ? {1'b0, fhs} : {fhs, 1'b0};
    wire [5:0] blk_y = wy + fys + offy;
    wire [5:0] blk_x = wx + fxs + offx;

    // hits / grouping
    reg [5:0]  nh, gi;
    reg        has_best;
    reg signed [12:0] best_sc;
    reg [5:0]  bx, by, bws;
    reg [1:0]  gsub;
    reg [5:0]  gx, gy, gws;
    reg [5:0]  gn;
    reg [10:0] sx, sy, ss;
    // divider
    reg [1:0]  dsel;
    reg [14:0] dnum, dq;
    reg [5:0]  drem_cnt;
    reg [5:0]  drem;

    wire [5:0] ws_cur = {m, 1'b0} + {m, 2'b00};      // 6*m (m <= 9 -> 54)

    // grouping test (doubled centres)
    wire signed [9:0] dcx = ({2'b0, gx, 1'b0} + gws) - ({2'b0, bx, 1'b0} + bws);
    wire signed [9:0] dcy = ({2'b0, gy, 1'b0} + gws) - ({2'b0, by, 1'b0} + bws);
    wire [9:0] adcx = dcx[9] ? -dcx : dcx;
    wire [9:0] adcy = dcy[9] ? -dcy : dcy;
    wire       in_grp = (adcx < {4'b0, bws}) && (adcy < {4'b0, bws});

    // restoring divider step (num * 16 / n)
    wire [6:0] dtrial = {drem, dnum[14]} - {1'b0, gn};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= D_IDLE; done <= 1'b0; found <= 1'b0;
            box_x <= 0; box_y <= 0; box_s <= 0;
            rom_addr <= 0; ram_addr <= 0; ram_we <= 1'b0; ram_din <= 0;
            si <= 0; m <= 0; xmax <= 0; ymax <= 0; wx <= 0; wy <= 0;
            st <= 0; wk <= 0; nweak <= 0; thr <= 0; acc <= 0; wa <= 0; hdr <= 0;
            jiss <= 0; jrcv <= 0; rv1 <= 0; rv2 <= 0;
            fxs <= 0; fys <= 0; fws <= 0; fhs <= 0; fsel <= 0;
            blk <= 0; row_addr <= 0; bc <= 0; br <= 0; last_issue <= 0; pv1 <= 0; pv2 <= 0;
            bacc <= 0; center <= 0; code <= 0;
            nh <= 0; gi <= 0; has_best <= 0; best_sc <= 0; bx <= 0; by <= 0; bws <= 0;
            gsub <= 0; gx <= 0; gy <= 0; gws <= 0; gn <= 0; sx <= 0; sy <= 0; ss <= 0;
            dsel <= 0; dnum <= 0; dq <= 0; drem_cnt <= 0; drem <= 0;
            ret_state <= D_IDLE; wcnt <= 0;
        end else begin
            done   <= 1'b0;
            ram_we <= 1'b0;
            case (state)
            // ------------------------------------------------------------ start
            D_IDLE: if (start) begin
                si <= 0; nh <= 0; has_best <= 1'b0; state <= D_SCALE;
            end
            D_WAIT: begin                         // generic 1-clock wait for read data
                state <= ret_state;
            end
            D_SCALE: begin                        // scale table word at 16 + si
                rom_addr <= 12'd16 + si; ret_state <= D_SCALE2; state <= D_WAIT;
            end
            D_SCALE2: begin
                m <= rom_q[17:14]; xmax <= rom_q[13:7]; ymax <= rom_q[6:0];
                wx <= 0; wy <= 0; state <= D_WIN;
            end
            // ------------------------------------------------------------ window
            D_WIN: begin
                st <= 0; wa <= weak_base; state <= D_STAGE;
            end
            D_STAGE: begin
                rom_addr <= stage_base + st; ret_state <= D_STAGE2; state <= D_WAIT;
            end
            D_STAGE2: begin
                nweak <= rom_q[17:13]; thr <= rom_q[12:0]; acc <= 0; wk <= 0;
                jiss <= 0; jrcv <= 0; rv1 <= 0; rv2 <= 0; state <= D_HDR;
            end
            // gather the 32-bit weak header from bits [17:16] of its 16 words
            D_HDR: begin
                rv1 <= (jiss < 16);
                rv2 <= rv1;
                if (jiss < 16) begin rom_addr <= wa + jiss; jiss <= jiss + 1'b1; end
                if (rv2) begin
                    hdr  <= {rom_q[17:16], hdr[31:2]};
                    jrcv <= jrcv + 1'b1;
                    if (jrcv == 15) state <= D_FEAT;
                end
            end
            D_FEAT: begin                         // scale the rectangle (4 clocks)
                case (fsel)
                2'd0: fxs <= fscaled[7:2];
                2'd1: fys <= fscaled[7:2];
                2'd2: fws <= (fscaled[7:2] == 0) ? 5'd1 : fscaled[6:2];
                default: fhs <= (fscaled[7:2] == 0) ? 5'd1 : fscaled[6:2];
                endcase
                fsel <= fsel + 1'b1;
                if (fsel == 2'd3) begin blk <= 0; state <= D_SUM0; end
            end
            D_SUM0: begin                         // start block 'blk'
                row_addr <= {blk_y, 6'd0} + blk_x;
                bc <= 0; br <= 0; bacc <= 0; pv1 <= 0; pv2 <= 0; last_issue <= 0;
                state <= D_SUM;
            end
            // one pixel per clock over the block
            D_SUM: begin
                pv1 <= !last_issue; pv2 <= pv1;
                if (!last_issue) begin
                    ram_addr <= row_addr + bc;
                    if (bc == fws - 1) begin
                        bc <= 0; row_addr <= row_addr + 12'd64;
                        if (br == fhs - 1) last_issue <= 1'b1;
                        else br <= br + 1'b1;
                    end else bc <= bc + 1'b1;
                end
                if (pv2) bacc <= bacc + ram_q;
                if (last_issue && !pv1 && !pv2) begin
                    if (blk == 4'd0) center <= bacc;
                    else code <= {code[6:0], bacc >= center};
                    if (blk == 4'd8) state <= D_LUT;
                    else begin blk <= blk + 1'b1; state <= D_SUM0; end
                end
            end
            D_LUT: begin
                rom_addr <= wa + code[7:4]; ret_state <= D_LUT2; state <= D_WAIT;
            end
            D_LUT2: begin
                acc <= acc + (rom_q[code[3:0]] ? leaf0 : leaf1);
                wa  <= wa + 12'd16;
                if (wk == nweak - 1) state <= D_STEND;
                else begin
                    wk <= wk + 1'b1; jiss <= 0; jrcv <= 0; rv1 <= 0; rv2 <= 0; state <= D_HDR;
                end
            end
            D_STEND: begin
                if (acc < thr) state <= D_NEXT;                       // rejected
                else if (st == n_stages - 1) begin                    // accepted
                    if (nh < MAX_HITS) begin
                        if (!has_best || (acc - thr) > best_sc) begin
                            has_best <= 1'b1; best_sc <= acc - thr;
                            bx <= wx; by <= wy; bws <= ws_cur;
                        end
                        gsub <= 0; state <= D_HIT;
                    end else state <= D_NEXT;
                end else begin st <= st + 1'b1; state <= D_STAGE; end
            end
            D_HIT: begin                          // store x, y, size
                ram_we   <= 1'b1;
                ram_addr <= HIT_BASE + {nh, 1'b0} + nh + gsub;
                ram_din  <= (gsub == 0) ? {3'b0, wx} : (gsub == 1) ? {3'b0, wy} : {3'b0, ws_cur};
                if (gsub == 2'd2) begin nh <= nh + 1'b1; state <= D_NEXT; end
                else gsub <= gsub + 1'b1;
            end
            D_NEXT: begin
                if ({1'b0, wx} + 7'd2 <= xmax) begin wx <= wx + 6'd2; state <= D_WIN; end
                else if ({1'b0, wy} + 7'd2 <= ymax) begin wx <= 0; wy <= wy + 6'd2; state <= D_WIN; end
                else if (si == n_scales - 1) begin
                    gi <= 0; gn <= 0; sx <= 0; sy <= 0; ss <= 0; gsub <= 0;
                    state <= has_best ? D_GRP : D_FIN;
                end else begin si <= si + 1'b1; state <= D_SCALE; end
            end
            // ------------------------------------------------------------ grouping
            D_GRP: begin                          // read hit gi: x, y, size
                if (gi == nh) begin
                    if (gn < min_hits) state <= D_FIN;
                    else begin
                        dsel <= 0; dnum <= {sx, 4'b0}; dq <= 0; drem <= 0; drem_cnt <= 0;
                        state <= D_DIV;
                    end
                end else begin
                    ram_addr <= HIT_BASE + {gi, 1'b0} + gi + gsub;
                    ret_state <= D_GRP2; state <= D_WAIT;
                end
            end
            D_GRP2: begin
                case (gsub)
                2'd0: begin gx  <= ram_q[5:0]; gsub <= 2'd1; state <= D_GRP; end
                2'd1: begin gy  <= ram_q[5:0]; gsub <= 2'd2; state <= D_GRP; end
                default: begin gws <= ram_q[5:0]; gsub <= 2'd3; end
                endcase
                if (gsub == 2'd3) begin                       // all three loaded
                    if (in_grp) begin
                        gn <= gn + 1'b1; sx <= sx + gx; sy <= sy + gy; ss <= ss + gws;
                    end
                    gi <= gi + 1'b1; gsub <= 0; state <= D_GRP;
                end
            end
            // restoring division: dq = dnum / gn  (dnum = sum * 16)
            D_DIV: begin
                if (drem_cnt == 15) begin
                    case (dsel)
                    2'd0: begin box_x <= dq[9:0]; dnum <= {sy, 4'b0}; end
                    2'd1: begin box_y <= dq[9:0]; dnum <= {ss, 4'b0}; end
                    default: box_s <= dq[9:0];
                    endcase
                    dq <= 0; drem <= 0; drem_cnt <= 0;
                    if (dsel == 2'd2) begin found <= 1'b1; done <= 1'b1; state <= D_IDLE; end
                    else dsel <= dsel + 1'b1;
                end else begin
                    if (!dtrial[6]) begin drem <= dtrial[5:0]; dq <= {dq[13:0], 1'b1}; end
                    else            begin drem <= {drem[4:0], dnum[14]}; dq <= {dq[13:0], 1'b0}; end
                    dnum <= {dnum[13:0], 1'b0};
                    drem_cnt <= drem_cnt + 1'b1;
                end
            end
            D_FIN: begin found <= 1'b0; done <= 1'b1; state <= D_IDLE; end
            default: state <= D_IDLE;
            endcase
        end
    end
endmodule
