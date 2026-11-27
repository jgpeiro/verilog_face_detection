// Trace windows for the image-lab diagrams (compiled with sim/tb_system.v)
module dump;
    initial begin
        $dumpfile("sys.vcd");
        $dumpvars(1, tb.pclk, tb.lclk, tb.href, tb.vsync, tb.pixdata);
        $dumpvars(1, tb.u_proc);
        $dumpvars(1, tb.u_fb);
        $dumpvars(1, tb.u_lcd);
        $dumpoff;
        // camera lines 4 and 5 of the first frame (even row, then odd row)
        wait (tb.u_proc.y0 == 10'd4); $dumpon;
        wait (tb.u_proc.y0 == 10'd6); $dumpoff;
        // two LCD lines once the frame buffer holds a picture: y = 8 (title text), y = 50
        wait (tb.cam_done);
        wait (tb.u_lcd.vc == 12 + 8 && tb.u_lcd.hc == 0); $dumpon;
        wait (tb.u_lcd.vc == 12 + 9 && tb.u_lcd.hc == 0); $dumpoff;
        wait (tb.u_lcd.vc == 12 + 50 && tb.u_lcd.hc == 0); $dumpon;
        wait (tb.u_lcd.vc == 12 + 51 && tb.u_lcd.hc == 0); $dumpoff;
        $finish;
    end
endmodule
