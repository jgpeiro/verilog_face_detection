// Testbench: ov2640_config against a behavioural SCCB slave (open-drain bus
// with pull-ups). Decodes every write and checks it against the ROM table;
// +NOACK / +NACKRESET / +FLAKY=k exercise the retry and error count.
`timescale 1ns/1ps
module tb;
    reg clk = 0; always #18.518 clk = ~clk;   // 27 MHz
    reg rst_n = 0;
    wire scl, sda;
    pullup (scl);
    pullup (sda);
    wire done, nack; wire [7:0] err_count;
    ov2640_config dut (.clk(clk), .rst_n(rst_n), .scl(scl), .sda(sda), .done(done), .nack(nack),
                       .err_count(err_count));

    // ---- slave
    reg ack_en; reg sda_low = 0;
    assign sda = sda_low ? 1'b0 : 1'bz;
    integer nbit = 0, nbyte = 0, nwrites = 0, errors = 0, k, prev = 0, nretries = 0, ntrans = 0, flaky;
    reg nack_this;
    reg [7:0] sh; reg [7:0] bytes [0:2]; reg active = 0;
    reg [17:0] exp; integer ridx = 0;

    always @(negedge sda) if (scl === 1'b1) begin active = 1; nbit = 0; nbyte = 0; end   // START
    always @(posedge sda) if (scl === 1'b1 && active) begin                                 // STOP
        active = 0;
        while (rom(ridx) >> 16 == 1) ridx = ridx + 1;           // skip wait entries
        exp = rom(ridx);
        if (nbyte == 3 && bytes[0] == 8'h60 && bytes[1] == exp[15:8] && bytes[2] == exp[7:0]) begin
            prev = ridx; ridx = ridx + 1; nwrites = nwrites + 1;
        end else if (nbyte == 3 && bytes[0] == 8'h60 && bytes[1] == rom(prev) >> 8 & 8'hFF
                     && bytes[2] == (rom(prev) & 8'hFF)) begin
            nretries = nretries + 1;                             // same entry again
        end else begin
            errors = errors + 1;
            if (errors < 5) $display("mismatch at entry %0d: got %0d bytes %h %h %h, expected 60 %h %h",
                                     ridx, nbyte, bytes[0], bytes[1], bytes[2], exp[15:8], exp[7:0]);
        end
        ntrans = ntrans + 1;
    end
    always @(posedge scl) if (active) begin
        if (nbit < 8) sh = {sh[6:0], sda === 1'b1};
        nbit = nbit + 1;
    end
    always @(negedge scl) if (active) begin
        if (nbit == 8) begin
            bytes[nbyte] = sh; nbyte = nbyte + 1;
            // +NOACK: never acknowledge.  +NACKRESET: no ack for the soft-reset data byte.
            // +FLAKY=k: every k-th transaction is not acknowledged (its retry is).
            nack_this = !ack_en
                     || ($test$plusargs("NACKRESET") && nbyte == 3 && bytes[1] == 8'h12 && sh == 8'h80)
                     || (flaky > 0 && ntrans % flaky == flaky - 1 && nbyte == 2);
            sda_low <= !nack_this;
        end
        else if (nbit == 9) begin sda_low <= 0; nbit = 0; end
    end

    // ROM reference: the same table, extracted to rom_ref.hex
    reg [17:0] table_ref [0:511];
    initial $readmemh("rom_ref.hex", table_ref);
    function [17:0] rom; input integer i; rom = table_ref[i]; endfunction

    initial begin
        ack_en = !$test$plusargs("NOACK");
        if (!$value$plusargs("FLAKY=%d", flaky)) flaky = 0;
        #200 rst_n = 1;
        wait (done);
        $display("SCCB: %0d register writes, %0d retries, %0d mismatches against the table, error count %0d, done after %0d ms",
                 nwrites, nretries, errors, err_count, $time / 1000000);
        $finish;
    end
endmodule
