`include "constants.vh"

module cpu (
  input wire clk,
  input wire rst,

  output reg [31:0] addr,
  
  input wire [31:0] data_in,
  output reg [31:0] data_out,

  output reg write,
  output wire [2:0] funct3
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
  localparam FETCH_ADDR = 6;
  localparam FETCH_WAIT = 7;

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

    wire [31:0] b;
    assign b = (opcode == `ALUI_OPCODE) ? imm : opcode == `ALU_OPCODE ? regs[rs2] : 32'b0;
    wire altfn;
    assign altfn = (opcode == `ALUI_OPCODE && funct3 == 3'b101) ? ir[30] : opcode == `ALU_OPCODE ? funct7[5] : 1'b0;
    wire [31:0] out;

   alu i_alu(
      .a(regs[rs1]),
      .b(b),
      .mode(funct3),
      .alt(altfn),
      .out(out)
   );

   reg [31:0] npc;
   wire [31:0] shifted = data_in >> {addr[1:0], 3'b000};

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
        state <= FETCH_ADDR;
      end

      FETCH_ADDR: begin
        addr <= pc;
        ipcr <= pc;
        write <= 0;
        state <= FETCH_WAIT;
      end

      FETCHING: begin
        ir <= data_in;
        npc <= pc + 4;
        state <= EXEC;
      end

      FETCH_WAIT: begin
        state <= FETCHING;
      end

      DECODING: begin
        pc <= npc;
        state <= FETCH_ADDR;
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
            state <= DECODING;
          end

          `AUIPC_OPCODE: begin
            if (rd != 0)
              regs[rd] <= imm + ipcr;
            state <= DECODING;
          end

          `ALU_OPCODE, `ALUI_OPCODE: begin
            if (rd != 0) 
              regs[rd] <= out;

            state <= DECODING;
          end

          `JAL_OPCODE: begin
            npc <= ipcr + imm;
            if (rd != 0)
              regs[rd] <= ipcr + 4;
            state <= DECODING;
          end

          `JALR_OPCODE: begin
            npc <= (regs[rs1] + imm) & ~(32'b1);
            if (rd != 0)
              regs[rd] <= ipcr + 4;
            state <= DECODING;
          end

          `BL_OPCODE: begin
            case (funct3)
              3'b000: if (regs[rs1] == regs[rs2]) npc <= pc + imm;
              3'b001: if (regs[rs1] != regs[rs2]) npc <= pc + imm;
              3'b100: if ($signed(regs[rs1]) < $signed(regs[rs2])) npc <= pc + imm;
              3'b101: if ($signed(regs[rs1]) >= $signed(regs[rs2])) npc <= pc + imm;
              3'b110: if (regs[rs1] < regs[rs2]) npc <= pc + imm;
              3'b111: if (regs[rs1] >= regs[rs2]) npc <= pc + imm;
            endcase
            state <= DECODING;
          end

          default: state <= DECODING;
        endcase
      end

      MEM_WAIT: begin
        write <= 0;
        state <= MEM_READ;
      end

      MEM_READ: begin
        case(opcode)
          `LOAD_OPCODE: begin
            if (rd != 0) begin
              case (funct3)
                3'b000: regs[rd] <= {{24{shifted[7]}}, shifted[7:0]};
                3'b001: regs[rd] <= {{16{shifted[15]}}, shifted[15:0]};
                3'b010: regs[rd] <= data_in;
                3'b100: regs[rd] <= {24'b0, shifted[7:0]};
                3'b101: regs[rd] <= {16'b0, shifted[15:0]};
              endcase
            end
            addr <= pc;
            state <= DECODING;
          end
          default: begin
            addr <= pc;
            state <= DECODING;
          end
        endcase
      end
    endcase
  end
end

endmodule
