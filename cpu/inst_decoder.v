`include "constants.vh"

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

always @(*) begin
  case(opcode)
    `LOAD_OPCODE, `ALUI_OPCODE, `JALR_OPCODE: imm = {{20{inst[31]}}, inst[31:20] };
    `STORE_OPCODE: imm = {{20{inst[31]}}, inst[31:25], inst[11:7]};
    `LUI_OPCODE, `AUIPC_OPCODE: imm = {inst[31:12], 12'd0};
    `JAL_OPCODE: imm = { {12{inst[31]}}, inst[19:12], inst[20], inst[30:21], 1'b0 };
    `BL_OPCODE: imm = { {20{inst[31]}}, inst[7], inst[30:25], inst[11:8], 1'b0 };
    default: imm = 32'd0;
  endcase
end

endmodule
