// Blackbox stub for the Gowin rPLL primitive (lint only)
(* blackbox *) module rPLL(output CLKOUT, LOCK, CLKOUTP, CLKOUTD, CLKOUTD3, input RESET, RESET_P, CLKIN, CLKFB,
  input [5:0] FBDSEL, IDSEL, ODSEL, input [3:0] PSDA, DUTYDA, FDLY);
  parameter FCLKIN="27", DYN_IDIV_SEL="false", DYN_FBDIV_SEL="false", DYN_ODIV_SEL="false", PSDA_SEL="0000",
    DYN_DA_EN="false", DUTYDA_SEL="1000", CLKFB_SEL="internal", CLKOUT_BYPASS="false", CLKOUTP_BYPASS="false",
    CLKOUTD_BYPASS="false", CLKOUTD_SRC="CLKOUT", CLKOUTD3_SRC="CLKOUT", DEVICE="GW2A-18C";
  parameter IDIV_SEL=0, FBDIV_SEL=0, ODIV_SEL=8, DYN_SDIV_SEL=2, CLKOUT_DLY_STEP=0, CLKOUTP_DLY_STEP=0;
  parameter CLKOUT_FT_DIR=1'b1, CLKOUTP_FT_DIR=1'b1;
endmodule
