module timer(
  input wire clk,
  input wire enable,
  input wire write,

  input wire [31:0] data_in,
  output reg [31:0] data_out,
  output wire ovlflw

);

  reg [31:0] count;
  reg [31:0] target;

  always @(posedge clk) begin
    if (count == target - 1) count <= 0;
    else count <= count + 1;

    if (enable && write) target <= data_in;
    if (enable) data_out <= count;
  end

  assign ovlflw = count == target;
endmodule
