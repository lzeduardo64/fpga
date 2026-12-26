module sdram(
  input wire clk,
  input wire cpu_en,
  input wire cpu_write,
  input wire [2:0] cpu_funct3,
  input wire [22:0] addr,
  input wire [31:0] din,
  output reg [31:0] dout,
  output reg ready,

  output wire O_sdram_clk,
  output wire O_sdram_cke,
  output wire O_sdram_cs_n,
  output reg O_sdram_cas_n,
  output reg O_sdram_ras_n,
  output reg O_sdram_wen_n,
  output reg [3:0] O_sdram_dqm,
  output reg [10:0] O_sdram_addr,
  output reg [1:0] O_sdram_ba,
  inout wire [31:0] IO_sdram_dq
);
  reg dq_oen;
  reg [31:0] dq_out;
  assign IO_sdram_dq = dq_oen ? 32'bz : dq_out;

  reg [2:0] state;
  reg [11:0] counter;
  reg [15:0] rfrsh_counter;
  reg rfrsh_req;

  localparam CLK = 27;
  localparam delay = CLK * 100 - 1;
  localparam tRFC = 12'd3;
  localparam tRP = 12'd1;
  localparam tMRD = 12'd2;
  localparam tRFRSH = CLK * 156 / 10 - 1;
  localparam tRCD = 12'd1;
  localparam tWR = 12'd2;

  localparam [2:0]  BURST_LEN  = 3'b000;
  localparam        BURST_MODE = 1'b0;
  localparam [2:0]  CAS    = 3'd2;
  localparam [10:0] MODE_REG   = {4'b0000, CAS, BURST_MODE, BURST_LEN};

  localparam [2:0] INIT_WAIT         = 3'd0;
  localparam [2:0] IDLE              = 3'd1;
  localparam [2:0] READ              = 3'd2;
  localparam [2:0] WRITE             = 3'd3;
  localparam [2:0] WAIT_AUTO_REFRESH = 3'd4;
  localparam [2:0] WAIT_CPU = 3'd5;

  assign O_sdram_clk = ~clk;
  assign O_sdram_cke = 1;
  assign O_sdram_cs_n = 0;

  initial begin
    counter = 0;
    O_sdram_addr = 11'd0;
    state = INIT_WAIT;
    rfrsh_counter = 0;
    rfrsh_req = 0;
    dq_oen = 1'b1;
    ready <= 0;
  end

  // INIT STATE MACHINE
  always @(posedge clk) begin
    counter <= counter  + 1;
    O_sdram_ras_n <= 1;
    O_sdram_cas_n <= 1;
    O_sdram_wen_n <= 1;
    ready <= 0;

    if (rfrsh_counter == tRFRSH) begin
      rfrsh_counter <= 0;
      rfrsh_req <= 1;
    end else begin
      rfrsh_counter <= rfrsh_counter + 1;
    end

    casex ({state, counter})
      {INIT_WAIT, delay}: begin
        O_sdram_ras_n <= 0;
        O_sdram_cas_n <= 1;
        O_sdram_wen_n <= 0;
        O_sdram_addr[10] <= 1;
      end
      
      {INIT_WAIT, delay + tRP}, {INIT_WAIT, delay + tRP + tRFC}: begin
        O_sdram_ras_n <= 0;
        O_sdram_cas_n <= 0;
        O_sdram_wen_n <= 1;
      end

      {INIT_WAIT, delay + tRP + tRFC + tRFC}: begin
        O_sdram_ba    <= 2'b00;
        O_sdram_ras_n <= 0;
        O_sdram_cas_n <= 0;
        O_sdram_wen_n <= 0;
        O_sdram_addr <= MODE_REG;
      end

      {INIT_WAIT, delay + tRP + tRFC + tRFC + tMRD}: begin
        state <= IDLE;
        counter <= 0;
      end

      {IDLE, 12'bx}: begin
        if (rfrsh_req) begin
          state <= WAIT_AUTO_REFRESH;
          O_sdram_ras_n <= 0;
          O_sdram_cas_n <= 0;
          O_sdram_wen_n <= 1;
          counter <= 0;
          rfrsh_req <= 0;
        end else begin
          if (cpu_en && !ready) begin
            ready <= 0;
            counter <= 0;
            state <= cpu_write ? WRITE : READ;
            O_sdram_ba <= {addr[22], addr[21]};
            O_sdram_ras_n <= 0;
            O_sdram_cas_n <= 1;
            O_sdram_wen_n <= 1;
            O_sdram_addr <= addr[20:10];
          end
        end
      end

      {READ, tRCD}: begin
        O_sdram_ba <= {addr[22], addr[21]};
        O_sdram_ras_n <= 1;
        O_sdram_cas_n <= 0;
        O_sdram_wen_n <= 1;
        O_sdram_addr[10] <= 1'b1;
        O_sdram_addr[9:0] <= addr[9:2];
        O_sdram_dqm <= 4'b0000;
      end

      {READ, tRCD + CAS + 12'd1}: begin
        ready <= 1;
        dout <= IO_sdram_dq;
        state <= WAIT_CPU;
        counter <= 0;
      end

      {WRITE, tRCD}: begin
        case (cpu_funct3[1:0])
          2'b00: begin // SB (Byte)
            dq_out <= {4{din[7:0]}}; // replica o byte nas 4 posições
            case (addr[1:0])
              2'b00: O_sdram_dqm <= 4'b1110;
              2'b01: O_sdram_dqm <= 4'b1101;
              2'b10: O_sdram_dqm <= 4'b1011;
              2'b11: O_sdram_dqm <= 4'b0111;
            endcase
          end

        2'b01: begin // SH (Halfword)
          dq_out <= {2{din[15:0]}}; // replica os 16 bits nas 2 metades
          O_sdram_dqm <= addr[1] ? 4'b0011 : 4'b1100;
        end

        default: begin // SW (Word)
          dq_out <= din;
          O_sdram_dqm <= 4'b0000;
        end
        endcase

        O_sdram_ba <= {addr[22], addr[21]};
        O_sdram_ras_n <= 1;
        O_sdram_cas_n <= 0;
        O_sdram_wen_n <= 0;
        O_sdram_addr[10] <= 1'b1;
        O_sdram_addr[9:0] <= addr[9:2];
        dq_oen <= 1'b0;
      end

      {WRITE, tRCD + 12'b1}: begin
        dq_oen <= 1'b1;
      end

      {WRITE, tRCD + tWR + tRP}: begin
        ready <= 1;
        state <= WAIT_CPU;
        counter <= 0;
      end

      {WAIT_AUTO_REFRESH, tRFC}: begin
        state <= IDLE;
        counter <= 0;
      end

      {WAIT_CPU, 12'bx}: begin
        if (!cpu_en) begin
          state <= IDLE;
          counter <= 0;
        end
      end

    endcase
  end

endmodule
