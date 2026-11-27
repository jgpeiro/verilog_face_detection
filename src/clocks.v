// -----------------------------------------------------------------------------
// clocks.v  -  PLL for the GW2A-18C (Tang Primer 20K), 27 MHz board oscillator.
//
//   27 MHz * (3+1) / (2+1) = 36 MHz      (VCO = 36 * 16 = 576 MHz)
//   CLKOUTD  = 36 / 4 = 9 MHz   -> LCD pixel clock
//   CLKOUTD3 = 36 / 3 = 12 MHz  -> OV2640 XCLK
//   CLKOUT   = 36 MHz           -> face engine
// -----------------------------------------------------------------------------
module lcd_cam_pll (
    input  clkin,
    output clk_lcd,
    output clk_cam,
    output clk_eng,
    output lock
);
    wire gnd = 1'b0;
    wire clkoutp;

    rPLL pll (
        .CLKOUT(clk_eng), .LOCK(lock), .CLKOUTP(clkoutp), .CLKOUTD(clk_lcd),
        .CLKOUTD3(clk_cam), .RESET(gnd), .RESET_P(gnd), .CLKIN(clkin), .CLKFB(gnd),
        .FBDSEL({6{gnd}}), .IDSEL({6{gnd}}), .ODSEL({6{gnd}}),
        .PSDA({4{gnd}}), .DUTYDA({4{gnd}}), .FDLY({4{gnd}})
    );
    defparam pll.FCLKIN = "27";
    defparam pll.DYN_IDIV_SEL = "false";
    defparam pll.IDIV_SEL = 2;
    defparam pll.DYN_FBDIV_SEL = "false";
    defparam pll.FBDIV_SEL = 3;
    defparam pll.DYN_ODIV_SEL = "false";
    defparam pll.ODIV_SEL = 16;
    defparam pll.PSDA_SEL = "0000";
    defparam pll.DYN_DA_EN = "true";
    defparam pll.DUTYDA_SEL = "1000";
    defparam pll.CLKOUT_FT_DIR = 1'b1;
    defparam pll.CLKOUTP_FT_DIR = 1'b1;
    defparam pll.CLKOUT_DLY_STEP = 0;
    defparam pll.CLKOUTP_DLY_STEP = 0;
    defparam pll.CLKFB_SEL = "internal";
    defparam pll.CLKOUT_BYPASS = "false";
    defparam pll.CLKOUTP_BYPASS = "false";
    defparam pll.CLKOUTD_BYPASS = "false";
    defparam pll.DYN_SDIV_SEL = 4;
    defparam pll.CLKOUTD_SRC = "CLKOUT";
    defparam pll.CLKOUTD3_SRC = "CLKOUT";
    defparam pll.DEVICE = "GW2A-18C";
endmodule
