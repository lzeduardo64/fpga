`include "constants.vh"

module cpu (
  input wire clk,
  input wire rst,

  output reg [31:0] addr,
  
  input wire [31:0] data_in,
  output reg [31:0] data_out,

  output reg write,
  output wire [2:0] funct3,
  input wire mem_ready
);
  reg [31:0] pc;
  reg [31:0] ir;
  reg [31:0] ipcr;


  reg [3:0] state;
  localparam INIT = 0;
  localparam FETCH_IR = 1;
  localparam DECODING = 2;
  localparam EXEC = 3;
  localparam MEM_WAIT = 4;
  localparam MEM_READ = 5;
  localparam FETCH_ADDR = 6;
  localparam FETCH_WAIT = 7;
  localparam DIV_WAIT = 8;

  localparam PC_RESET = 32'h8000_0000;

  integer i;
  initial begin
    state = INIT;
    pc = PC_RESET;
    addr = PC_RESET;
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

   wire [31:0] rs1_data;
   wire [31:0] rs2_data;
   reg [31:0] rd_data;
   reg write_reg;

   reg_file i_reg_file(
    .rs1,
    .rs2,
    .rd,
    .rst,
    .clk,
    .write(write_reg),

    .rs1_data,
    .rs2_data,
    .rd_data
   );

    wire [31:0] b;
    assign b = (opcode == `ALUI_OPCODE) ? imm : opcode == `ALU_OPCODE ? rs2_data : 32'b0;
    wire altfn;
    assign altfn = (opcode == `ALUI_OPCODE && funct3 == 3'b101) ? ir[30] : opcode == `ALU_OPCODE ? funct7[5] : 1'b0;
    wire [31:0] out_alu;
    wire [31:0] out_mul;
    wire [31:0] out_div;
    reg start_div;
    wire div_end;

   alu i_alu(
      .a(rs1_data),
      .b(b),
      .mode(funct3),
      .alt(altfn),
      .out(out_alu)
   );

   multiplier i_multiplier(
      .a(rs1_data),
      .b(rs2_data),
      .mode(funct3),
      .out(out_mul)
   );

   divider i_divider(
     .a(rs1_data),
     .b(rs2_data),
     .mode(funct3),
     .out(out_div),
     .clk,
     .rst(~start_div),
     .rdy(div_end)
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
        write <= 0;
        state <= FETCH_ADDR;
        start_div <= 0;
      end

      FETCH_ADDR: begin
        addr <= pc;
        ipcr <= pc;
        write <= 0;
        state <= FETCH_WAIT;
      end

      FETCH_WAIT: begin
        state <= FETCH_IR;
      end

      FETCH_IR: begin
        ir <= data_in;
        npc <= pc + 4;
        state <= EXEC;
      end

      DECODING: begin
        write_reg <= 0;
        pc <= npc;
        state <= FETCH_ADDR;
      end

      EXEC: begin
        case(opcode)
          `LOAD_OPCODE: begin
            write <= 0;
            addr <= imm + rs1_data;
            state <= MEM_WAIT;
          end

          `STORE_OPCODE: begin
            write <= 1;
            addr <= imm + rs1_data;
            data_out <= rs2_data;
            state <= MEM_WAIT;
          end

          `LUI_OPCODE: begin
            rd_data <= imm;
            write_reg <= 1;
            state <= DECODING;
          end

          `AUIPC_OPCODE: begin
            rd_data <= imm + ipcr;
            write_reg <= 1;
            state <= DECODING;
          end

          `ALU_OPCODE: begin
            if (funct7 == 7'b0000001) begin
              if (~funct3[2]) begin
                rd_data <= out_mul;
                write_reg <= 1;
                state <= DECODING;
              end else begin
                start_div <= 1;
                state <= DIV_WAIT;
              end
            end else begin
              rd_data <= out_alu;
              write_reg <= 1;
              state <= DECODING;
            end
          end

          `ALUI_OPCODE: begin
              rd_data <= out_alu;
              write_reg <= 1;
              state <= DECODING;
          end

          `JAL_OPCODE: begin
            npc <= ipcr + imm;
            rd_data <= ipcr + 4;
            write_reg <= 1;
            state <= DECODING;
          end

          `JALR_OPCODE: begin
            npc <= (rs1_data + imm) & ~(32'b1);
            rd_data <= ipcr + 4;
            write_reg <= 1;
            state <= DECODING;
          end

          `BL_OPCODE: begin
            case (funct3)
              3'b000: if (rs1_data == rs2_data) npc <= pc + imm;
              3'b001: if (rs1_data != rs2_data) npc <= pc + imm;
              3'b100: if ($signed(rs1_data) < $signed(rs2_data)) npc <= pc + imm;
              3'b101: if ($signed(rs1_data) >= $signed(rs2_data)) npc <= pc + imm;
              3'b110: if (rs1_data < rs2_data) npc <= pc + imm;
              3'b111: if (rs1_data >= rs2_data) npc <= pc + imm;
            endcase
            state <= DECODING;
          end

          default: state <= DECODING;
        endcase
      end

      DIV_WAIT: begin
        if (div_end) begin
          rd_data <= out_div;
          start_div <= 0;
          write_reg <= 1;
          state <= DECODING;
        end
      end

      MEM_WAIT: begin
        if (mem_ready) begin
          write <= 0;
          state <= MEM_READ;
        end
      end

      MEM_READ: begin
        case(opcode)
          `LOAD_OPCODE: begin
              write_reg <= 1;
              case (funct3)
                3'b000: rd_data <= {{24{shifted[7]}}, shifted[7:0]};
                3'b001: rd_data <= {{16{shifted[15]}}, shifted[15:0]};
                3'b010: rd_data <= data_in;
                3'b100: rd_data <= {24'b0, shifted[7:0]};
                3'b101: rd_data <= {16'b0, shifted[15:0]};
              endcase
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
