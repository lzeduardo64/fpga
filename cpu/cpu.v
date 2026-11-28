`include "constants.vh"

module cpu (
  input wire clk,
  input wire rst,

  output reg [31:0] addr,
  
  input wire [31:0] data_in,
  output reg [31:0] data_out,

  output reg write
);
  reg [31:0] regs [31:0];
  reg [31:0] pc;
  reg [31:0] ir;
  reg [31:0] ipcr;


  reg [2:0] state;
  localparam INIT = 0;
  localparam FETCHING = 1;
  localparam DECODING = 2;
  localparam EXEC = 3;
  localparam MEM_WAIT = 4;
  localparam MEM_READ = 5;

  localparam PC_RESET = 32'h8000_0000;

  integer i;
  initial begin
    state = INIT;
    pc = PC_RESET;
    addr = PC_RESET;
    for (i = 0; i < 32; i = i + 1) begin
      regs[i] = 32'h0000_0000;
    end
  end

   wire [6:0] opcode;
   wire [31:0] imm;
   wire [4:0] rd;
   wire [4:0] rs1;
   wire [4:0] rs2;
   wire [2:0] funct3;
   wire [6:0] funct7;

   inst_decoder i_decoder(
     .opcode(opcode),
     .inst(ir),
     .imm(imm),
     .rd(rd),
     .rs1(rs1),
     .rs2(rs2),
     .funct3(funct3),
     .funct7(funct7)
   );

  always @(posedge clk) begin
    if (rst) begin
      state <= INIT;
    end else begin

    case (state)
      INIT: begin
        pc <= PC_RESET;
        addr <= PC_RESET;
        for (i = 0; i < 32; i = i + 1) begin
          regs[i] <= 32'h0000_0000;
        end
        write <= 0;
        state <= FETCHING;
      end

      FETCHING: begin
        ir <= data_in;
        ipcr <= addr;
        pc <= pc + 32'd4;
        addr <= pc;
        state <= DECODING;
      end

      DECODING: begin
        state <= EXEC;
      end

      EXEC: begin
        case(opcode)
          `LOAD_OPCODE: begin
            write <= 0;
            addr <= imm + regs[rs1];
            state <= MEM_WAIT;
          end
          `STORE_OPCODE: begin
            write <= 1;
            addr <= imm + regs[rs1];
            data_out <= regs[rs2];
            state <= MEM_WAIT;
          end
          `LUI_OPCODE: begin
            if (rd != 0)
              regs[rd] <= imm;
            state <= FETCHING;
          end
          `AUIPC_OPCODE: begin
            if (rd != 0)
              regs[rd] <= imm + ipcr;
            state <= FETCHING;
          end
          default: state <= FETCHING;
        endcase
      end

      MEM_WAIT: begin
        write <= 0;
        state <= MEM_READ;
      end

      MEM_READ: begin
        case(opcode)
          7'b0000011: begin
            if (rd != 0) regs[rd] <= data_in;
            addr <= pc;
            state <= FETCHING;
          end
          default: begin
            addr <= pc;
            state <= FETCHING;
          end
        endcase
      end
    endcase
  end
end

endmodule
