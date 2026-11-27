// -----------------------------------------------------------------------------
// face_engine.v  -  sequencer for the face pipeline (36 MHz domain on the
// Tang Primer 20K; ported from the Tang Nano 4K face lab).
//
//   boot : read ROM header (the camera is set up by ov2640_config, so the
//          camera table that is still in the ROM is not used here)
//   loop : capture 64x60 frame -> LBP detector -> (face) dlib landmark trees
//          -> write box / flags / 68 points to the shared RAM -> repeat
//
// A face that disappears is kept for HOLD_MISSES detections before the
// overlay is hidden. Successive boxes are averaged to reduce jitter.
// -----------------------------------------------------------------------------
module face_engine #(
    parameter HOLD_MISSES = 3,
    parameter LANDMARKS   = 1          // 0: face box only (saves ~800 LUTs + 1 DSP)
)(
    input             clk,
    input             rst_n,
    input             freeze,          // stop capturing, keep the last result (UI)
    // capture handshake with the camera front end (other clock domain)
    output reg        cap_req,
    input             cap_ack_a,
    // shared RAM port B
    output     [11:0] ram_addr,
    output            ram_we,
    output     [8:0]  ram_din,
    input      [8:0]  ram_q,
    // status
    output reg        face_valid,
    output reg [15:0] n_detections     // counts detection runs (debug / LED)
);
    // ---------------------------------------------------------------- ROM
    reg  [11:0] rom_addr;
    wire [17:0] rom_q;
    face_rom u_rom (.clk(clk), .addr(rom_addr), .q(rom_q));

    // ---------------------------------------------------------------- header
    reg [11:0] cam_base, stage_base, weak_base, tree_base, feat_base, shape_base;
    reg [4:0]  n_stages, min_hits;
    reg [7:0]  n_trees, ks;
    reg [8:0]  kx, ky;
    reg [2:0]  n_scales;

    // ---------------------------------------------------------------- blocks
    reg         det_start, ert_start;
    wire        det_done, det_found, ert_done;
    wire [11:0] det_rom, ert_rom;
    wire [9:0]  det_x, det_y, det_s;
    wire [11:0] det_ram_addr, ert_ram_addr;
    wire        det_ram_we, ert_ram_we;
    wire [8:0]  det_ram_din, ert_ram_din;
    reg  [9:0]  fbx, fby, fbs;                 // filtered face box (Q4)

    lbp_detector u_det (
        .clk(clk), .rst_n(rst_n), .start(det_start), .done(det_done), .found(det_found),
        .box_x(det_x), .box_y(det_y), .box_s(det_s),
        .stage_base(stage_base), .n_stages(n_stages), .weak_base(weak_base),
        .n_scales(n_scales), .min_hits(min_hits),
        .rom_addr(det_rom), .rom_q(rom_q),
        .ram_addr(det_ram_addr), .ram_we(det_ram_we), .ram_din(det_ram_din), .ram_q(ram_q));

    generate if (LANDMARKS) begin : g_ert
        ert_landmarks u_ert (
            .clk(clk), .rst_n(rst_n), .start(ert_start), .done(ert_done),
            .box_x(fbx), .box_y(fby), .box_s(fbs),
            .tree_base(tree_base), .n_trees(n_trees), .feat_base(feat_base), .shape_base(shape_base),
            .ks(ks), .kx(kx), .ky(ky),
            .rom_addr(ert_rom), .rom_q(rom_q),
            .ram_addr(ert_ram_addr), .ram_we(ert_ram_we), .ram_din(ert_ram_din), .ram_q(ram_q));
    end else begin : g_no_ert
        reg d;
        always @(posedge clk) d <= ert_start;
        assign ert_done = d;
        assign ert_rom = 12'd0; assign ert_ram_addr = 12'd0; assign ert_ram_we = 1'b0; assign ert_ram_din = 9'd0;
    end endgenerate

    // ---------------------------------------------------------------- sequencer
    localparam F_HDR = 4'd0, F_CFG = 4'd1, F_CFGW = 4'd2, F_CAP = 4'd3, F_CAPW = 4'd4,
               F_DET = 4'd5, F_DETW = 4'd6, F_ERT = 4'd7, F_ERTW = 4'd8, F_WR = 4'd9,
               F_CAPR = 4'd10;
    reg [3:0]  state;
    reg [4:0]  hcnt;
    reg        hv1;
    reg [4:0]  hidx;
    reg [1:0]  misses;
    reg [2:0]  wsel;
    reg [11:0] own_addr;
    reg        own_we;
    reg [8:0]  own_din;
    reg        own_rom;                        // header load owns the ROM

    reg [1:0]  ack_s;
    always @(posedge clk) ack_s <= {ack_s[0], cap_ack_a};
    wire cap_ack = ack_s[1];

    // port muxes
    always @(*) begin
        if (own_rom)                                  rom_addr = {7'd0, hcnt};
        else if (state == F_ERT || state == F_ERTW)   rom_addr = ert_rom;
        else                                          rom_addr = det_rom;
    end
    wire use_ert = (state == F_ERT || state == F_ERTW);
    wire use_det = (state == F_DET || state == F_DETW);
    assign ram_addr = use_ert ? ert_ram_addr : use_det ? det_ram_addr : own_addr;
    assign ram_we   = use_ert ? ert_ram_we   : use_det ? det_ram_we   : own_we;
    assign ram_din  = use_ert ? ert_ram_din  : use_det ? det_ram_din  : own_din;

    // box in camera-crop pixels (Q4 image units / 2)
    wire [10:0] bx1 = fbx + fbs, by1 = fby + fbs;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= F_HDR; hcnt <= 0; hv1 <= 0; hidx <= 0; own_rom <= 1'b1;
            cam_base <= 0; stage_base <= 0; weak_base <= 0; tree_base <= 0; feat_base <= 0;
            shape_base <= 0; n_stages <= 0; min_hits <= 0; n_trees <= 0; ks <= 0;
            kx <= 0; ky <= 0; n_scales <= 0;
            det_start <= 0; ert_start <= 0; cap_req <= 0;
            fbx <= 0; fby <= 0; fbs <= 0; misses <= 0; face_valid <= 1'b0;
            wsel <= 0; own_addr <= 0; own_we <= 0; own_din <= 0; n_detections <= 0;
        end else begin
            det_start <= 1'b0; ert_start <= 1'b0; own_we <= 1'b0;
            case (state)
            // header words 0..12 (address driven straight from hcnt: 1-clock latency)
            F_HDR: begin
                hv1 <= (hcnt < 13);
                if (hcnt < 13) hcnt <= hcnt + 1'b1;
                if (hv1) begin
                    case (hidx)
                    5'd0:  cam_base   <= rom_q[11:0];
                    5'd1:  stage_base <= rom_q[11:0];
                    5'd2:  n_stages   <= rom_q[4:0];
                    5'd3:  weak_base  <= rom_q[11:0];
                    5'd4:  tree_base  <= rom_q[11:0];
                    5'd5:  n_trees    <= rom_q[7:0];
                    5'd6:  feat_base  <= rom_q[11:0];
                    5'd7:  shape_base <= rom_q[11:0];
                    5'd8:  ks         <= rom_q[7:0];
                    5'd9:  kx         <= rom_q[8:0];
                    5'd10: ky         <= rom_q[8:0];
                    5'd11: min_hits   <= rom_q[4:0];
                    default: n_scales <= rom_q[2:0];
                    endcase
                    hidx <= hidx + 1'b1;
                    if (hidx == 5'd12) begin own_rom <= 1'b0; state <= F_CFG; end
                end
            end
            F_CFG, F_CFGW: state <= F_CAP;              // camera set up elsewhere
            // capture a frame (4-phase handshake)
            F_CAP:  if (!freeze && !cap_ack) begin cap_req <= 1'b1; state <= F_CAPW; end
            F_CAPW: if (cap_ack) begin cap_req <= 1'b0; state <= F_DET; end
            F_DET:  begin det_start <= 1'b1; state <= F_DETW; end
            F_DETW: if (det_done) begin
                n_detections <= n_detections + 1'b1;
                if (det_found) begin
                    misses <= 0;
                    if (face_valid) begin                         // smooth
                        fbx <= ({1'b0, fbx} + det_x + 1'b1) >> 1;
                        fby <= ({1'b0, fby} + det_y + 1'b1) >> 1;
                        fbs <= ({1'b0, fbs} + det_s + 1'b1) >> 1;
                    end else begin fbx <= det_x; fby <= det_y; fbs <= det_s; end
                    state <= F_ERT;
                end else begin
                    if (misses == HOLD_MISSES - 1) face_valid <= 1'b0;
                    else misses <= misses + 1'b1;
                    wsel <= 0; state <= F_WR;
                end
            end
            F_ERT:  begin ert_start <= 1'b1; state <= F_ERTW; end
            F_ERTW: if (ert_done) begin face_valid <= 1'b1; wsel <= 0; state <= F_WR; end
            // box + flag for the overlay
            F_WR: begin
                own_we <= 1'b1;
                own_addr <= 12'd3976 + wsel;
                case (wsel)
                3'd0: own_din <= fbx[9:1];
                3'd1: own_din <= fby[9:1];
                3'd2: own_din <= (bx1[10:1] > 10'd511) ? 9'd511 : bx1[9:1];
                3'd3: own_din <= (by1[10:1] > 10'd479) ? 9'd479 : by1[9:1];
                default: own_din <= {7'd0, LANDMARKS != 0, face_valid};   // bit1: points valid
                endcase
                if (wsel == 3'd4) state <= F_CAP;
                else wsel <= wsel + 1'b1;
            end
            default: state <= F_HDR;
            endcase
        end
    end
endmodule
