// -----------------------------------------------------------------------------
// face_overlay.v  -  LCD clock domain: draws the face engine's results.
//
// The engine's result writes (68 landmarks, face box, flags) are mirrored into
// a small distributed RAM here (written in the engine clock domain, read
// asynchronously). During every LCD line the 141 entries are scanned and the
// points that touch the NEXT line go into a 16-entry list; at the line start
// the list is swapped in and compared against the pixel position.
//   landmarks: 3x3 px dots     face box: 2 px frame
// Engine coordinates are 640x480-camera crop pixels (x 0..511, y 0..479);
// on the LCD the 320x240 picture is at (IMG_X, IMG_Y) and the detector crop
// starts 32 px into it, so screen = (OX + x/2, OY + y/2).
// Result RAM index = face_ram address - 3840:
//   0..135 points x0,y0,x1,y1..   136..139 box x0,y0,x1,y1   140 flags
// -----------------------------------------------------------------------------
module face_overlay #(
    parameter OX = 36,                 // IMG_X + 32
    parameter OY = 4                   // IMG_Y
)(
    // result mirror: write side (engine clock)
    input             wclk,
    input             we,
    input      [7:0]  waddr,
    input      [8:0]  wdata,
    // LCD side
    input             clk,
    input             rst_n,
    input             enable,          // overlay on (LCD clock domain)
    input             line_start,      // one pulse at the start of every line
    input      [8:0]  line_y,          // active y of the line that is starting
    input      [8:0]  x,               // pixel position (active coordinates)
    input      [8:0]  y,
    output reg        dot_on,          // registered: 1 clock after x/y
    output reg        box_on
);
    localparam NLIST = 16;

    // ---------------------------------------------------------------- result mirror
    (* ram_style = "distributed" *) reg [8:0] res [0:255];
    always @(posedge wclk) if (we) res[waddr] <= wdata;

    reg  [7:0] sidx;                   // 0..4 box + flags, 5..140 points
    wire [7:0] raddr = (sidx < 8'd5) ? 8'd136 + sidx : sidx - 8'd5;
    reg  [8:0] rq;
    reg        sv1;
    reg  [7:0] sidx1;
    always @(posedge clk) begin
        rq <= res[raddr];
        sv1 <= (sidx <= 8'd140);
        sidx1 <= sidx;
    end

    // ---------------------------------------------------------------- scanner
    reg [8:0]  target;
    reg [8:0]  tmpx;
    reg [8:0]  bl_x [0:NLIST-1];       // dot start column (screen)
    reg [4:0]  bl_n;
    reg [8:0]  dl_x [0:NLIST-1];
    reg [4:0]  dl_n;
    reg [8:0]  nb_x0, nb_x1, nb_y0, nb_y1, db_x0, db_x1, db_y0, db_y1;
    reg        nb_v, nb_pv, db_v, db_pv;

    wire [8:0] sy = OY + {1'b0, rq[8:1]};
    wire [9:0] dy = {1'b0, sy} - {1'b0, target};
    wire       near = (dy == 10'd0) || (dy == 10'd1) || (dy == 10'h3FF);

    integer i;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sidx <= 8'd141; target <= 0; tmpx <= 0; bl_n <= 0; dl_n <= 0;
            nb_x0 <= 0; nb_x1 <= 0; nb_y0 <= 0; nb_y1 <= 0; nb_v <= 0; nb_pv <= 0;
            db_x0 <= 0; db_x1 <= 0; db_y0 <= 0; db_y1 <= 0; db_v <= 0; db_pv <= 0;
            for (i = 0; i < NLIST; i = i + 1) begin bl_x[i] <= 0; dl_x[i] <= 0; end
        end else if (line_start) begin
            // show what was built for this line, start building the next one
            for (i = 0; i < NLIST; i = i + 1) dl_x[i] <= bl_x[i];
            dl_n <= bl_n;
            db_x0 <= nb_x0; db_x1 <= nb_x1; db_y0 <= nb_y0; db_y1 <= nb_y1;
            db_v <= nb_v; db_pv <= nb_v & nb_pv;
            bl_n <= 0; sidx <= 0; target <= line_y + 9'd1;
        end else begin
            if (sidx <= 8'd140) sidx <= sidx + 1'b1;
            if (sv1) begin
                case (sidx1)
                8'd0: nb_x0 <= OX + {1'b0, rq[8:1]};
                8'd1: nb_y0 <= OY + {1'b0, rq[8:1]};
                8'd2: nb_x1 <= OX + {1'b0, rq[8:1]};
                8'd3: nb_y1 <= OY + {1'b0, rq[8:1]};
                8'd4: begin nb_v <= rq[0]; nb_pv <= rq[1]; end
                default:
                    if (sidx1[0]) tmpx <= OX + {1'b0, rq[8:1]} - 9'd1;   // idx 5,7,..: x
                    else if (near && bl_n < NLIST) begin                 // idx 6,8,..: y
                        bl_x[bl_n] <= tmpx;
                        bl_n <= bl_n + 1'b1;
                    end
                endcase
            end
        end
    end

    // ---------------------------------------------------------------- drawing
    reg [1:0] pen;                     // remaining columns of a dot
    reg       hit;
    always @(*) begin
        hit = 1'b0;
        for (i = 0; i < NLIST; i = i + 1)
            if (i < dl_n && x == dl_x[i]) hit = 1'b1;
    end
    wire in_x   = (x >= db_x0) && (x <= db_x1);
    wire in_y   = (y >= db_y0) && (y <= db_y1);
    wire edge_h = (y == db_y0) || (y == db_y0 + 9'd1) || (y == db_y1) || (y == db_y1 - 9'd1);
    wire edge_v = (x == db_x0) || (x == db_x0 + 9'd1) || (x == db_x1) || (x == db_x1 - 9'd1);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin pen <= 0; dot_on <= 0; box_on <= 0; end
        else begin
            pen    <= line_start ? 2'd0 : (db_pv && hit) ? 2'd2 : (pen != 2'd0) ? pen - 2'd1 : 2'd0;
            dot_on <= enable && db_pv && (hit || pen != 2'd0);
            box_on <= enable && db_v && ((edge_h && in_x) || (edge_v && in_y));
        end
    end
endmodule
