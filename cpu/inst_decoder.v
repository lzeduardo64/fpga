module inst_decoder(
  input wire [31:0] inst,
  output wire [6:0] opcode,
  output reg [31:0] imm,
  output wire [4:0] rd,
  output wire [4:0] rs1,
  output wire [4:0] rs2,
  output wire [2:0] funct3,
  output wire [6:0] funct7
);

assign opcode = inst[6:0];
assign rd     = inst[11:7];
assign funct3 = inst[14:12];
assign rs1    = inst[19:15];
assign rs2    = inst[24:20];
assign funct7 = inst[31:25];

localparam LOAD_OPCODE = 7'b0000011;
localparam STORE_OPCODE = 7'b0100011;

always @(*) begin
  case(opcode)
    LOAD_OPCODE: imm = {{20{inst[31]}}, inst[31:20] };
    STORE_OPCODE: imm = {{20{inst[31]}}, inst[31:25], inst[11:7]};
    default: imm = 32'd0;
  endcase
end

endmodule
