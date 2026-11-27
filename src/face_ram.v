// -----------------------------------------------------------------------------
// face_ram.v  -  4096 x 9 true dual-port RAM (2 block RAMs), two clocks.
//   port A (camera PCLK): downscaler read-modify-write (face_capture.v)
//   port B (36 MHz)     : face engine (pixels, hits, landmark/box results)
// Address map:
//   0    .. 3839  64x60 detector image, 9-bit pixels (sum of 8 rows of 8-px/32)
//   3840 .. 3975  68 landmarks: x0, y0, x1, y1 ... (camera-crop pixels, 0..511)
//   3976 .. 3979  face box x0, y0, x1, y1
//   3980          flags: bit0 = face valid
//   3984 .. 4079  detector hits: x, y, size (32 x 3)
// Both ports: registered read data, 1 clock latency.
// (Tang Primer 20K port: ported from the Tang Nano 4K face lab.)
// -----------------------------------------------------------------------------
module face_ram (
    input            clka,
    input            wea,
    input     [11:0] addra,
    input      [8:0] dina,
    output reg [8:0] qa,
    input            clkb,
    input            web,
    input     [11:0] addrb,
    input      [8:0] dinb,
    output reg [8:0] qb
);
    /* verilator lint_off MULTIDRIVEN */
    reg [8:0] mem [0:4095] /* synthesis syn_ramstyle = "block_ram" */;
    /* verilator lint_on MULTIDRIVEN */

    // "no change" mode: read data holds during a write (neither user reads the
    // address it writes in the same clock). This is the form Yosys and Gowin
    // synthesis both map to a true dual-port, dual-clock block RAM.
    always @(posedge clka)
        if (wea) mem[addra] <= dina;
        else     qa <= mem[addra];

    always @(posedge clkb)
        if (web) mem[addrb] <= dinb;
        else     qb <= mem[addrb];
endmodule
