// System test for face detection on the Tang Primer 20K port:
//   RGB565 camera (face_cam.hex, 320x240, repeated) -> cam_pipeline
//     -> face_capture -> face_ram <-> face_engine (36 MHz)
//     -> frame_buffer -> lcd_out (+ face_overlay) -> one 480x272 LCD frame
// Writes face_captured.hex (first 64x60 capture), face_sys.txt (engine
// results, same format as tb_engine.v) and the LCD frame (+OUT, RRGGBB).
`timescale 1ns/1ps
module tb;
    localparam W = 320, H = 240, HBLANK = 160, VBL_LINES = 8;

    reg pclk = 0;  always #20.833 pclk = ~pclk;     // 24 MHz camera PCLK
    reg lclk = 0;  always #55.555 lclk = ~lclk;     // 9 MHz LCD clock
    reg eclk = 0;  always #13.889 eclk = ~eclk;     // 36 MHz face engine

    reg        vsync = 0, href = 0;
    reg  [7:0] pixdata = 0;
    reg        rst_n = 0;

    // ---- image lab path
    wire        p_vs, p_de; wire [8:0] p_x; wire [7:0] p_y; wire [23:0] p_rgb;
    wire        l_v, l_fevt; wire [8:0] l_x, l_y; wire [7:0] l_y8;
    cam_pipeline #(.W(320), .H(240)) u_proc (
        .clk(pclk), .rst_n(rst_n), .vsync(vsync), .href(href), .pixdata(pixdata),
        .mode_a(4'd0), .param_a(3'd3), .color_cfg_a(3'b100), .split_a(1'b0),
        .o_vs(p_vs), .o_de(p_de), .o_x(p_x), .o_y(p_y), .o_rgb(p_rgb),
        .l_v(l_v), .l_x(l_x), .l_y(l_y), .l_y8(l_y8), .l_frame_evt(l_fevt),
        .line_bytes(), .frame_lines(), .awb_gain_r(), .awb_gain_b());

    wire fb_en, fb_valid; wire [8:0] fb_x; wire [7:0] fb_y; wire [23:0] fb_rgb;
    frame_buffer u_fb (.wclk(pclk), .w_de(p_de), .w_x(p_x), .w_y(p_y), .w_rgb(p_rgb),
        .rclk(lclk), .r_en(fb_en), .r_x(fb_x), .r_y(fb_y), .r_valid(fb_valid), .r_rgb(fb_rgb));

    // ---- face path
    wire [11:0] aa, ab; wire wa, wb; wire [8:0] da, qa, db, qb;
    wire cap_req, cap_ack, face_valid; wire [15:0] ndet;
    face_ram ram (.clka(pclk), .wea(wa), .addra(aa), .dina(da), .qa(qa),
                  .clkb(eclk), .web(wb), .addrb(ab), .dinb(db), .qb(qb));
    face_capture u_cap (.clk(pclk), .rst_n(rst_n), .frame_evt(l_fevt),
        .l_v(l_v), .l_x(l_x), .l_y(l_y), .l_y8(l_y8), .cap_req_a(cap_req), .cap_ack(cap_ack),
        .ram_addr(aa), .ram_we(wa), .ram_din(da), .ram_q(qa));
    face_engine eng (.clk(eclk), .rst_n(rst_n), .freeze(1'b0), .cap_req(cap_req), .cap_ack_a(cap_ack),
        .ram_addr(ab), .ram_we(wb), .ram_din(db), .ram_q(qb), .face_valid(face_valid), .n_detections(ndet));
    wire        res_we  = wb && (ab >= 12'd3840) && (ab <= 12'd3980);
    wire [11:0] res_off = ab - 12'd3840;

    wire hs, vs, de; wire [7:0] r, g, b;
    lcd_out u_lcd (.clk(lclk), .rst_n(rst_n), .mode_a(4'd0), .param_a(3'd3),
        .color_cfg_a(3'b100), .split_a(1'b0), .cam_state_a(2'd1), .fps_bcd_a(8'h30),
        .err_bcd_a(12'h000), .width_bcd_a(12'h320), .height_bcd_a(12'h240),
        .face_on_a(1'b1), .face_found_a(face_valid), .det_bcd_a(8'h12),
        .res_clk(eclk), .res_we(res_we), .res_addr(res_off[7:0]), .res_din(db),
        .fb_en(fb_en), .fb_x(fb_x), .fb_y(fb_y), .fb_valid(fb_valid), .fb_rgb(fb_rgb),
        .o_hs(hs), .o_vs(vs), .o_de(de), .o_r(r), .o_g(g), .o_b(b));

    // ---- stimulus: the same camera frame over and over
    reg [15:0] img [0:W*H-1];
    integer x, y, i, fd, fdi, n_lcd = 0, cap_dumped = 0;
    reg [1023:0] imgf, outf;
    initial begin
        $timeformat(-3, 1, " ms", 10);
        if (!$value$plusargs("IMG=%s", imgf)) imgf = "face_cam.hex";
        if (!$value$plusargs("OUT=%s", outf)) outf = "face_lcd.hex";
        $readmemh(imgf, img);
        repeat (5) @(posedge pclk); rst_n = 1;
        forever begin
            for (y = 0; y < VBL_LINES; y = y + 1) begin
                if (y == 2) vsync <= 1;
                if (y == 5) vsync <= 0;
                repeat (2*W + HBLANK) @(posedge pclk);
            end
            for (y = 0; y < H; y = y + 1) begin
                for (x = 0; x < W; x = x + 1) begin
                    @(negedge pclk); href = 1; pixdata = img[y*W + x][15:8];
                    @(negedge pclk); href = 1; pixdata = img[y*W + x][7:0];
                end
                @(negedge pclk); href = 0; pixdata = 8'hFF;
                repeat (HBLANK - 1) @(negedge pclk);
            end
        end
    end

    // first capture: dump the 64x60 detector image
    always @(posedge cap_ack) if (!cap_dumped) begin
        cap_dumped = 1;
        fdi = $fopen("face_captured.hex", "w");
        for (i = 0; i < 3840; i = i + 1) $fwrite(fdi, "%03x\n", ram.mem[i]);
        $fclose(fdi);
        $display("capture done at %0t", $realtime);
    end

    // after the first detection has written its results: dump them, then
    // grab the next complete LCD frame
    reg results = 0, grab = 0, vs_d = 1;
    always @(posedge eclk) if (!results && ndet >= 1 && eng.state == 4'd3) begin
        results = 1;
        $display("detection done at %0t, face %0d", $realtime, face_valid);
        fd = $fopen("face_sys.txt", "w");
        $fwrite(fd, "found %0d box %0d %0d %0d nhits %0d\n", eng.u_det.found,
                eng.u_det.box_x, eng.u_det.box_y, eng.u_det.box_s, eng.u_det.nh);
        $fwrite(fd, "points");
        for (i = 0; i < 136; i = i + 1) $fwrite(fd, " %0d", ram.mem[3840+i]);
        $fwrite(fd, "\n");
        $fclose(fd);
        fd = $fopen(outf, "w");
    end
    always @(posedge lclk) begin
        vs_d <= vs;
        if (vs_d && !vs) begin
            if (grab) begin $display("LCD frame: %0d pixels", n_lcd); $fclose(fd); $finish; end
            if (results) grab <= 1;
        end
        if (grab && de) begin $fwrite(fd, "%02x%02x%02x\n", r, g, b); n_lcd = n_lcd + 1; end
    end
    initial begin #400_000_000; $display("TIMEOUT"); $finish; end
endmodule
