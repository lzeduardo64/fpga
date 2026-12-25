module spi(
  input wire clk,

  input wire miso,
  output reg mosi,
  output reg sclk,
  output reg cs,

  output reg [31:0] dout,
  input wire [31:0] din,
  input wire cpu_en,
  input wire cpu_write,
  input wire [31:0] addr
);

  reg [7:0] dout_buf;
  reg [7:0] din_buf;
  reg [3:0] bit_count;
  reg [15:0] sclk_cnt;
  reg xfer;

  localparam TARGET = 27_000_000 / (2 * 400_000) + 1;

  initial begin
    dout_buf = 8'd0;
    din_buf = 8'd0;
    bit_count = 4'd0;
    sclk_cnt = 16'd0;
    xfer = 0;
    sclk = 0;
    cs = 1;
  end

  always @(posedge clk) begin

    if (xfer & sclk_cnt != TARGET) sclk_cnt <= sclk_cnt + 16'd1;
    else if (xfer & sclk_cnt == TARGET) begin
      sclk_cnt <= 16'd0;
      sclk <= ~sclk;
      if (sclk) begin
        mosi <= dout_buf[7];
        dout_buf <= dout_buf << 1;
        bit_count <= bit_count + 1;
      end else begin
        din_buf <= {din_buf[6:0], miso};
        bit_count <= bit_count + 1;
      end
      if (bit_count == 4'd15) begin
        xfer <= 0;
      end
    end

    if (cpu_en) dout <= {22'd0, cs, xfer, din_buf};
    if (cpu_en & cpu_write) begin
      case (addr[1:0])
        2'b00: begin
          dout_buf <= {din[6:0], 1'd0};
          mosi <= din[7];
          xfer <= 1;
          bit_count <= 4'd0;
        end
        2'b01: cs <= din[0];
      endcase
    end
  end

endmodule
