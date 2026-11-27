// Trace window for the SCCB diagram (compiled with sim/tb_sccb.v): the first write
module dump;
    initial begin
        $dumpfile("sccb.vcd");
        $dumpvars(1, tb.scl, tb.sda, tb.sda_low, tb.dut.qtick, tb.dut.sda_oe, tb.dut.sda_o,
                     tb.dut.state, tb.dut.phase, tb.dut.bitn, tb.dut.ack_bad, tb.dut.idx);
        $dumpoff;
        wait (tb.dut.state == 4'd4); $dumpon;               // S_START of the first write
        wait (tb.dut.state == 4'd7);                        // S_GAP
        #20000 $dumpoff;
        $finish;
    end
endmodule
