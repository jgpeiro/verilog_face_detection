// -----------------------------------------------------------------------------
// ov2640_config.v
// Writes the OV2640 init table over SCCB (I2C-like, write-only, 3-phase).
// clk is the 27 MHz board clock; SCL runs at 50 kHz.
// SCL and SDA are open-drain (driven low or released): on the Dock these
// lines also go to the touch connector, HDMI DDC and the Ethernet PHY.
// A write the camera does not acknowledge is retried twice; err_count counts
// the writes that still failed (nack = any). The soft-reset write is not
// checked: the camera may reset before it acknowledges it.
// -----------------------------------------------------------------------------
module ov2640_config #(
    parameter CLK_HZ   = 27_000_000,
    parameter SCCB_HZ  = 50_000,
    parameter [7:0] DEV_ID = 8'h60          // OV2640 write address
)(
    input      clk,
    input      rst_n,
    output     scl,
    inout      sda,
    output reg done,
    output     nack,
    output reg [7:0] err_count
);
    localparam QDIV      = CLK_HZ / (SCCB_HZ * 4);   // quarter-bit period
    localparam PWRUP_CYC = CLK_HZ / 20;              // 50 ms after power-up
    localparam WAIT_CYC  = CLK_HZ / 100;             // 10 ms after soft reset
    localparam GAP_CYC   = CLK_HZ / 10000;           // 100 us between writes

    // ---- open-drain outputs (SDA also released on the 9th "ack" bits)
    reg scl_o, sda_oe, sda_o;
    assign scl = scl_o ? 1'bz : 1'b0;
    assign sda = (sda_oe && !sda_o) ? 1'b0 : 1'bz;
    reg [1:0] sda_in;
    always @(posedge clk) sda_in <= {sda_in[0], sda};

    // ---- init table
    reg  [8:0]  idx;
    wire [17:0] rom_q;
    ov2640_init_rom u_rom (.clk(clk), .addr(idx), .q(rom_q));

    // ---- state machine
    localparam S_PWRUP = 4'd0, S_FETCH = 4'd1, S_DECODE = 4'd2, S_WAIT = 4'd3,
               S_START = 4'd4, S_BITS  = 4'd5, S_STOP   = 4'd6, S_GAP  = 4'd7,
               S_DONE  = 4'd8;

    reg [3:0]  state;
    reg [23:0] cnt;          // general delay counter
    reg [7:0]  qcnt;         // quarter-bit divider
    reg [1:0]  phase;        // quarter within a bit
    reg [4:0]  bitn;         // bit index 0..26
    reg [26:0] frame;        // {id,x,addr,x,data,x}
    reg [26:0] keep;         // 1 = master drives SDA for this bit
    wire       qtick = (qcnt == QDIV - 1);
    reg        ack_bad;      // a byte of the current write was not acknowledged
    reg        is_reset;     // current write is the soft reset (COM7 = 0x80)
    reg [1:0]  tries;
    assign nack = (err_count != 8'd0);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_PWRUP; cnt <= 0; qcnt <= 0; phase <= 0; bitn <= 0;
            idx <= 0; frame <= 0; keep <= 0;
            scl_o <= 1'b1; sda_oe <= 1'b1; sda_o <= 1'b1; done <= 1'b0;
            ack_bad <= 1'b0; is_reset <= 1'b0; tries <= 2'd0; err_count <= 8'd0;
        end else begin
            qcnt <= qtick ? 8'd0 : qcnt + 8'd1;
            case (state)
            S_PWRUP: begin
                cnt <= cnt + 1'b1;
                if (cnt == PWRUP_CYC) begin cnt <= 0; state <= S_FETCH; end
            end
            S_FETCH: begin                       // ROM has 1-cycle latency
                cnt <= cnt + 1'b1;
                if (cnt == 2) begin cnt <= 0; state <= S_DECODE; end
            end
            S_DECODE: begin
                case (rom_q[17:16])
                2'd0: begin
                    frame <= {DEV_ID, 1'b1, rom_q[15:8], 1'b1, rom_q[7:0], 1'b1};
                    keep  <= {8'hFF, 1'b0, 8'hFF, 1'b0, 8'hFF, 1'b0};
                    ack_bad  <= 1'b0;
                    is_reset <= (rom_q[15:8] == 8'h12) && rom_q[7];
                    phase <= 0; state <= S_START;
                end
                2'd1:    begin cnt <= 0; state <= S_WAIT; end
                default: state <= S_DONE;
                endcase
            end
            S_WAIT: begin
                cnt <= cnt + 1'b1;
                if (cnt == WAIT_CYC) begin cnt <= 0; idx <= idx + 1'b1; state <= S_FETCH; end
            end
            S_START: if (qtick) begin            // SDA falls while SCL high
                phase <= phase + 1'b1;
                case (phase)
                2'd0: begin scl_o <= 1'b1; sda_oe <= 1'b1; sda_o <= 1'b1; end
                2'd1: begin scl_o <= 1'b1; sda_o <= 1'b0; end
                2'd2: begin scl_o <= 1'b0; sda_o <= 1'b0; end
                2'd3: begin bitn <= 0; phase <= 0; state <= S_BITS; end
                endcase
            end
            S_BITS: if (qtick) begin
                phase <= phase + 1'b1;
                case (phase)
                2'd0: begin scl_o <= 1'b0; sda_oe <= keep[26]; sda_o <= frame[26]; end
                2'd1: scl_o <= 1'b1;
                2'd2: begin
                    scl_o <= 1'b1;
                    if (!keep[26] && sda_in[1]) ack_bad <= 1'b1;   // camera did not pull SDA low
                end
                2'd3: begin
                    scl_o <= 1'b0;
                    frame <= {frame[25:0], 1'b1};
                    keep  <= {keep[25:0], 1'b1};
                    if (bitn == 26) begin phase <= 0; state <= S_STOP; end
                    else bitn <= bitn + 1'b1;
                end
                endcase
            end
            S_STOP: if (qtick) begin             // SDA rises while SCL high
                phase <= phase + 1'b1;
                case (phase)
                2'd0: begin scl_o <= 1'b0; sda_oe <= 1'b1; sda_o <= 1'b0; end
                2'd1: scl_o <= 1'b1;
                2'd2: sda_o <= 1'b1;
                2'd3: begin cnt <= 0; state <= S_GAP; end
                endcase
            end
            S_GAP: begin
                cnt <= cnt + 1'b1;
                if (cnt == GAP_CYC) begin
                    cnt <= 0;
                    if (ack_bad && !is_reset && tries != 2'd2) begin
                        tries <= tries + 2'd1;          // same table entry again
                        state <= S_DECODE;
                    end else begin
                        if (ack_bad && !is_reset && err_count != 8'hFF)
                            err_count <= err_count + 8'd1;
                        tries <= 2'd0;
                        idx   <= idx + 1'b1;
                        state <= S_FETCH;
                    end
                end
            end
            S_DONE: begin
                done <= 1'b1; scl_o <= 1'b1; sda_oe <= 1'b1; sda_o <= 1'b1;
            end
            default: state <= S_PWRUP;
            endcase
        end
    end
endmodule
