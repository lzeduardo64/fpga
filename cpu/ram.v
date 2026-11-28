module ram (
  input wire clk,
  input wire enable,
  input wire write,
  input wire [31:0] addr,
  input wire [31:0] data_in,
  output reg [31:0] data_out
);

  reg [31:0] data[2047:0];

  always @(posedge clk) begin
    if (enable) begin
      if (write) begin
        data[addr[12:2]] <= data_in;
      end else begin
        data_out <= data[addr[12:2]];
      end
    end
  end
endmodule
