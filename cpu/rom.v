module rom (
  input wire clk,
  input wire enable,
  input wire [31:0] addr,
  output reg [31:0] data_out
);

  reg [31:0] data[6143:0];

  initial begin
    $readmemh("build/program.hex", data);
  end

  always @(posedge clk) begin
    if (enable)
      data_out <= data[addr[14:2]];
  end
endmodule
