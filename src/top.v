// -----------------------------------------------------------------------------
// top.v  -  Tang Primer 20K (GW2A-LV18PG256C8/I7) + Dock: FPGA image lab
//
//   OV2640 (RGB565 320x240, DVP connector) --PCLK--> cam_pipeline
//        (byte pairing, optional FPGA white balance, 11 effects)
//        luma --> face_capture (64x60) --> face_ram <--> face_engine @ 36 MHz
//                 (OpenCV LBP face detector + dlib 68 landmarks, from the 4K face lab)
//        --> frame_buffer (block RAM, 4:2:0)
//        --> lcd_out (480x272 timing + OSD) --> 40-pin RGB LCD connector
//
// Buttons (names as printed on the Dock):
//           S2 = next effect (hold: split screen)
//           S1 = next parameter / colour setup (hold: face detection on/off)
//           S0 = reset
// LEDs (active low):
//   LED2: slow blink = running, steady = writing camera registers,
//         fast blink = some camera register writes were not acknowledged
//   LED3: toggles every 8 camera frames (video is arriving)
//   LED4: on = SCCB errors (count shown on the LCD)
//   LED5: on = face found
// -----------------------------------------------------------------------------
module top (
    input         I_clk,            // 27 MHz
    input         I_rst_n,          // S0 / reset supervisor, active low
    input         I_key1,           // S1, active low (1.5 V bank)
    input         I_key2,           // S2, active low (1.5 V bank)
    output [3:0]  O_led_n,          // LED2..LED5, active low
    // OV2640 camera (Dock DVP connector)
    inout         CAM_SDA,
    inout         CAM_SCL,
    input         CAM_VSYNC,
    input         CAM_HREF,
    input  [7:0]  CAM_D,            // D0..D7 = sensor Y2..Y9
    input         CAM_PCLK,
    output        CAM_XCLK,
    output        CAM_RST_N,
    output        CAM_PWDN,
    // touch controller on the LCD (held in reset: it shares the SCCB lines)
    output        TP_RST_N,
    // 480x272 RGB LCD (Dock 40-pin connector)
    output        LCD_CLK,
    output        LCD_HS,
    output        LCD_VS,
    output        LCD_DE,
    output        LCD_BL,
    output [4:0]  LCD_R,
    output [5:0]  LCD_G,
    output [4:0]  LCD_B
);
    // ================================================================ clocks
    wire clk_lcd, clk_cam, clk_eng, pll_lock;
    lcd_cam_pll u_pll (.clkin(I_clk), .clk_lcd(clk_lcd), .clk_cam(clk_cam), .clk_eng(clk_eng),
                       .lock(pll_lock));

    assign CAM_XCLK = clk_cam;
    assign LCD_CLK  = clk_lcd;

    // ================================================================ resets
    wire sys_rst_n, lcd_rst_n, pcl_rst_n, eng_rst_n;
    reset_sync u_rst_sys (.clk(I_clk),    .arst_n(pll_lock & I_rst_n), .rst_n(sys_rst_n));
    reset_sync u_rst_lcd (.clk(clk_lcd),  .arst_n(sys_rst_n),          .rst_n(lcd_rst_n));
    reset_sync u_rst_cam (.clk(CAM_PCLK), .arst_n(sys_rst_n),          .rst_n(pcl_rst_n));
    reset_sync u_rst_eng (.clk(clk_eng),  .arst_n(sys_rst_n),          .rst_n(eng_rst_n));

    // camera hardware reset: held low ~2.4 ms after reset, then released
    // (the SCCB writer waits a further 50 ms before talking to the camera)
    reg [16:0] cam_rst_cnt;
    always @(posedge I_clk or negedge sys_rst_n)
        if (!sys_rst_n) cam_rst_cnt <= 0;
        else if (!cam_rst_cnt[16]) cam_rst_cnt <= cam_rst_cnt + 1'b1;
    assign CAM_RST_N = cam_rst_cnt[16];
    assign CAM_PWDN  = 1'b0;
    assign TP_RST_N  = 1'b0;
    assign LCD_BL    = 1'b1;

    // ================================================================ user interface
    wire [3:0] mode;
    wire [2:0] param, color_cfg;
    wire       split, face_on;

    ui_control u_ui (
        .clk(I_clk), .rst_n(sys_rst_n), .key1_n(I_key1), .key2_n(I_key2),
        .mode(mode), .param(param), .color_cfg(color_cfg), .split(split), .face_on(face_on)
    );

    // ================================================================ camera
    wire       cam_cfg_done, cam_nack;
    wire [7:0] cam_err;
    ov2640_config u_cam_cfg (.clk(I_clk), .rst_n(sys_rst_n), .scl(CAM_SCL), .sda(CAM_SDA),
                             .done(cam_cfg_done), .nack(cam_nack), .err_count(cam_err));

    wire [10:0] line_bytes;
    wire [9:0]  frame_lines;
    wire [7:0]  fps_bcd;
    wire [11:0] err_bcd, width_bcd, height_bcd;
    wire        video_ok, frame_tgl;
    wire [7:0]  det_bcd;
    wire [15:0] n_det;
    cam_monitor u_mon (.clk(I_clk), .rst_n(sys_rst_n), .vsync_a(CAM_VSYNC),
                       .line_bytes_a(line_bytes), .frame_lines_a(frame_lines), .err_count(cam_err),
                       .det_tgl_a(n_det[0]), .det_bcd(det_bcd),
                       .fps_bcd(fps_bcd), .width_bcd(width_bcd), .height_bcd(height_bcd),
                       .err_bcd(err_bcd), .video_ok(video_ok), .frame_tgl(frame_tgl));

    // 0 setup, 1 ok, 2 SCCB write errors, 3 no video
    wire [1:0] cam_state = cam_nack      ? 2'd2 :
                           !cam_cfg_done ? 2'd0 :
                           !video_ok     ? 2'd3 : 2'd1;

    wire        proc_vs, proc_de;
    wire [8:0]  proc_x;
    wire [7:0]  proc_y;
    wire [23:0] proc_rgb;
    wire [7:0]  awb_r, awb_b;

    cam_pipeline #(.W(320), .H(240)) u_proc (
        .clk(CAM_PCLK), .rst_n(pcl_rst_n),
        .vsync(CAM_VSYNC), .href(CAM_HREF), .pixdata(CAM_D),
        .mode_a(mode), .param_a(param), .color_cfg_a(color_cfg), .split_a(split),
        .o_vs(proc_vs), .o_de(proc_de), .o_x(proc_x), .o_y(proc_y), .o_rgb(proc_rgb),
        .l_v(l_v), .l_x(l_x), .l_y(l_y), .l_y8(l_y8), .l_frame_evt(l_fevt),
        .line_bytes(line_bytes), .frame_lines(frame_lines),
        .awb_gain_r(awb_r), .awb_gain_b(awb_b)
    );

    // ================================================================ face detection
    wire        l_v, l_fevt;
    wire [8:0]  l_x, l_y;
    wire [7:0]  l_y8;
    wire [11:0] ra_addr, rb_addr;
    wire        ra_we, rb_we;
    wire [8:0]  ra_din, ra_q, rb_din, rb_q;
    wire        cap_req, cap_ack, face_valid;

    face_ram u_fram (.clka(CAM_PCLK), .wea(ra_we), .addra(ra_addr), .dina(ra_din), .qa(ra_q),
                     .clkb(clk_eng),  .web(rb_we), .addrb(rb_addr), .dinb(rb_din), .qb(rb_q));

    face_capture u_fcap (
        .clk(CAM_PCLK), .rst_n(pcl_rst_n), .frame_evt(l_fevt),
        .l_v(l_v), .l_x(l_x), .l_y(l_y), .l_y8(l_y8),
        .cap_req_a(cap_req), .cap_ack(cap_ack),
        .ram_addr(ra_addr), .ram_we(ra_we), .ram_din(ra_din), .ram_q(ra_q));

    reg [1:0] fon_s;
    always @(posedge clk_eng) fon_s <= {fon_s[0], face_on};

    face_engine u_feng (
        .clk(clk_eng), .rst_n(eng_rst_n), .freeze(!fon_s[1]),
        .cap_req(cap_req), .cap_ack_a(cap_ack),
        .ram_addr(rb_addr), .ram_we(rb_we), .ram_din(rb_din), .ram_q(rb_q),
        .face_valid(face_valid), .n_detections(n_det));

    // results (68 points, box, flags at RAM 3840..3980) are mirrored for the LCD overlay
    wire        res_we   = rb_we && (rb_addr >= 12'd3840) && (rb_addr <= 12'd3980);
    wire [11:0] res_off  = rb_addr - 12'd3840;

    // ================================================================ frame buffer
    wire        fb_en, fb_valid;
    wire [8:0]  fb_x;
    wire [7:0]  fb_y;
    wire [23:0] fb_rgb;

    frame_buffer u_fb (
        .wclk(CAM_PCLK), .w_de(proc_de), .w_x(proc_x), .w_y(proc_y), .w_rgb(proc_rgb),
        .rclk(clk_lcd), .r_en(fb_en), .r_x(fb_x), .r_y(fb_y),
        .r_valid(fb_valid), .r_rgb(fb_rgb)
    );

    // ================================================================ LCD output
    wire [7:0] v_r, v_g, v_b;

    lcd_out u_lcd (
        .clk(clk_lcd), .rst_n(lcd_rst_n),
        .mode_a(mode), .param_a(param), .color_cfg_a(color_cfg), .split_a(split),
        .cam_state_a(cam_state), .fps_bcd_a(fps_bcd),
        .err_bcd_a(err_bcd), .width_bcd_a(width_bcd), .height_bcd_a(height_bcd),
        .face_on_a(face_on), .face_found_a(face_valid), .det_bcd_a(det_bcd),
        .res_clk(clk_eng), .res_we(res_we), .res_addr(res_off[7:0]), .res_din(rb_din),
        .fb_en(fb_en), .fb_x(fb_x), .fb_y(fb_y), .fb_valid(fb_valid), .fb_rgb(fb_rgb),
        .o_hs(LCD_HS), .o_vs(LCD_VS), .o_de(LCD_DE), .o_r(v_r), .o_g(v_g), .o_b(v_b)
    );

    assign LCD_R = v_r[7:3];
    assign LCD_G = v_g[7:2];
    assign LCD_B = v_b[7:3];

    // ================================================================ status LEDs
    reg [24:0] blink;
    always @(posedge I_clk or negedge sys_rst_n)
        if (!sys_rst_n) blink <= 0; else blink <= blink + 1'b1;

    wire led2 = cam_nack      ? blink[21]        // ~6 Hz: camera not answering
              : !cam_cfg_done ? 1'b1             // writing camera registers
              :                 blink[24];       // ~0.8 Hz heartbeat

    reg [1:0] fv_s;
    always @(posedge I_clk) fv_s <= {fv_s[0], face_valid & face_on};
    assign O_led_n = ~{fv_s[1], cam_nack, frame_tgl, led2};
endmodule

// Asynchronous assert, synchronous release
module reset_sync (
    input  clk,
    input  arst_n,
    output rst_n
);
    reg [3:0] sr;
    always @(posedge clk or negedge arst_n)
        if (!arst_n) sr <= 4'b0; else sr <= {sr[2:0], 1'b1};
    assign rst_n = sr[3];
endmodule
