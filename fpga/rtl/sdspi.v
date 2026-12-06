// SD card: an SPI byte master (spec 15). 100 MHz.
//
// The registers and the card's select lines around retro-hw's spi_byte
// (its docs/spec/spi_byte.md): SPI mode 0, most significant bit first, a
// byte out and one in at the same time, clocked when the CPU writes
// SDDATA. Software does the commands, answers and blocks.
`include "regmap.vh"

module sdspi (
    input  wire        clk,
    input  wire        rst,

    input  wire        rb_rd,
    input  wire        rb_wr,
    input  wire [23:2] rb_addr,
    input  wire [31:0] rb_wdata,
    input  wire [3:0]  rb_be,
    output reg  [31:0] rb_rdata,

    // The card
    output wire        sd_sclk,
    output wire        sd_mosi,
    input  wire        sd_miso,
    output wire        sd_cs0_n,
    output wire        sd_cs1_n
);
    wire [15:0] off  = {rb_addr[15:2], 2'b00};
    wire        sel  = (rb_addr[23:16] == 8'hF0) && (off[15:8] == 8'h03);

    reg         en, cs0, cs1;
    reg  [7:0]  clkdiv;

    assign sd_cs0_n = !(en && cs0);
    assign sd_cs1_n = !(en && cs1);

    wire        busy;
    wire [7:0]  rxd;                   // the last byte received
    spi_byte spi (
        .clk(clk), .rst(rst), .en(en), .div(clkdiv),
        .go(rb_wr && sel && off == `RM_SDDATA && rb_be[0]), .tx(rb_wdata[7:0]),
        .busy(busy), .rx(rxd),
        .sclk(sd_sclk), .mosi(sd_mosi), .miso(sd_miso)
    );

    always @(posedge clk) begin
        if (rst) begin
            en <= 1'b0; cs0 <= 1'b0; cs1 <= 1'b0; clkdiv <= 8'd125;
        end else if (rb_wr && sel && off == `RM_SDCON) begin
            if (rb_be[0]) begin en <= rb_wdata[0]; cs0 <= rb_wdata[1]; cs1 <= rb_wdata[2]; end
            if (rb_be[1]) clkdiv <= rb_wdata[15:8];
        end

        rb_rdata <= 32'd0;
        if (rb_rd && sel) case (off)
            `RM_SDCON:   rb_rdata <= {16'd0, clkdiv, 5'd0, cs1, cs0, en};
            `RM_SDDATA:  rb_rdata <= {23'd0, busy, rxd};
            default: ;
        endcase
    end
endmodule
