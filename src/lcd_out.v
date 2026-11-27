// -----------------------------------------------------------------------------
// lcd_out.v
// 480x272 RGB LCD timing, frame-buffer read window and on-screen display.
//
//   +-------------------------------------+------------------+
//   | +---------------------------------+ | TANG PRIMER 20K  |
//   | |                                 | | FPGA IMAGE LAB   |
//   | |      320 x 240 camera picture   | | GAIN 4 / BAYER.. |
//   | |      (from the frame buffer)    | | SPLIT VIEW       |
//   | |                                 | | key hints        |
//   | +---------------------------------+ |                  |
//   | 05  SOBEL EDGES        (2x font)    | CAMERA OK        |
//   |                                     | 30 FPS  320X240  |
//   +-------------------------------------+------------------+
//
// Timing is the one Sipeed uses for its 4.3" 480x272 panel on the Dock
// (9 MHz pixel clock, 525 x 286 total, ~60 Hz, sync pulses active low).
// Frame buffer read latency is 2 clocks.
// Pipeline: t0 timing -> t1 text cell -> t2 char code -> t3 glyph row ->
//           mux at t3 -> registered output at t4.
// -----------------------------------------------------------------------------
module lcd_out (
    input             clk,           // 9 MHz pixel clock
    input             rst_n,
    // settings from the UI clock domain (re-synchronised here)
    input      [3:0]  mode_a,
    input      [2:0]  param_a,
    input      [2:0]  color_cfg_a,
    input             split_a,
    input      [1:0]  cam_state_a,
    input      [7:0]  fps_bcd_a,
    input      [11:0] err_bcd_a,
    input      [11:0] width_bcd_a,
    input      [11:0] height_bcd_a,
    // face detection
    input             face_on_a,
    input             face_found_a,
    input      [7:0]  det_bcd_a,
    input             res_clk,       // face engine result writes (mirrored for the overlay)
    input             res_we,
    input      [7:0]  res_addr,
    input      [8:0]  res_din,
    // frame buffer read port
    output reg        fb_en,
    output reg [8:0]  fb_x,
    output reg [7:0]  fb_y,
    input             fb_valid,
    input      [23:0] fb_rgb,
    // to the LCD
    output reg        o_hs,
    output reg        o_vs,
    output reg        o_de,
    output reg [7:0]  o_r,
    output reg [7:0]  o_g,
    output reg [7:0]  o_b
);
    // ---- 480x272 timing
    localparam H_SYNC = 41, H_BP = 2, H_ACT = 480, H_FP = 2;
    localparam V_SYNC = 10, V_BP = 2, V_ACT = 272, V_FP = 2;
    localparam H_TOTAL = H_SYNC + H_BP + H_ACT + H_FP;     // 525
    localparam V_TOTAL = V_SYNC + V_BP + V_ACT + V_FP;     // 286
    localparam SYNC_ACTIVE = 1'b0;                         // pulse polarity

    // ---- layout (active-area coordinates); text boxes are in osd_rom.v
    localparam IMG_X = 4, IMG_Y = 4, IMG_W = 320, IMG_H = 240;
    localparam BRD   = 2;                                  // frame thickness
    localparam PANEL_X = 330;                              // right-hand panel

    // ---- colours
    localparam [23:0] C_BG     = 24'h12161E;
    localparam [23:0] C_PANEL  = 24'h1A202B;
    localparam [23:0] C_FRAME  = 24'h3C4658;
    localparam [23:0] C_DOT    = 24'h00FF40;
    localparam [23:0] C_BOX    = 24'hFFE000;
    localparam DET_X0 = 32, DET_X1 = 288;                  // detector's columns of the picture

    // ---- settings CDC (quasi-static values, two flip-flops)
    reg [66:0] cfg_s1, cfg_s2;
    always @(posedge clk) begin
        cfg_s1 <= {det_bcd_a, face_found_a, face_on_a, height_bcd_a, width_bcd_a, err_bcd_a,
                   fps_bcd_a, cam_state_a, split_a, color_cfg_a, param_a, mode_a};
        cfg_s2 <= cfg_s1;
    end
    wire       face_on    = cfg_s2[57];
    wire [1:0] face_st    = !cfg_s2[57] ? 2'd0 : cfg_s2[58] ? 2'd2 : 2'd1;

    // ------------------------------------------------------------ t0: timing
    reg [9:0] hc;
    reg [8:0] vc;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin hc <= 0; vc <= 0; end
        else if (hc == H_TOTAL - 1) begin
            hc <= 0;
            vc <= (vc == V_TOTAL - 1) ? 9'd0 : vc + 9'd1;
        end else hc <= hc + 10'd1;
    end

    wire [9:0] hx = hc - (H_SYNC + H_BP);       // active coordinates
    wire [8:0] vy = vc - (V_SYNC + V_BP);
    wire de_w = (hc >= H_SYNC + H_BP) && (hc < H_SYNC + H_BP + H_ACT) &&
                (vc >= V_SYNC + V_BP) && (vc < V_SYNC + V_BP + V_ACT);
    wire img_w = de_w && (hx >= IMG_X) && (hx < IMG_X + IMG_W)
                      && (vy >= IMG_Y) && (vy < IMG_Y + IMG_H);

    reg        de0, hs0, vs0, frame0, panel0, ls0, side0;
    reg [8:0]  x0, y0;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            de0 <= 0; hs0 <= ~SYNC_ACTIVE; vs0 <= ~SYNC_ACTIVE; frame0 <= 0; panel0 <= 0;
            ls0 <= 0; side0 <= 0;
            x0 <= 0; y0 <= 0; fb_en <= 0; fb_x <= 0; fb_y <= 0;
        end else begin
            de0    <= de_w;
            hs0    <= (hc < H_SYNC) ? SYNC_ACTIVE : ~SYNC_ACTIVE;
            vs0    <= (vc < V_SYNC) ? SYNC_ACTIVE : ~SYNC_ACTIVE;
            x0     <= hx[8:0];
            y0     <= vy;
            panel0 <= hx >= PANEL_X;
            ls0    <= (hc == 10'd0);
            side0  <= img_w && ((hx - IMG_X < DET_X0) || (hx - IMG_X >= DET_X1));
            fb_en  <= img_w;
            fb_x   <= hx[8:0] - IMG_X;
            fb_y   <= vy[7:0] - IMG_Y;
            frame0 <= de_w && (hx >= IMG_X - BRD) && (hx < IMG_X + IMG_W + BRD)
                           && (vy >= IMG_Y - BRD) && (vy < IMG_Y + IMG_H + BRD);
        end
    end

    // ------------------------------------------------------------ t1: text cell
    wire       hit1;
    wire [3:0] line1;
    wire [4:0] idx1;
    wire [2:0] gcol1, grow1;
    osd_layout u_layout (.clk(clk), .x(x0), .y(y0),
                         .hit(hit1), .line(line1), .idx(idx1), .gcol(gcol1), .grow(grow1));
    reg de1, hs1, vs1, frame1, panel1, side1;
    always @(posedge clk) begin
        de1 <= de0; hs1 <= hs0; vs1 <= vs0; frame1 <= frame0; panel1 <= panel0; side1 <= side0;
    end

    // face landmarks / box, aligned with t1
    wire dot1, box1;
    face_overlay #(.OX(IMG_X + DET_X0), .OY(IMG_Y)) u_face (
        .wclk(res_clk), .we(res_we), .waddr(res_addr), .wdata(res_din),
        .clk(clk), .rst_n(rst_n), .enable(face_on), .line_start(ls0), .line_y(y0),
        .x(x0), .y(y0), .dot_on(dot1), .box_on(box1));

    // ------------------------------------------------------------ t2: character code
    wire [5:0]  code2;
    wire [23:0] tcol2;
    osd_text u_text (
        .clk(clk), .line(line1), .idx(idx1),
        .mode(cfg_s2[3:0]), .param(cfg_s2[6:4]), .color_cfg(cfg_s2[9:7]), .split(cfg_s2[10]),
        .cam_state(cfg_s2[12:11]), .fps_bcd(cfg_s2[20:13]),
        .err_bcd(cfg_s2[32:21]), .width_bcd(cfg_s2[44:33]), .height_bcd(cfg_s2[56:45]),
        .face_st(face_st), .det_bcd(cfg_s2[66:59]),
        .code(code2), .color(tcol2)
    );
    reg       txt2, de2, hs2, vs2, frame2, panel2, side2, dot2, box2;
    reg [2:0] gcol2, grow2;
    always @(posedge clk) begin
        txt2 <= hit1 && de1; gcol2 <= gcol1; grow2 <= grow1;
        de2 <= de1; hs2 <= hs1; vs2 <= vs1; frame2 <= frame1; panel2 <= panel1;
        side2 <= side1; dot2 <= dot1; box2 <= box1;
    end

    // ------------------------------------------------------------ t3: glyph row
    wire [7:0] bits3;
    osd_font_rom u_font (.clk(clk), .code(code2), .row(grow2), .bits(bits3));

    reg        txt3, de3, hs3, vs3, frame3, panel3, side3, dot3, box3;
    reg [2:0]  gcol3;
    reg [23:0] tcol3;
    reg        img3;
    reg [23:0] pix3;
    always @(posedge clk) begin
        txt3 <= txt2; gcol3 <= gcol2; tcol3 <= tcol2;
        de3 <= de2; hs3 <= hs2; vs3 <= vs2; frame3 <= frame2; panel3 <= panel2;
        side3 <= side2; dot3 <= dot2; box3 <= box2;
        img3 <= fb_valid;                // frame buffer data arrives at t2
        pix3 <= fb_rgb;
    end

    // ------------------------------------------------------------ t3 mux -> t4 out
    wire glyph_on = txt3 && bits3[3'd7 - gcol3];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            o_hs <= ~SYNC_ACTIVE; o_vs <= ~SYNC_ACTIVE; o_de <= 0; {o_r, o_g, o_b} <= 24'h0;
        end else begin
            o_hs <= hs3; o_vs <= vs3; o_de <= de3;
            if (!de3)          {o_r, o_g, o_b} <= 24'h000000;
            else if (img3 && dot3) {o_r, o_g, o_b} <= C_DOT;
            else if (img3 && box3) {o_r, o_g, o_b} <= C_BOX;
            else if (img3 && side3 && face_on)                 // outside the detector's view: dimmed
                               {o_r, o_g, o_b} <= {1'b0, pix3[23:17], 1'b0, pix3[15:9], 1'b0, pix3[7:1]};
            else if (img3)     {o_r, o_g, o_b} <= pix3;
            else if (glyph_on) {o_r, o_g, o_b} <= tcol3;
            else if (frame3)   {o_r, o_g, o_b} <= C_FRAME;
            else if (panel3)   {o_r, o_g, o_b} <= C_PANEL;
            else               {o_r, o_g, o_b} <= C_BG;
        end
    end
endmodule
