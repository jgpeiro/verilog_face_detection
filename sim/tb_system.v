// Testbench: whole picture path without the PLL / SCCB:
//   synthetic RGB565 camera (scene_rgb565.hex, 320x240, OV2640-like timing, 8-bit DVP)
//   -> cam_pipeline -> frame_buffer -> lcd_out
// and dumps one complete 480x272 LCD frame (after the camera frames) as hex.
//   vvp tb_sys +MODE=5 +PARAM=3 +CFG=4 +SPLIT=0 +FRAMES=2 +OUT=screen.hex
//   +AWB=1 pre-sets the FPGA white balance gains (only matters with +CFG=0..3)
`timescale 1ns/1ps
module tb;
    localparam W = 320, H = 240, HBLANK = 160, VBL_LINES = 8;   // pixels, lines, blanking bytes

    reg pclk = 0;  always #20.833 pclk = ~pclk;     // 24 MHz camera PCLK
    reg lclk = 0;  always #55.555 lclk = ~lclk;     // 9 MHz LCD clock

    reg        vsync = 0, href = 0;
    reg  [7:0] pixdata = 0;
    reg        rst_n = 0;
    reg  [3:0] mode; reg [2:0] param, cfg; reg split;
    integer    awb_preset;
    reg  [1:0] cam_state;  reg [7:0] err_count;    // status line: +STATE=n +ERR=n

    wire        p_vs, p_de;
    wire [8:0]  p_x;
    wire [7:0]  p_y;
    wire [23:0] p_rgb;
    wire [7:0]  gr, gb;

    cam_pipeline #(.W(320), .H(240)) u_proc (
        .clk(pclk), .rst_n(rst_n), .vsync(vsync), .href(href), .pixdata(pixdata),
        .mode_a(mode), .param_a(param), .color_cfg_a(cfg), .split_a(split),
        .o_vs(p_vs), .o_de(p_de), .o_x(p_x), .o_y(p_y), .o_rgb(p_rgb),
        .l_v(), .l_x(), .l_y(), .l_y8(), .l_frame_evt(),
        .line_bytes(line_bytes), .frame_lines(frame_lines),
        .awb_gain_r(gr), .awb_gain_b(gb));

    // measured camera size -> decimal, as on the board (fps is fixed at 30 here)
    wire [10:0] line_bytes; wire [9:0] frame_lines;
    wire [11:0] w_bcd, h_bcd, e_bcd;
    cam_monitor #(.CLK_HZ(1000)) u_mon (.clk(lclk), .rst_n(rst_n), .vsync_a(1'b0),
        .line_bytes_a(line_bytes), .frame_lines_a(frame_lines), .err_count(err_count),
        .det_tgl_a(1'b0), .det_bcd(),
        .fps_bcd(), .width_bcd(w_bcd), .height_bcd(h_bcd), .err_bcd(e_bcd),
        .video_ok(), .frame_tgl());

    wire fb_en, fb_valid; wire [8:0] fb_x; wire [7:0] fb_y; wire [23:0] fb_rgb;
    frame_buffer u_fb (.wclk(pclk), .w_de(p_de), .w_x(p_x), .w_y(p_y), .w_rgb(p_rgb),
        .rclk(lclk), .r_en(fb_en), .r_x(fb_x), .r_y(fb_y), .r_valid(fb_valid), .r_rgb(fb_rgb));

    wire hs, vs, de; wire [7:0] r, g, b;
    lcd_out u_lcd (.clk(lclk), .rst_n(rst_n), .mode_a(mode), .param_a(param),
        .color_cfg_a(cfg), .split_a(split), .cam_state_a(cam_state), .fps_bcd_a(8'h30),
        .err_bcd_a(e_bcd), .width_bcd_a(w_bcd), .height_bcd_a(h_bcd),
        .face_on_a(1'b0), .face_found_a(1'b0), .det_bcd_a(8'h00),
        .res_clk(1'b0), .res_we(1'b0), .res_addr(8'd0), .res_din(9'd0),
        .fb_en(fb_en), .fb_x(fb_x), .fb_y(fb_y), .fb_valid(fb_valid), .fb_rgb(fb_rgb),
        .o_hs(hs), .o_vs(vs), .o_de(de), .o_r(r), .o_g(g), .o_b(b));

    reg [15:0] img [0:W*H-1];
    integer frames, f, x, y, fd, n_cam, n_lcd;
    reg [1023:0] outname;
    reg cam_done = 0, grab = 0, vs_d = 1;

    // count camera pixels written into the frame buffer
    always @(posedge pclk) if (p_de) n_cam = n_cam + 1;

    // grab the first full LCD frame that starts after the camera has finished
    always @(posedge lclk) begin
        vs_d <= vs;
        if (vs_d && !vs) begin                       // start of VSYNC pulse (active low)
            if (grab) begin
                $display("LCD frame: %0d pixels", n_lcd);
                $fclose(fd); $finish;
            end
            if (cam_done) grab <= 1;
        end
        if (grab && de) begin $fwrite(fd, "%02x%02x%02x\n", r, g, b); n_lcd = n_lcd + 1; end
    end

    initial begin
        if (!$value$plusargs("MODE=%d",  mode))   mode   = 0;
        if (!$value$plusargs("PARAM=%d", param))  param  = 3;
        if (!$value$plusargs("CFG=%d",   cfg))    cfg    = 4;
        if (!$value$plusargs("SPLIT=%d", split))  split  = 0;
        if (!$value$plusargs("FRAMES=%d", frames)) frames = 2;
        if (!$value$plusargs("AWB=%d", awb_preset)) awb_preset = 0;
        if (!$value$plusargs("STATE=%d", cam_state)) cam_state = 1;
        if (!$value$plusargs("ERR=%d", err_count)) err_count = 0;
        if (!$value$plusargs("OUT=%s", outname))  outname = "screen.hex";
        $readmemh("scene_rgb565.hex", img);
        fd = $fopen(outname, "w");
        n_cam = 0; n_lcd = 0;
        repeat (5) @(posedge pclk);
        rst_n = 1;
        if (awb_preset) begin                         // converged gains for the test cast
            @(posedge pclk); u_proc.gain_r = 8'd72; u_proc.gain_b = 8'd60;
        end
        repeat (5) @(posedge pclk);
        for (f = 0; f < frames; f = f + 1) begin
            for (y = 0; y < VBL_LINES; y = y + 1) begin
                if (y == 2) vsync <= 1;
                if (y == 5) vsync <= 0;
                repeat (W + HBLANK) @(posedge pclk);
            end
            n_cam = 0;
            for (y = 0; y < H; y = y + 1) begin
                for (x = 0; x < W; x = x + 1) begin            // RGB565, high byte first
                    @(negedge pclk); href = 1; pixdata = img[y*W + x][15:8];
                    @(negedge pclk); href = 1; pixdata = img[y*W + x][7:0];
                end
                @(negedge pclk); href = 0; pixdata = 8'hFF;   // garbage in blanking
                repeat (HBLANK - 1) @(negedge pclk);
            end
            repeat (20) @(posedge pclk);
            $display("camera frame %0d: %0d pixels to the frame buffer, measured %0d bytes x %0d lines, AWB gains R=%0d B=%0d",
                     f, n_cam, line_bytes, frame_lines, gr, gb);
        end
        cam_done = 1;
    end
endmodule
