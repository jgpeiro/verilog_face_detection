// -----------------------------------------------------------------------------
// cam_monitor.v
// Watches the camera VSYNC from the board clock domain: frames per second
// (two BCD digits, updated once a second) and "video present" (a VSYNC edge
// within the last ~0.6 s), plus the measured frame size and the SCCB error
// count converted to decimal. Shown on the LCD to help with bring-up.
// -----------------------------------------------------------------------------
module cam_monitor #(
    parameter CLK_HZ = 27_000_000
)(
    input            clk,
    input            rst_n,
    input            vsync_a,          // camera VSYNC, asynchronous
    input     [10:0] line_bytes_a,     // camera clock domain, quasi-static
    input      [9:0] frame_lines_a,    // camera clock domain, quasi-static
    input      [7:0] err_count,        // SCCB write errors (this clock domain)
    input            det_tgl_a,        // toggles once per face detection run (other domain)
    output reg [7:0] det_bcd,          // face detection runs per second
    output reg [7:0] fps_bcd,
    output reg [11:0] width_bcd,       // pixels per line (bytes / 2)
    output reg [11:0] height_bcd,      // lines per frame
    output reg [11:0] err_bcd,
    output reg       video_ok,
    output reg       frame_tgl          // toggles every 8 frames (for an LED)
);
    // binary (0..1023) to three BCD digits, saturating at 999
    function [11:0] bcd3;
        input [9:0] bin;
        integer i;
        reg [21:0] sh;
        begin
            if (bin > 10'd999) bcd3 = 12'h999;
            else begin
                sh = {12'd0, bin};
                for (i = 0; i < 10; i = i + 1) begin
                    if (sh[13:10] > 4'd4) sh[13:10] = sh[13:10] + 4'd3;
                    if (sh[17:14] > 4'd4) sh[17:14] = sh[17:14] + 4'd3;
                    if (sh[21:18] > 4'd4) sh[21:18] = sh[21:18] + 4'd3;
                    sh = sh << 1;
                end
                bcd3 = sh[21:10];
            end
        end
    endfunction

    reg [10:0] lb_s1, lb_s2;
    reg [9:0]  fl_s1, fl_s2;
    wire [11:0] w_bcd = bcd3(lb_s2[10:1]);
    wire [11:0] h_bcd = bcd3(fl_s2);
    wire [11:0] e_bcd = bcd3({2'b00, err_count});
    always @(posedge clk) begin
        lb_s1 <= line_bytes_a;  lb_s2 <= lb_s1;
        fl_s1 <= frame_lines_a; fl_s2 <= fl_s1;
        width_bcd  <= w_bcd;
        height_bcd <= h_bcd;
        err_bcd    <= e_bcd;
    end

    reg [2:0] vs_s, dt_s;
    always @(posedge clk) begin
        vs_s <= {vs_s[1:0], vsync_a};
        dt_s <= {dt_s[1:0], det_tgl_a};
    end
    wire vs_rise = vs_s[1] && !vs_s[2];
    wire det_evt = dt_s[1] != dt_s[2];
    reg [7:0] det_cnt;

    reg [24:0] sec_cnt;
    reg [24:0] idle_cnt;
    reg [7:0]  cnt_bcd;
    reg [2:0]  div8;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sec_cnt <= 0; idle_cnt <= 0; cnt_bcd <= 0; fps_bcd <= 0; det_cnt <= 0; det_bcd <= 0;
            video_ok <= 1'b0; div8 <= 0; frame_tgl <= 1'b0;
        end else begin
            // one-second window
            if (sec_cnt == CLK_HZ - 1) begin
                sec_cnt <= 0;
                fps_bcd <= cnt_bcd;
                cnt_bcd <= {7'd0, vs_rise};
                det_bcd <= det_cnt;
                det_cnt <= {7'd0, det_evt};
            end else begin
                if (det_evt && det_cnt != 8'h99)
                    det_cnt <= (det_cnt[3:0] == 4'd9) ? {det_cnt[7:4] + 4'd1, 4'd0} : det_cnt + 8'd1;
                sec_cnt <= sec_cnt + 1'b1;
                if (vs_rise && cnt_bcd != 8'h99)
                    cnt_bcd <= (cnt_bcd[3:0] == 4'd9) ? {cnt_bcd[7:4] + 4'd1, 4'd0}
                                                     : cnt_bcd + 8'd1;
            end
            // video present
            if (vs_rise) begin
                idle_cnt <= 0; video_ok <= 1'b1;
                div8 <= div8 + 1'b1;
                if (div8 == 3'd7) frame_tgl <= ~frame_tgl;
            end else if (idle_cnt == CLK_HZ * 6 / 10) video_ok <= 1'b0;
            else idle_cnt <= idle_cnt + 1'b1;
        end
    end
endmodule
