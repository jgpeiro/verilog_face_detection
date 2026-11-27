// -----------------------------------------------------------------------------
// ui_control.v
// Two push buttons (active low) -> demo settings.
//   KEY2 (S2) short : next effect      KEY2 hold : toggle split screen
//   KEY1 (S1) short : next parameter   KEY1 hold : face detection on/off
// In the COLOR effect, KEY1 steps the colour setup (byte order, red/blue
// swap, FPGA white balance)
// instead of the filter parameter, so tuning one never disturbs the other.
// -----------------------------------------------------------------------------
module ui_control #(
    parameter CLK_HZ  = 27_000_000,
    parameter NMODES  = 11,
    parameter [2:0] PARAM_DEFAULT = 3'd3,
    parameter [2:0] COLOR_DEFAULT = 3'b100    // camera byte order, no R/B swap, FPGA WB off
)(
    input            clk,
    input            rst_n,
    input            key1_n,
    input            key2_n,
    output reg [3:0] mode,
    output reg [2:0] param,      // filter parameter 0..7
    output reg [2:0] color_cfg,  // [0] byte swap, [1] R/B swap, [2] 1 = FPGA WB off
    output reg       split,
    output reg       face_on     // face detection + overlay
);
    wire k1_short, k1_long, k2_short, k2_long;

    key_press #(.CLK_HZ(CLK_HZ)) u_k1 (.clk(clk), .rst_n(rst_n), .key_n(key1_n),
                                       .short_press(k1_short), .long_press(k1_long));
    key_press #(.CLK_HZ(CLK_HZ)) u_k2 (.clk(clk), .rst_n(rst_n), .key_n(key2_n),
                                       .short_press(k2_short), .long_press(k2_long));

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mode <= 4'd0; param <= PARAM_DEFAULT; color_cfg <= COLOR_DEFAULT; split <= 1'b0;
            face_on <= 1'b1;
        end else begin
            if (k2_short) mode  <= (mode == NMODES - 1) ? 4'd0 : mode + 4'd1;
            if (k2_long)  split <= ~split;
            if (k1_short) begin
                if (mode == 4'd0) color_cfg <= color_cfg + 3'd1;
                else              param     <= param + 3'd1;
            end
            if (k1_long)  face_on <= ~face_on;
        end
    end
endmodule

// Debounce one key and classify presses. short_press fires on release if the
// key was held < LONG_MS; long_press fires once when the hold reaches LONG_MS.
module key_press #(
    parameter CLK_HZ  = 27_000_000,
    parameter DEB_MS  = 20,
    parameter LONG_MS = 700
)(
    input      clk,
    input      rst_n,
    input      key_n,
    output reg short_press,
    output reg long_press
);
    localparam MS_DIV = CLK_HZ / 1000;

    reg [1:0]  sync;
    reg [15:0] ms_cnt;
    wire       ms_tick = (ms_cnt == MS_DIV - 1);
    reg [4:0]  deb_cnt;
    reg        pressed;          // debounced state
    reg [9:0]  hold_ms;
    reg        long_done;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sync <= 2'b11; ms_cnt <= 0; deb_cnt <= 0; pressed <= 1'b0;
            hold_ms <= 0; long_done <= 1'b0; short_press <= 1'b0; long_press <= 1'b0;
        end else begin
            sync        <= {sync[0], ~key_n};
            ms_cnt      <= ms_tick ? 16'd0 : ms_cnt + 16'd1;
            short_press <= 1'b0;
            long_press  <= 1'b0;
            if (ms_tick) begin
                // debounce: raw level must differ from 'pressed' for DEB_MS
                if (sync[1] != pressed) begin
                    if (deb_cnt == DEB_MS - 1) begin
                        deb_cnt <= 0;
                        pressed <= sync[1];
                        if (!sync[1] && !long_done) short_press <= 1'b1;  // release
                        hold_ms   <= 0;
                        long_done <= 1'b0;
                    end else deb_cnt <= deb_cnt + 1'b1;
                end else deb_cnt <= 0;

                if (pressed && !long_done) begin
                    if (hold_ms == LONG_MS - 1) begin long_press <= 1'b1; long_done <= 1'b1; end
                    else hold_ms <= hold_ms + 1'b1;
                end
            end
        end
    end
endmodule
