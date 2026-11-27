// Testbench: feeds an RGB565 frame (scene_rgb565.hex) through cam_pipeline
// with OV2640-like timing and 8-bit DVP data, and dumps the processed last
// frame (320x240, RRGGBB per line, before the frame buffer) to a hex file.
//   vvp tb_cam +MODE=5 +PARAM=3 +CFG=4 +SPLIT=0 +FRAMES=2 +OUT=file.hex
`timescale 1ns/1ps
module tb;
    localparam W = 320, H = 240, HBLANK = 160, VBL_LINES = 8;   // pixels, lines, blanking bytes

    reg clk = 0;
    always #20.833 clk = ~clk;             // 24 MHz PCLK

    reg        vsync = 0, href = 0;
    reg  [7:0] pixdata = 0;
    reg        rst_n = 0;
    reg  [3:0] mode;  reg [2:0] param, cfg; reg split;

    wire        o_vs, o_de;
    wire [8:0]  o_x;
    wire [7:0]  o_y;
    wire [23:0] o_rgb;
    wire [7:0]  gr, gb;

    cam_pipeline #(.W(320), .H(240)) dut (
        .clk(clk), .rst_n(rst_n), .vsync(vsync), .href(href), .pixdata(pixdata),
        .mode_a(mode), .param_a(param), .color_cfg_a(cfg), .split_a(split),
        .o_vs(o_vs), .o_de(o_de), .o_x(o_x), .o_y(o_y), .o_rgb(o_rgb),
        .awb_gain_r(gr), .awb_gain_b(gb)
    );

    reg [15:0] img [0:W*H-1];
    reg [23:0] frame [0:320*240-1];
    integer frames, f, x, y, i, fd, ndump;
    reg [1023:0] outname;

    reg capture = 0;
    always @(posedge clk) if (capture && o_de) begin
        frame[o_y*320 + o_x] = o_rgb;
        ndump = ndump + 1;
    end

    initial begin
        if (!$value$plusargs("MODE=%d",  mode))   mode   = 0;
        if (!$value$plusargs("PARAM=%d", param))  param  = 3;
        if (!$value$plusargs("CFG=%d",   cfg))    cfg    = 4;
        if (!$value$plusargs("SPLIT=%d", split))  split  = 0;
        if (!$value$plusargs("FRAMES=%d", frames)) frames = 2;
        if (!$value$plusargs("OUT=%s", outname))  outname = "out.hex";
        $readmemh("scene_rgb565.hex", img);
        ndump = 0;
        repeat (5) @(posedge clk);
        rst_n = 1;
        if ($test$plusargs("AWB")) begin            // converged gains for the test cast
            @(posedge clk); dut.gain_r = 8'd72; dut.gain_b = 8'd60;
        end
        repeat (5) @(posedge clk);
        for (f = 0; f < frames; f = f + 1) begin
            for (y = 0; y < VBL_LINES; y = y + 1) begin
                if (y == 2) vsync <= 1;
                if (y == 5) vsync <= 0;
                repeat (W + HBLANK) @(posedge clk);
            end
            if (f == frames - 1) capture = 1;
            for (y = 0; y < H; y = y + 1) begin
                for (x = 0; x < W; x = x + 1) begin            // RGB565, high byte first
                    @(negedge clk); href = 1; pixdata = img[y*W + x][15:8];
                    @(negedge clk); href = 1; pixdata = img[y*W + x][7:0];
                end
                @(negedge clk); href = 0; pixdata = 8'hFF;   // garbage in blanking
                repeat (HBLANK - 1) @(negedge clk);
            end
            repeat (20) @(posedge clk);
            capture = 0;
            $display("frame %0d done, AWB gains R=%0d B=%0d (64 = 1.0)", f, gr, gb);
        end
        fd = $fopen(outname, "w");
        for (i = 0; i < 320*240; i = i + 1) $fwrite(fd, "%06x\n", frame[i]);
        $fclose(fd);
        $display("dumped %0d pixels", ndump);
        $finish;
    end
endmodule
