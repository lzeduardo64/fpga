module timer(
  input wire clk,
  input wire enable,
  input wire write,

  input wire [31:0] data_in,
  input wire [31:0] addr,
  output reg [31:0] data_out

);

  reg [31:0] count;
  reg [31:0] target;
  reg ovlflw;

  wire [31:0] addr_in = addr - 32'h00002004;

  initial begin
    count <= 0;
    target <= 0;
  end

  always @(posedge clk) begin
    if (enable && write && addr_in == 32'd0) begin
      target <= data_in;
      count <= 0;
      ovlflw <= 0;
    end

    if (enable && addr_in == 32'd0) data_out <= count;
    else if (enable && !write && addr_in == 32'd4) begin
      data_out <= {31'd0, ovlflw};
      ovlflw <= 0;
    end


    else if (count >= target - 1) begin
      count <= 0;
      ovlflw <= 1;
    end else begin
      count <= count + 1;
    end
  end

endmodule
