module reg_file(
  input wire [4:0] rs1,
  input wire [4:0] rs2,
  input wire [4:0] rd,
  input wire rst,
  input wire clk,
  input wire write,

  output wire [31:0] rs1_data,
  output wire [31:0] rs2_data,
  input wire [31:0] rd_data
);

  reg [31:0] regs [31:0];
  integer i;

  assign rs1_data = rs1 == 0 ? 32'd0 : regs[rs1];
  assign rs2_data = rs2 == 0 ? 32'd0 : regs[rs2];

  always @(posedge clk) begin

    if (write) regs[rd] <= rd == 0 ? 32'd0 : rd_data;

    if (rst) begin
      for (i = 0; i < 32; i = i + 1) begin
        regs[i] <= 32'h0000_0000;
      end
    end
  end

endmodule
