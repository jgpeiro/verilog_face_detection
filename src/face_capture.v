// -----------------------------------------------------------------------------
// face_capture.v  -  camera PCLK domain.
//
// On request from the face engine, downscales one camera frame into the
// 64x60 detector image in face_ram (port A):
//   central 256x240 of the 320x240 luma picture (columns 32..287),
//   4x4 blocks, pixel = sum over 4 rows of (4-pixel sum / 8)
// That is the same value scale (about 2x the mean luma, 9 bits) as the
// Tang Nano 4K face lab, which used 8x8 blocks of a 640x480 frame.
// Each block row is added with a read-modify-write (2 clocks; a 4-pixel
// group spans 8 clocks).
// Bit-exact with tools/golden.py downscale320().
// -----------------------------------------------------------------------------
module face_capture (
    input             clk,             // camera PCLK
    input             rst_n,
    input             frame_evt,       // any camera VSYNC edge
    // luma stream from cam_pipeline (one pixel per l_v)
    input             l_v,
    input      [8:0]  l_x,
    input      [8:0]  l_y,
    input      [7:0]  l_y8,            // luma
    // capture handshake (engine clock domain)
    input             cap_req_a,
    output reg        cap_ack,
    // face_ram port A
    output     [11:0] ram_addr,
    output            ram_we,
    output     [8:0]  ram_din,
    input      [8:0]  ram_q
);
    reg [2:0] req_s;
    always @(posedge clk) req_s <= {req_s[1:0], cap_req_a};
    wire cap_req = req_s[2];

    // ---------------------------------------------------------------- capture control
    localparam C_IDLE = 2'd0, C_ARM = 2'd1, C_CAP = 2'd2, C_DONE = 2'd3;
    reg [1:0] cst;
    reg       last_seen;
    reg [1:0] ds_st;                   // 1 = read slot, 2 = write slot
    wire      first_px  = l_v && (l_x == 9'd0) && (l_y == 9'd0);
    wire      cap_now   = (cst == C_CAP) || (cst == C_ARM && first_px);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin cst <= C_IDLE; cap_ack <= 1'b0; last_seen <= 1'b0; end
        else case (cst)
            C_IDLE: if (cap_req) cst <= C_ARM;
            C_ARM:  if (first_px) begin last_seen <= 1'b0; cst <= C_CAP; end
            C_CAP: begin
                if (l_v && l_y == 9'd239 && l_x == 9'd287) last_seen <= 1'b1;
                if ((last_seen || frame_evt) && ds_st == 2'd0) begin
                    cap_ack <= 1'b1; cst <= C_DONE;
                end
            end
            C_DONE: if (!cap_req) begin cap_ack <= 1'b0; cst <= C_IDLE; end
        endcase
    end

    // ---------------------------------------------------------------- downscaler
    wire [8:0]  xr      = l_x - 9'd32;
    wire        in_crop = cap_now && l_v && (l_x >= 9'd32) && (l_x < 9'd288) && (l_y < 9'd240);
    reg  [9:0]  hsum;
    wire [9:0]  hsum_n  = hsum + l_y8;
    reg  [11:0] ds_addr;
    reg  [6:0]  ds_c;
    reg         ds_first;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin hsum <= 0; ds_st <= 0; ds_addr <= 0; ds_c <= 0; ds_first <= 0; end
        else begin
            if (in_crop) hsum <= (xr[1:0] == 2'd0) ? {2'd0, l_y8} : hsum_n;
            case (ds_st)
            2'd0: if (in_crop && xr[1:0] == 2'd3) begin
                      ds_addr  <= {l_y[7:2], xr[7:2]};      // row * 64 + column
                      ds_c     <= hsum_n[9:3];
                      ds_first <= (l_y[1:0] == 2'd0);
                      ds_st    <= 2'd1;
                  end
            2'd1: ds_st <= 2'd2;
            default: ds_st <= 2'd0;
            endcase
        end
    end

    assign ram_addr = ds_addr;
    assign ram_we   = (ds_st == 2'd2);
    assign ram_din  = ds_first ? {2'd0, ds_c} : ram_q + ds_c;
endmodule
