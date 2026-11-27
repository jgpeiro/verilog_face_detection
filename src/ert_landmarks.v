// -----------------------------------------------------------------------------
// ert_landmarks.v  -  68-point face landmarks from dlib's regression trees.
//
// Uses the first cascade of dlib's shape_predictor_68_face_landmarks (first N
// trees, depth 3). In the first cascade the current shape is the mean shape,
// so every feature pixel sits at a fixed position inside the face rectangle:
//     p = rect_origin + feat_pos * rect_size
// Each tree compares two pixels per level (v1 - v2 > thr) and ends in a leaf
// holding 3 PCA coefficients; their sum over all trees (alpha) gives
//     shape = mean + sum_k alpha_k * basis_k
// The 68 points are converted to camera-crop pixels and written to the RAM.
// One shared 18x18 multiplier (a DSP block). Bit-exact with tools/golden.py.
// -----------------------------------------------------------------------------
module ert_landmarks (
    input             clk,
    input             rst_n,
    input             start,
    output reg        done,
    input      [9:0]  box_x,          // Q4 face box from the detector
    input      [9:0]  box_y,
    input      [9:0]  box_s,
    // model header
    input      [11:0] tree_base,
    input      [7:0]  n_trees,
    input      [11:0] feat_base,
    input      [11:0] shape_base,
    input      [7:0]  ks,
    input      [8:0]  kx,             // signed
    input      [8:0]  ky,             // signed
    // ROM
    output reg [11:0] rom_addr,
    input      [17:0] rom_q,
    // RAM port
    output reg [11:0] ram_addr,
    output reg        ram_we,
    output reg [8:0]  ram_din,
    input      [8:0]  ram_q
);
    localparam [11:0] PT_BASE = 12'd3840;

    localparam E_IDLE = 5'd0,  E_R1 = 5'd1,   E_R2 = 5'd2,   E_R3 = 5'd3,   E_R4 = 5'd4,
               E_TREE = 5'd5,  E_NODE = 5'd6, E_SPL = 5'd7,  E_FEAT = 5'd8, E_FX = 5'd9,
               E_FY = 5'd10,   E_PIX = 5'd11, E_PIX2 = 5'd12, E_THR = 5'd13, E_THR2 = 5'd14,
               E_LEAF = 5'd15, E_PT = 5'd16,  E_PTM = 5'd17, E_PTC = 5'd18, E_PTB = 5'd19,
               E_PTA = 5'd20, E_PTW = 5'd21, E_WAIT = 5'd22, E_MUL = 5'd23;

    reg [4:0]  state, ret_state;

    // shared multiplier: mp = ma * mb, result usable 2 clocks after loading ma/mb
    reg  signed [17:0] ma, mb;
    reg  signed [35:0] mp;
    always @(posedge clk) mp <= ma * mb;

    reg signed [12:0] l, t;            // rect origin, Q4 (may be negative)
    reg        [10:0] S;               // rect size, Q4
    reg signed [12:0] tmp;

    reg [7:0]  ti;
    reg [11:0] tb;                     // tree base address
    reg [2:0]  node;                   // 0..6 internal, 7..14 -> leaf
    reg [3:0]  ni;
    reg [8:0]  f1, f2;
    reg        second;                 // evaluating f2
    reg [8:0]  fpy;
    reg signed [12:0] px;
    reg        [8:0] v1;
    reg signed [13:0] a0, a1, a2;      // alpha accumulators

    // landmark loop (x then y for each point, one accumulator)
    reg [6:0]  pi_;
    reg [1:0]  k;
    reg        cy;                     // 0: x, 1: y
    reg [11:0] bptr;
    reg [8:0]  mxv, myv;
    reg signed [23:0] pacc;

    wire signed [13:0] alpha_k = (k == 2'd0) ? a0 : (k == 2'd1) ? a1 : a2;

    // pixel coordinate -> image index (round), bounds check
    wire signed [12:0] p_rnd = px + 13'sd8;
    wire signed [8:0]  xi = p_rnd >>> 4;
    wire signed [12:0] py_now = t + (mp >>> 8);
    wire signed [12:0] py_rnd = py_now + 13'sd8;
    wire signed [8:0]  yi = py_rnd >>> 4;
    wire        inb = (xi >= 0) && (xi < 64) && (yi >= 0) && (yi < 60);

    // final point -> camera crop pixels, clamped
    wire signed [12:0] q4 = ((cy ? t : l) + (mp >>> 8)) + 13'sd1;
    wire signed [11:0] qc = q4 >>> 1;
    wire [8:0] qclamp = qc[11] ? 9'd0 :
                        (!cy && qc > 12'sd511) ? 9'd511 :
                        ( cy && qc > 12'sd479) ? 9'd479 : qc[8:0];
    wire [8:0] bsel = cy ? rom_q[8:0] : rom_q[17:9];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= E_IDLE; ret_state <= E_IDLE; done <= 1'b0;
            rom_addr <= 0; ram_addr <= 0; ram_we <= 1'b0; ram_din <= 0;
            ma <= 0; mb <= 0; l <= 0; t <= 0; S <= 0; tmp <= 0;
            ti <= 0; tb <= 0; node <= 0; ni <= 0; f1 <= 0; f2 <= 0; second <= 0;
            fpy <= 0; px <= 0; v1 <= 0; a0 <= 0; a1 <= 0; a2 <= 0;
            pi_ <= 0; k <= 0; cy <= 0; bptr <= 0; mxv <= 0; myv <= 0; pacc <= 0;
        end else begin
            done   <= 1'b0;
            ram_we <= 1'b0;
            case (state)
            E_IDLE: if (start) begin
                ma <= {8'd0, box_s}; mb <= {10'd0, ks};
                a0 <= 0; a1 <= 0; a2 <= 0;
                ret_state <= E_R1; state <= E_MUL;
            end
            E_WAIT: state <= ret_state;                    // memory read latency
            E_MUL:  state <= ret_state;                    // multiplier latency
            // ---- dlib rectangle from the detector box
            E_R1: begin
                S  <= mp[18:8];
                ma <= {8'd0, box_s}; mb <= {{9{kx[8]}}, kx};
                ret_state <= E_R2; state <= E_MUL;
            end
            E_R2: begin
                tmp <= mp >>> 8;
                ma  <= {8'd0, box_s}; mb <= {{9{ky[8]}}, ky};
                ret_state <= E_R3; state <= E_MUL;
            end
            E_R3: begin
                l <= $signed({3'b0, box_x}) + $signed({4'b0, box_s[9:1]}) + tmp - $signed({3'b0, S[10:1]});
                t <= $signed({3'b0, box_y}) + $signed({4'b0, box_s[9:1]}) + (mp >>> 8) - $signed({3'b0, S[10:1]});
                ti <= 0; tb <= tree_base;
                state <= E_TREE;
            end
            // ---- trees
            E_TREE: begin
                if (ti == n_trees) begin
                    pi_ <= 0; state <= E_PT;
                end else begin node <= 0; ni <= 0; state <= E_NODE; end
            end
            E_NODE: begin
                rom_addr <= tb + ni; ret_state <= E_SPL; state <= E_WAIT;
            end
            E_SPL: begin
                f1 <= rom_q[17:9]; f2 <= rom_q[8:0]; second <= 1'b0;
                rom_addr <= feat_base + rom_q[17:9];
                ret_state <= E_FEAT; state <= E_WAIT;
            end
            E_FEAT: begin                                  // feature position word
                ma <= {9'd0, rom_q[17:9]}; mb <= {7'd0, S};
                fpy <= rom_q[8:0];
                ret_state <= E_FX; state <= E_MUL;
            end
            E_FX: begin
                px <= l + (mp >>> 8);
                ma <= {9'd0, fpy}; mb <= {7'd0, S};
                ret_state <= E_FY; state <= E_MUL;
            end
            E_FY: begin                                    // xi from px, yi from mp
                ram_addr <= {yi[5:0], 6'd0} + xi[5:0];
                tmp <= inb ? 13'sd1 : 13'sd0;
                ret_state <= E_PIX; state <= E_WAIT;
            end
            E_PIX: begin
                if (!second) begin
                    v1 <= tmp[0] ? ram_q : 9'd0;
                    second <= 1'b1;
                    rom_addr <= feat_base + f2;
                    ret_state <= E_FEAT; state <= E_WAIT;
                end else begin
                    px <= $signed({4'b0, v1}) - $signed({4'b0, (tmp[0] ? ram_q : 9'd0)});  // v1 - v2
                    rom_addr <= tb + 12'd7 + ni[3:1];
                    ret_state <= E_THR; state <= E_WAIT;
                end
            end
            E_THR: begin
                if (px > (ni[0] ? $signed({{4{rom_q[8]}}, rom_q[8:0]}) : $signed({{4{rom_q[17]}}, rom_q[17:9]})))
                     ni <= {ni[2:0], 1'b0} + 4'd1;
                else ni <= {ni[2:0], 1'b0} + 4'd2;
                state <= E_THR2;
            end
            E_THR2: begin
                if (ni >= 4'd7) begin
                    rom_addr <= tb + 12'd11 + (ni - 4'd7);
                    ret_state <= E_LEAF; state <= E_WAIT;
                end else state <= E_NODE;
            end
            E_LEAF: begin
                a0 <= a0 + $signed(rom_q[17:12]);
                a1 <= a1 + $signed(rom_q[11:6]);
                a2 <= a2 + $signed(rom_q[5:0]);
                ti <= ti + 1'b1; tb <= tb + 12'd19;
                state <= E_TREE;
            end
            // ---- landmark points
            E_PT: begin
                if (pi_ == 7'd68) begin done <= 1'b1; state <= E_IDLE; end
                else begin
                    rom_addr <= shape_base + pi_;
                    ret_state <= E_PTM; state <= E_WAIT;
                end
            end
            E_PTM: begin
                mxv <= rom_q[17:9]; myv <= rom_q[8:0]; cy <= 1'b0;
                state <= E_PTC;
            end
            E_PTC: begin                                   // start x or y sum
                pacc <= 0; k <= 0;
                bptr <= shape_base + 12'd68 + pi_;
                rom_addr <= shape_base + 12'd68 + pi_;
                ret_state <= E_PTB; state <= E_WAIT;
            end
            E_PTB: begin
                ma <= {{4{alpha_k[13]}}, alpha_k}; mb <= {{9{bsel[8]}}, bsel};
                ret_state <= E_PTA; state <= E_MUL;
            end
            E_PTA: begin
                if (k == 2'd2) begin
                    ma <= $signed({9'd0, cy ? myv : mxv}) + ((pacc + mp) >>> 10);
                    mb <= {7'd0, S};
                    ret_state <= E_PTW; state <= E_MUL;
                end else begin
                    pacc <= pacc + mp;
                    k <= k + 1'b1;
                    bptr <= bptr + 12'd68;
                    rom_addr <= bptr + 12'd68;
                    ret_state <= E_PTB; state <= E_WAIT;
                end
            end
            E_PTW: begin                                   // l/t + n*S -> pixels
                ram_we <= 1'b1; ram_addr <= PT_BASE + {pi_, cy}; ram_din <= qclamp;
                if (cy) begin pi_ <= pi_ + 1'b1; state <= E_PT; end
                else begin cy <= 1'b1; state <= E_PTC; end
            end
            default: state <= E_IDLE;
            endcase
        end
    end
endmodule
