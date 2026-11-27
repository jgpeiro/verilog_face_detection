// Engine unit test: loads a 64x60 image into the RAM when a capture is
// requested, runs one detection + landmark pass, dumps the results.
`timescale 1ns/1ps
module tb;
    reg clk = 0; always #13.889 clk = ~clk;          // 36 MHz
    reg rst_n = 0;
    wire        cap_req; reg cap_ack = 0;
    wire [11:0] addrb; wire web; wire [8:0] dinb, qb;
    reg  [11:0] addra = 0; reg wea = 0; reg [8:0] dina = 0; wire [8:0] qa;
    wire face_valid; wire [15:0] ndet;

    face_engine dut (
        .clk(clk), .rst_n(rst_n), .freeze(1'b0),
        .cap_req(cap_req), .cap_ack_a(cap_ack),
        .ram_addr(addrb), .ram_we(web), .ram_din(dinb), .ram_q(qb),
        .face_valid(face_valid), .n_detections(ndet));
    face_ram ram (.clka(clk), .wea(wea), .addra(addra), .dina(dina), .qa(qa),
                  .clkb(clk), .web(web), .addrb(addrb), .dinb(dinb), .qb(qb));

    reg [8:0] img [0:3839];
    integer i, fd;
    reg [1023:0] imgf, outf;
    initial begin
        if (!$value$plusargs("IMG=%s", imgf)) imgf = "img.hex";
        if (!$value$plusargs("OUT=%s", outf)) outf = "eng_out.txt";
        $readmemh(imgf, img);
        #100 rst_n = 1;
        wait (cap_req);
        for (i = 0; i < 3840; i = i + 1) begin
            @(posedge clk); wea <= 1; addra <= i; dina <= img[i];
        end
        @(posedge clk); wea <= 0;
        cap_ack <= 1; wait (!cap_req); @(posedge clk); cap_ack <= 0;
        wait (ndet == 1);
        wait (dut.state == 4'd3);          // back to F_CAP: results written
        repeat (5) @(posedge clk);
        fd = $fopen(outf, "w");
        $fwrite(fd, "found %0d box %0d %0d %0d nhits %0d\n", dut.u_det.found,
                dut.u_det.box_x, dut.u_det.box_y, dut.u_det.box_s, dut.u_det.nh);
        $fwrite(fd, "alpha %0d %0d %0d\n", dut.g_ert.u_ert.a0, dut.g_ert.u_ert.a1, dut.g_ert.u_ert.a2);
        $fwrite(fd, "hits");
        for (i = 0; i < 3*dut.u_det.nh; i = i + 1) $fwrite(fd, " %0d", ram.mem[3984+i]);
        $fwrite(fd, "\npoints");
        for (i = 0; i < 136; i = i + 1) $fwrite(fd, " %0d", ram.mem[3840+i]);
        $fwrite(fd, "\nboxram");
        for (i = 0; i < 5; i = i + 1) $fwrite(fd, " %0d", ram.mem[3976+i]);
        $fwrite(fd, "\ncycles %0t\n", $time);
        $fclose(fd);
        $finish;
    end
    initial begin #800_000_000; $display("TIMEOUT"); $finish; end
endmodule
