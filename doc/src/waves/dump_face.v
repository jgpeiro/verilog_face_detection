// Trace windows for the face-detection diagrams (compiled with sim/tb_face.v)
module dump;
    integer t0;
    initial begin
        $dumpfile("face.vcd");
        $dumpvars(1, tb.pclk, tb.eclk, tb.lclk, tb.l_v, tb.l_x, tb.l_y, tb.l_y8);
        $dumpvars(1, tb.u_cap);
        $dumpvars(1, tb.eng.u_det, tb.eng.g_ert.u_ert);
        $dumpvars(1, tb.ab, tb.qb, tb.wb, tb.db);
        $dumpvars(1, tb.u_lcd.u_face, tb.u_lcd.hc, tb.u_lcd.vc);
        $dumpoff;
        // downscaler read-modify-write: camera line 1 of the first capture
        wait (tb.u_cap.cst == 2'd2 && tb.l_y == 9'd1); $dumpon;
        wait (tb.l_y == 9'd2); $dumpoff;
        // detector: the first block sums
        wait (tb.eng.u_det.state == 5'd9); $dumpon;
        repeat (260) @(posedge tb.eclk); $dumpoff;
        // landmarks: the first trees
        wait (tb.eng.g_ert.u_ert.state == 5'd6); $dumpon;
        repeat (260) @(posedge tb.eclk); $dumpoff;
        // overlay: two LCD lines through the eyes, in the grabbed frame
        wait (tb.grab);
        wait (tb.u_lcd.vc == 12 + 82 && tb.u_lcd.hc == 0); $dumpon;
        wait (tb.u_lcd.vc == 12 + 84 && tb.u_lcd.hc == 0); $dumpoff;
        $finish;
    end
    // sequence of the capture handshake and engine phases (for the overview diagram)
    always @(tb.cap_req or tb.cap_ack or tb.u_cap.cst or tb.eng.state or tb.face_valid)
        $display("EV %0t req=%0d ack=%0d cst=%0d eng=%0d face=%0d", $time, tb.cap_req, tb.cap_ack,
                 tb.u_cap.cst, tb.eng.state, tb.face_valid);
endmodule
