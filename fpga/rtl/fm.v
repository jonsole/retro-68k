// The FM synthesiser (spec 18): retro-hw's fm_synth (its
// docs/guide/fm_synth.md), on the register bus, with its echo in block RAM.
//
// The core's 1,024 words of 16 bits are at 0x0800-0x0FFF in the custom
// block, as on retro-z80: word w at 0x0800 + 2w, so each 32-bit slot holds
// two words, the even one in its high half. The core uses none from 0x380
// up, and three registers of ours are there, in their low halves:
//   0xF00  FMGATE  RW  KEYS 15-0: bit n, note n's key is down (0 after reset)
//   0xF04  FMWTA   RW  the wavetable sample to write: table x 256 + sample
//   0xF08  FMWTD   W   its value, signed: a write of its high byte (bits
//                      15-8) stores it, and FMWTA goes on by 1
// The CPU and the copper write one half at a time; a write is one set_we
// with that half's byte enables. Reads take a clock, as audio's.
module fm (
    input  wire        clk,            // 100 MHz
    input  wire        rst,

    input  wire        rb_rd,
    input  wire        rb_wr,
    input  wire [23:2] rb_addr,
    input  wire [31:0] rb_wdata,
    input  wire [3:0]  rb_be,
    output wire [31:0] rb_rdata,

    output wire signed [15:0] out_l,
    output wire signed [15:0] out_r
);
    wire [15:0] off  = {rb_addr[15:2], 2'b00};
    wire        sel  = rb_addr[23:16] == 8'hE0 && off[15:11] == 5'b00001;    // 0x0800-0x0FFF
    wire        ours = sel && off[10:8] == 3'd7;                             // 0x0F00-0x0FFF
    wire        hi   = |rb_be[3:2];                                          // the high half: the even word
    wire [9:0]  wa_  = {off[10:2], !hi};
    wire [15:0] d    = hi ? rb_wdata[31:16] : rb_wdata[15:0];
    wire [1:0]  be   = hi ? rb_be[3:2] : rb_be[1:0];

    reg  [15:0] gate;
    reg  [11:0] wa;
    reg  [7:0]  wd_lo;
    reg         wt_we;
    reg  [11:0] wt_a;
    reg  [15:0] wt_d;
    always @(posedge clk) begin
        wt_we <= 1'b0;
        if (rst) begin
            gate <= 16'd0;
            wa   <= 12'd0;
        end else if (rb_wr && ours && !hi) case (off[7:2])
            6'd0: begin
                if (be[1]) gate[15:8] <= d[15:8];
                if (be[0]) gate[7:0]  <= d[7:0];
            end
            6'd1: begin
                if (be[1]) wa[11:8] <= d[11:8];
                if (be[0]) wa[7:0]  <= d[7:0];
            end
            6'd2: begin
                if (be[0]) wd_lo <= d[7:0];
                if (be[1]) begin
                    wt_we <= 1'b1;  wt_a <= wa;  wt_d <= {d[15:8], be[0] ? d[7:0] : wd_lo};
                    wa    <= wa + 12'd1;
                end
            end
            default: ;
        endcase
    end

    // Reads: the core's word, or one of ours, in the clock after
    wire [15:0] rb_q;
    reg         c_rd;
    reg  [31:0] g_q;
    always @(posedge clk) begin
        c_rd <= rb_rd && sel && !ours;
        g_q  <= 32'd0;
        if (rb_rd && ours && !hi) case (off[7:2])
            6'd0: g_q <= {16'd0, gate};
            6'd1: g_q <= {20'd0, wa};
            default: ;
        endcase
    end
    assign rb_rdata = c_rd ? {rb_q, rb_q} : g_q;

    fm_synth #(.NN(16), .NC(8), .RDBACK(1), .NT(16), .DLEN(14), .DLMEM(0)) syn (
        .clk(clk), .rst(rst),
        .rate(16'd2083), .gate(gate),
        .set_we(rb_wr && sel && !ours), .set_a(wa_), .set_d(d), .set_be(be),
        .rb_re(rb_rd && sel && !ours), .rb_a(wa_), .rb_q(rb_q),
        .wt_we(wt_we), .wt_a(wt_a), .wt_d(wt_d),
        .out_l(out_l), .out_r(out_r), .out_v(),
        .mem_req(), .mem_we(), .mem_addr(), .mem_wdata(),
        .mem_ack(1'b0), .mem_rvalid(1'b0), .mem_rdata(16'd0)
    );
endmodule
