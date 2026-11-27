// Reset release in the board-clock and LCD-clock domains (reset_sync from src/top.v)
`timescale 1ns/1ps
module tb;
    reg I_clk = 0;  always #18.518 I_clk = ~I_clk;   // 27 MHz
    reg clk_lcd = 0; initial #7 forever #55.555 clk_lcd = ~clk_lcd;   // 9 MHz
    reg pll_lock = 0, I_rst_n = 1;
    wire sys_rst_n, lcd_rst_n;
    reset_sync u_rst_sys (.clk(I_clk),   .arst_n(pll_lock & I_rst_n), .rst_n(sys_rst_n));
    reset_sync u_rst_lcd (.clk(clk_lcd), .arst_n(sys_rst_n),          .rst_n(lcd_rst_n));
    initial begin
        $dumpfile("reset.vcd"); $dumpvars(0, tb);
        #300 pll_lock = 1;
        #1400 $finish;
    end
endmodule
