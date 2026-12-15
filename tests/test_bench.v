`timescale 1ns/1ps

// Caminho do banco de registradores (agora dentro do reg_file da CPU).
// Se renomear a instancia ou o array, e so mudar aqui.
`define REGS uut.core.i_reg_file.regs

// =====================================================================
//  test_rv32i.v  --  Teste unitário de TODAS as instruções do RV32I
//
//  Como funciona
//  -------------
//  * Cada teste é um mini-programa independente: reseta a CPU, grava
//    poucas instruções na ROM, pré-carrega registradores/RAM por
//    hierarquia, roda e confere o resultado. Um teste falho nunca
//    contamina o seguinte.
//  * Os programas são montados aqui mesmo com funções (ADD(rd,rs1,rs2),
//    LW(rd,imm,rs1), ...). As codificações foram conferidas contra o
//    assembler GNU (riscv64-unknown-elf-as).
//  * Registradores x1..x31 começam com 0xDEADBEEF ("sentinela"): se a
//    instrução ainda não existe na CPU, o rd continua com a sentinela e
//    o teste FALHA (nada passa "por acaso" por causa de zeros).
//  * Todo registrador/palavra de RAM que o teste NÃO declara como
//    resultado é conferido: tem que continuar com o valor inicial.
//    x0 tem que ser sempre 0.
//
//  O DUT agora é o módulo "top". Como o top.v prende o reset em 0
//  (assign rst = 0), este test bench força/solta o fio uut.rst por
//  hierarquia para poder resetar a CPU entre os testes.
//  O módulo gpu real usa primitivas Gowin que o Icarus não simula:
//  compile gpu_stub.v NO LUGAR de gpu.v.
//
//  Uso (Icarus Verilog):
//    iverilog -g2005 -o sim addr_decoder.v top.v cpu.v inst_decoder.v \
//             ram.v rom.v led_controller.v timer.v gpu_stub.v test_rv32i.v
//    vvp sim              -> resumo por grupo + detalhe só das falhas
//    vvp sim +verbose     -> também lista os testes que passaram
//    vvp sim +vcd         -> gera test_rv32i.vcd
//    (precisa do seu constants.vh na pasta; use -DNO_POWERON_TEST para
//     desligar o unico teste que escreve em uut.core.addr por hierarquia)
//
//  Nomes hierárquicos usados (ajuste se você renomear):
//    uut.rst (forçado)
//    uut.core.pc / uut.core.i_reg_file.regs[]   uut.ram_inst.data[]
//    uut.rom_inst.data[]             uut.tim_a.count / uut.tim_a.target   leds
// =====================================================================

module test_rv32i;

  // ---------------------------------------------------------------
  // Parâmetros do ambiente
  // ---------------------------------------------------------------
  localparam [31:0] ROM_BASE   = 32'h8000_0000;
  localparam [31:0] SENT       = 32'hDEAD_BEEF;   // valor inicial de x1..x31
  localparam [31:0] NOP_W      = 32'h0000_0013;   // addi x0,x0,0
  localparam        INIT_CYC   = 1;     // ciclos (negedge) p/ a CPU executar INIT após rst=0
  localparam        WAIT_NOPS  = 6;     // folga: espera o pc passar da última instrução + 6 palavras
  localparam        SETTLE_CYC = 8;     // ciclos extras após o pc passar da última instrução
  localparam        MAX_CYC    = 27_000_000; // timeout por teste
  localparam integer DEFAULT_TRACE_STEPS = 000; // altere ou use +steps=N

  // ---------------------------------------------------------------
  // DUT
  // ---------------------------------------------------------------
  reg  clk;
  reg  rst;
  wire [5:0] leds;

  wire       tmds_clk_p, tmds_clk_n;
  wire [2:0] tmds_d_p,   tmds_d_n;

  top uut (
    .b_clk(clk),
    .tmds_clk_p(tmds_clk_p), .tmds_clk_n(tmds_clk_n),
    .tmds_d_p(tmds_d_p),     .tmds_d_n(tmds_d_n),
    .leds(leds)
  );

  // O top.v prende o reset em 0 (assign rst = 0). Para o test bench poder
  // resetar a CPU, força-se o fio por hierarquia e solta-se depois.
  always @(rst) begin
    if (rst === 1'b1) force   uut.rst = 1'b1;
    else              release uut.rst;
  end

  initial begin
    clk = 0;
    forever #18.518 clk = ~clk;      // ~27 MHz
  end

  // ---------------------------------------------------------------
  // Opcodes
  // ---------------------------------------------------------------
  localparam [6:0] OP_LUI    = 7'b0110111;
  localparam [6:0] OP_AUIPC  = 7'b0010111;
  localparam [6:0] OP_JAL    = 7'b1101111;
  localparam [6:0] OP_JALR   = 7'b1100111;
  localparam [6:0] OP_BRANCH = 7'b1100011;
  localparam [6:0] OP_LOAD   = 7'b0000011;
  localparam [6:0] OP_STORE  = 7'b0100011;
  localparam [6:0] OP_IMM    = 7'b0010011;
  localparam [6:0] OP_REG    = 7'b0110011;
  localparam [6:0] OP_FENCE  = 7'b0001111;
  localparam [6:0] OP_SYSTEM = 7'b1110011;

  // ---------------------------------------------------------------
  // "Assembler": codificadores por formato
  // ---------------------------------------------------------------
  function [31:0] enc_r;
    input [6:0] f7; input [4:0] rs2; input [4:0] rs1;
    input [2:0] f3; input [4:0] rd;  input [6:0] op;
    enc_r = {f7, rs2, rs1, f3, rd, op};
  endfunction

  function [31:0] enc_i;
    input [11:0] imm; input [4:0] rs1; input [2:0] f3;
    input [4:0] rd;   input [6:0] op;
    enc_i = {imm, rs1, f3, rd, op};
  endfunction

  function [31:0] enc_s;
    input [11:0] imm; input [4:0] rs2; input [4:0] rs1;
    input [2:0] f3;
    enc_s = {imm[11:5], rs2, rs1, f3, imm[4:0], OP_STORE};
  endfunction

  function [31:0] enc_b;
    input [12:0] imm; input [4:0] rs2; input [4:0] rs1; input [2:0] f3;
    enc_b = {imm[12], imm[10:5], rs2, rs1, f3, imm[4:1], imm[11], OP_BRANCH};
  endfunction

  function [31:0] enc_u;
    input [19:0] imm; input [4:0] rd; input [6:0] op;
    enc_u = {imm, rd, op};
  endfunction

  function [31:0] enc_j;
    input [20:0] imm; input [4:0] rd;
    enc_j = {imm[20], imm[10:1], imm[11], imm[19:12], rd, OP_JAL};
  endfunction

  // --- U / J ---
  function [31:0] LUI;   input [4:0] rd; input [19:0] imm; LUI   = enc_u(imm, rd, OP_LUI);   endfunction
  function [31:0] AUIPC; input [4:0] rd; input [19:0] imm; AUIPC = enc_u(imm, rd, OP_AUIPC); endfunction
  function [31:0] JAL;   input [4:0] rd; input [20:0] off; JAL   = enc_j(off, rd);           endfunction
  // jalr rd, imm(rs1)
  function [31:0] JALR;  input [4:0] rd; input [11:0] imm; input [4:0] rs1;
    JALR = enc_i(imm, rs1, 3'b000, rd, OP_JALR);
  endfunction

  // --- Branches: Bxx rs1, rs2, offset_em_bytes ---
  function [31:0] BEQ;  input [4:0] rs1, rs2; input [12:0] off; BEQ  = enc_b(off, rs2, rs1, 3'b000); endfunction
  function [31:0] BNE;  input [4:0] rs1, rs2; input [12:0] off; BNE  = enc_b(off, rs2, rs1, 3'b001); endfunction
  function [31:0] BLT;  input [4:0] rs1, rs2; input [12:0] off; BLT  = enc_b(off, rs2, rs1, 3'b100); endfunction
  function [31:0] BGE;  input [4:0] rs1, rs2; input [12:0] off; BGE  = enc_b(off, rs2, rs1, 3'b101); endfunction
  function [31:0] BLTU; input [4:0] rs1, rs2; input [12:0] off; BLTU = enc_b(off, rs2, rs1, 3'b110); endfunction
  function [31:0] BGEU; input [4:0] rs1, rs2; input [12:0] off; BGEU = enc_b(off, rs2, rs1, 3'b111); endfunction

  // --- Loads: Lx rd, imm(rs1) ---
  function [31:0] LB;  input [4:0] rd; input [11:0] imm; input [4:0] rs1; LB  = enc_i(imm, rs1, 3'b000, rd, OP_LOAD); endfunction
  function [31:0] LH;  input [4:0] rd; input [11:0] imm; input [4:0] rs1; LH  = enc_i(imm, rs1, 3'b001, rd, OP_LOAD); endfunction
  function [31:0] LW;  input [4:0] rd; input [11:0] imm; input [4:0] rs1; LW  = enc_i(imm, rs1, 3'b010, rd, OP_LOAD); endfunction
  function [31:0] LBU; input [4:0] rd; input [11:0] imm; input [4:0] rs1; LBU = enc_i(imm, rs1, 3'b100, rd, OP_LOAD); endfunction
  function [31:0] LHU; input [4:0] rd; input [11:0] imm; input [4:0] rs1; LHU = enc_i(imm, rs1, 3'b101, rd, OP_LOAD); endfunction

  // --- Stores: Sx rs2, imm(rs1) ---
  function [31:0] SB; input [4:0] rs2; input [11:0] imm; input [4:0] rs1; SB = enc_s(imm, rs2, rs1, 3'b000); endfunction
  function [31:0] SH; input [4:0] rs2; input [11:0] imm; input [4:0] rs1; SH = enc_s(imm, rs2, rs1, 3'b001); endfunction
  function [31:0] SW; input [4:0] rs2; input [11:0] imm; input [4:0] rs1; SW = enc_s(imm, rs2, rs1, 3'b010); endfunction

  // --- OP-IMM: xxxI rd, rs1, imm ---
  function [31:0] ADDI;  input [4:0] rd, rs1; input [11:0] imm; ADDI  = enc_i(imm, rs1, 3'b000, rd, OP_IMM); endfunction
  function [31:0] SLTI;  input [4:0] rd, rs1; input [11:0] imm; SLTI  = enc_i(imm, rs1, 3'b010, rd, OP_IMM); endfunction
  function [31:0] SLTIU; input [4:0] rd, rs1; input [11:0] imm; SLTIU = enc_i(imm, rs1, 3'b011, rd, OP_IMM); endfunction
  function [31:0] XORI;  input [4:0] rd, rs1; input [11:0] imm; XORI  = enc_i(imm, rs1, 3'b100, rd, OP_IMM); endfunction
  function [31:0] ORI;   input [4:0] rd, rs1; input [11:0] imm; ORI   = enc_i(imm, rs1, 3'b110, rd, OP_IMM); endfunction
  function [31:0] ANDI;  input [4:0] rd, rs1; input [11:0] imm; ANDI  = enc_i(imm, rs1, 3'b111, rd, OP_IMM); endfunction
  function [31:0] SLLI;  input [4:0] rd, rs1; input [4:0] sh;   SLLI  = enc_i({7'b0000000, sh}, rs1, 3'b001, rd, OP_IMM); endfunction
  function [31:0] SRLI;  input [4:0] rd, rs1; input [4:0] sh;   SRLI  = enc_i({7'b0000000, sh}, rs1, 3'b101, rd, OP_IMM); endfunction
  function [31:0] SRAI;  input [4:0] rd, rs1; input [4:0] sh;   SRAI  = enc_i({7'b0100000, sh}, rs1, 3'b101, rd, OP_IMM); endfunction

  // --- OP: xxx rd, rs1, rs2 ---
  function [31:0] ADD;  input [4:0] rd, rs1, rs2; ADD  = enc_r(7'b0000000, rs2, rs1, 3'b000, rd, OP_REG); endfunction
  function [31:0] SUB;  input [4:0] rd, rs1, rs2; SUB  = enc_r(7'b0100000, rs2, rs1, 3'b000, rd, OP_REG); endfunction
  function [31:0] SLL;  input [4:0] rd, rs1, rs2; SLL  = enc_r(7'b0000000, rs2, rs1, 3'b001, rd, OP_REG); endfunction
  function [31:0] SLT;  input [4:0] rd, rs1, rs2; SLT  = enc_r(7'b0000000, rs2, rs1, 3'b010, rd, OP_REG); endfunction
  function [31:0] SLTU; input [4:0] rd, rs1, rs2; SLTU = enc_r(7'b0000000, rs2, rs1, 3'b011, rd, OP_REG); endfunction
  function [31:0] XOR; input [4:0] rd, rs1, rs2; XOR = enc_r(7'b0000000, rs2, rs1, 3'b100, rd, OP_REG); endfunction
  function [31:0] SRL;  input [4:0] rd, rs1, rs2; SRL  = enc_r(7'b0000000, rs2, rs1, 3'b101, rd, OP_REG); endfunction
  function [31:0] SRA;  input [4:0] rd, rs1, rs2; SRA  = enc_r(7'b0100000, rs2, rs1, 3'b101, rd, OP_REG); endfunction
  function [31:0] OR;  input [4:0] rd, rs1, rs2; OR  = enc_r(7'b0000000, rs2, rs1, 3'b110, rd, OP_REG); endfunction
  function [31:0] AND; input [4:0] rd, rs1, rs2; AND = enc_r(7'b0000000, rs2, rs1, 3'b111, rd, OP_REG); endfunction

  // --- OP (Extensão M): xxx rd, rs1, rs2 (funct7 = 7'b0000001) ---
  function [31:0] MUL;    input [4:0] rd, rs1, rs2; MUL    = enc_r(7'b0000001, rs2, rs1, 3'b000, rd, OP_REG); endfunction
  function [31:0] MULH;   input [4:0] rd, rs1, rs2; MULH   = enc_r(7'b0000001, rs2, rs1, 3'b001, rd, OP_REG); endfunction
  function [31:0] MULHSU; input [4:0] rd, rs1, rs2; MULHSU = enc_r(7'b0000001, rs2, rs1, 3'b010, rd, OP_REG); endfunction
  function [31:0] MULHU;  input [4:0] rd, rs1, rs2; MULHU  = enc_r(7'b0000001, rs2, rs1, 3'b011, rd, OP_REG); endfunction
  function [31:0] DIV;    input [4:0] rd, rs1, rs2; DIV    = enc_r(7'b0000001, rs2, rs1, 3'b100, rd, OP_REG); endfunction
  function [31:0] DIVU;   input [4:0] rd, rs1, rs2; DIVU   = enc_r(7'b0000001, rs2, rs1, 3'b101, rd, OP_REG); endfunction
  function [31:0] REM;    input [4:0] rd, rs1, rs2; REM    = enc_r(7'b0000001, rs2, rs1, 3'b110, rd, OP_REG); endfunction
  function [31:0] REMU;   input [4:0] rd, rs1, rs2; REMU   = enc_r(7'b0000001, rs2, rs1, 3'b111, rd, OP_REG); endfunction

  // --- Sistema ---
  function [31:0] FENCE;  input dummy; FENCE  = 32'h0FF0_000F; endfunction   // fence iorw,iorw
  function [31:0] ECALL;  input dummy; ECALL  = 32'h0000_0073; endfunction
  function [31:0] EBREAK; input dummy; EBREAK = 32'h0010_0073; endfunction

  // ---------------------------------------------------------------
  // Estado do framework
  // ---------------------------------------------------------------
  reg         verbose;
  integer     prog_cur;       // próximo índice de palavra da ROM a gravar
  integer     prog_last;      // índice da última instrução executada pelo programa
  reg [31:0]  rinit [0:31];   // valores iniciais dos registradores
  reg [31:0]  ram_shadow [0:2047];
  reg [2047:0] ram_touched;
  reg [31:0]  reg_touched;
  reg         t_fail;
  reg         timed_out;
  reg         reset_ok;
  reg         poweron;        // emula o estado de power-on (addr = PC_RESET) antes do reset
  reg [8*48-1:0] t_name;
  reg [8*32-1:0] g_name;
  integer     g_pass, g_total, tot_pass, tot_total, groups_fail;

  // ---------------------------------------------------------------
  // Tasks do framework
  // ---------------------------------------------------------------
  task grp;
    input [8*32-1:0] name;
    begin
      g_name  = name;
      g_pass  = 0;
      g_total = 0;
      $display("\n--- %0s ---", name);
    end
  endtask

  task grp_end;
    begin
      if (g_pass == g_total) $display("[ OK  ] %0s  %0d/%0d", g_name, g_pass, g_total);
      else begin
        $display("[FALHA] %0s  %0d/%0d", g_name, g_pass, g_total);
        groups_fail = groups_fail + 1;
      end
    end
  endtask

  // Prepara um novo teste (ROM = NOPs, RAM = padrão, regs = sentinela)
  task begin_test;
    input [8*48-1:0] name;
    integer n;
    begin
      t_name      = name;
      t_fail      = 0;
      timed_out   = 0;
      poweron     = 0;
      reg_touched = 32'd0;
      ram_touched = {2048{1'b0}};
      for (n = 0; n < 2048; n = n + 1) begin
        uut.rom_inst.data[n] = NOP_W;
        uut.ram_inst.data[n] = 32'hC0DE_0000 + n;
        ram_shadow[n]        = 32'hC0DE_0000 + n;
      end
      rinit[0] = 32'd0;
      for (n = 1; n < 32; n = n + 1) rinit[n] = SENT;
      prog_cur  = 1;                      // palavra 0 = NOP (preâmbulo)
      prog_last = 0;
    end
  endtask

  task setr;                              // valor inicial de um registrador
    input integer r; input [31:0] v;
    begin rinit[r] = v; end
  endtask

  task ram_put;                           // valor inicial de uma palavra da RAM
    input integer widx; input [31:0] v;
    begin
      uut.ram_inst.data[widx] = v;
      ram_shadow[widx]        = v;
    end
  endtask

  task emit;                              // grava uma instrução e avança o cursor
    input [31:0] w;
    begin
      uut.rom_inst.data[prog_cur] = w;
      prog_last = prog_cur;
      prog_cur  = prog_cur + 1;
    end
  endtask

  task org;                               // move o cursor (programas esparsos)
    input integer idx;
    begin prog_cur = idx; end
  endtask

  task finish_at;                         // última instrução do caminho executado
    input integer idx;
    begin prog_last = idx; end
  endtask

  task run_prog;
    integer n, cyc;
    reg [31:0] win_lo, win_hi;
    reg in_win;
    reg ok;
    begin
      rst = 1;
      repeat (2) @(negedge clk);
`ifndef NO_POWERON_TEST
      // No FPGA, 'addr' nasce com PC_RESET (initial). Reproduz isso.
      if (poweron) uut.core.addr = ROM_BASE;
`endif
      rst = 0;
      repeat (INIT_CYC) @(negedge clk);         // a CPU executa INIT (zera regs, pc=ROM_BASE)

      ok = (uut.core.pc === ROM_BASE);
      for (n = 0; n < 32; n = n + 1)
        if (`REGS[n] !== 32'd0) ok = 0;
      reset_ok = ok;

      for (n = 1; n < 32; n = n + 1) `REGS[n] = rinit[n];

      // Janela de parada: o pc precisa ENTRAR nela (nao basta ser maior), pois
      // programas esparsos pulam para enderecos distantes antes do fim.
      win_lo = ROM_BASE + 4 * (prog_last + 1 + WAIT_NOPS);
      win_hi = win_lo + 32'd28;
      cyc = 0;
      in_win = 1'b0;
      while ((in_win !== 1'b1) && (cyc < MAX_CYC)) begin
        @(negedge clk);
        cyc = cyc + 1;
        in_win = (uut.core.pc >= win_lo) && (uut.core.pc <= win_hi);
      end
      timed_out = (cyc >= MAX_CYC);
      repeat (SETTLE_CYC) @(negedge clk);

      if (timed_out) begin
        if (!t_fail) $display("  FALHOU: %0s", t_name);
        t_fail = 1;
        $display("    TIMEOUT: pc=%h nunca chegou na janela %h..%h", uut.core.pc, win_lo, win_hi);
      end
    end
  endtask

  task fail_hdr;
    begin
      if (!t_fail) $display("  FALHOU: %0s", t_name);
      t_fail = 1;
    end
  endtask

  task chk_reg;                           // confere registrador inteiro (32 bits)
    input integer r; input [31:0] exp;
    begin
      reg_touched[r] = 1'b1;
      if (`REGS[r] !== exp) begin
        fail_hdr;
        $display("    x%0d: esperado=%h obtido=%h", r, exp, `REGS[r]);
      end
    end
  endtask

  task chk_reg_mask;                      // confere só os bits marcados em mask
    input integer r; input [31:0] exp; input [31:0] mask;
    begin
      reg_touched[r] = 1'b1;
      if ((`REGS[r] & mask) !== (exp & mask)) begin
        fail_hdr;
        $display("    x%0d (mask %h): esperado=%h obtido=%h", r, mask, exp & mask, `REGS[r] & mask);
      end
    end
  endtask

  task chk_ram;                           // confere uma palavra da RAM
    input integer widx; input [31:0] exp;
    begin
      ram_touched[widx] = 1'b1;
      if (uut.ram_inst.data[widx] !== exp) begin
        fail_hdr;
        $display("    RAM[0x%h]: esperado=%h obtido=%h", widx * 4, exp, uut.ram_inst.data[widx]);
      end
    end
  endtask

  // Fecha o teste: confere "nada mais mudou" e contabiliza
  task end_test;
    integer n;
    integer shown;
    begin
      for (n = 1; n < 32; n = n + 1)
        if (!reg_touched[n] && `REGS[n] !== rinit[n]) begin
          fail_hdr;
          $display("    x%0d NAO deveria mudar: inicial=%h obtido=%h", n, rinit[n], `REGS[n]);
        end
      if (`REGS[0] !== 32'd0) begin
        fail_hdr;
        $display("    x0 deveria ser 0, obtido=%h", `REGS[0]);
      end
      shown = 0;
      for (n = 0; n < 2048; n = n + 1)
        if (!ram_touched[n] && uut.ram_inst.data[n] !== ram_shadow[n] && shown < 3) begin
          fail_hdr;
          shown = shown + 1;
          $display("    RAM[0x%h] NAO deveria mudar: inicial=%h obtido=%h", n * 4, ram_shadow[n], uut.ram_inst.data[n]);
        end

      g_total   = g_total + 1;
      tot_total = tot_total + 1;
      if (!t_fail) begin
        g_pass   = g_pass + 1;
        tot_pass = tot_pass + 1;
        if (verbose) $display("  ok: %0s", t_name);
      end
    end
  endtask

  // ---------------------------------------------------------------
  // Rastreamento do programa real carregado de build/program.hex
  // ---------------------------------------------------------------
  task dump_regs;
    integer n;
    begin
      $display("  Registradores:");
      for (n = 0; n < 32; n = n + 1) begin
        $write("    x%0d=%08h", n, `REGS[n]);
        if ((n % 4) == 3)
          $write("\n");
        else
          $write("  ");
      end
    end
  endtask

  task trace_instruction;
    reg [31:0] instr;
    reg [31:0] instr_pc;
    begin
      // O estado 3 e EXEC. Captura a instrucao que esta prestes a executar.
      wait (uut.core.state == 3);
      instr    = uut.core.ir;
      instr_pc = uut.core.ipcr;

      // Espera a conclusao completa, inclusive os ciclos de LOAD/STORE.
      // O estado 1 e FETCHING, para onde a CPU retorna ao terminar.
      @(posedge clk);
      #1;
      while (uut.core.state != 1)
        @(negedge clk);
      #1;

      $display("\n--------------------------------------------");
      $display("PC          : %08h", instr_pc);
      $display("Instrucao   : %08h", instr);
      $display("Proximo PC  : %08h", uut.core.pc);
      $display("LEDs        : %b", ~leds);
      $display("Timer       : count=%0d  target=%0d", uut.tim_a.count, uut.tim_a.target);
      dump_regs;
      $display("--------------------------------------------");
    end
  endtask

  // ---------------------------------------------------------------
  // Helpers de teste por formato
  // ---------------------------------------------------------------

  // R-type: x1=a, x2=b ; confere registrador rd
  task t_rr_rd;
    input [8*48-1:0] nm; input [31:0] instr; input integer rd;
    input [31:0] a; input [31:0] b; input [31:0] exp;
    begin
      begin_test(nm);
      setr(1, a); setr(2, b);
      emit(instr);
      run_prog;
      chk_reg(rd, exp);
      end_test;
    end
  endtask

  task t_rr;   // rd = x3
    input [8*48-1:0] nm; input [31:0] instr;
    input [31:0] a; input [31:0] b; input [31:0] exp;
    begin t_rr_rd(nm, instr, 3, a, b, exp); end
  endtask

  // I-type ALU: x1=a ; confere rd
  task t_ri_rd;
    input [8*48-1:0] nm; input [31:0] instr; input integer rd;
    input [31:0] a; input [31:0] exp;
    begin
      begin_test(nm);
      setr(1, a);
      emit(instr);
      run_prog;
      chk_reg(rd, exp);
      end_test;
    end
  endtask

  task t_ri;   // rd = x3
    input [8*48-1:0] nm; input [31:0] instr; input [31:0] a; input [31:0] exp;
    begin t_ri_rd(nm, instr, 3, a, exp); end
  endtask

  // Padrão de RAM usado nos testes de load
  //   RAM[0x000] = 00C0FFEE
  //   RAM[0x100] = 80F17F01  (bytes: +0=01 +1=7F +2=F1 +3=80)
  //   RAM[0x104] = A1B2C3D4
  //   RAM[0x7FC] = 5A5AA5A5
  task t_ld;
    input [8*48-1:0] nm; input [31:0] instr; input [31:0] base; input [31:0] exp;
    begin
      begin_test(nm);
      ram_put(0,   32'h00C0FFEE);
      ram_put(64,  32'h80F17F01);
      ram_put(65,  32'hA1B2C3D4);
      ram_put(511, 32'h5A5AA5A5);
      setr(1, base);
      emit(instr);
      run_prog;
      chk_reg(3, exp);
      end_test;
    end
  endtask

  // Store: RAM[0x100] = AABBCCDD ; x1=base, x2=val ; confere RAM[widx]
  task t_st;
    input [8*48-1:0] nm; input [31:0] instr; input [31:0] base; input [31:0] val;
    input integer widx; input [31:0] exp;
    begin
      begin_test(nm);
      ram_put(64, 32'hAABBCCDD);
      setr(1, base); setr(2, val);
      emit(instr);
      run_prog;
      chk_ram(widx, exp);
      end_test;
    end
  endtask

  // Branch simples. Layout:  [1]=Bxx  [2]=LUI x3,1 (pulado se tomado)  [3]=LUI x4,2 (destino)
  task t_br;
    input [8*48-1:0] nm; input [31:0] instr; input [31:0] a; input [31:0] b; input taken;
    begin
      begin_test(nm);
      setr(1, a); setr(2, b);
      emit(instr);            // idx1 : Bxx x1,x2,+8
      emit(LUI(3, 20'h1));    // idx2 : marcador
      emit(LUI(4, 20'h2));    // idx3 : destino
      run_prog;
      chk_reg(4, 32'h0000_2000);
      chk_reg(3, taken ? SENT : 32'h0000_1000);
      end_test;
    end
  endtask

  // Instrução que não deve ter efeito algum e a execução deve continuar
  task t_nop_like;
    input [8*48-1:0] nm; input [31:0] instr;
    begin
      begin_test(nm);
      emit(instr);
      emit(LUI(3, 20'h1));
      run_prog;
      chk_reg(3, 32'h0000_1000);
      end_test;
    end
  endtask

  // Confere codificação do próprio test bench (sanidade do "assembler")
  task t_enc;
    input [8*48-1:0] nm; input [31:0] got; input [31:0] exp;
    begin
      t_name = nm;
      t_fail = 0;
      if (got !== exp) begin
        fail_hdr;
        $display("    codificacao: esperado=%h obtido=%h", exp, got);
      end
      g_total   = g_total + 1;
      tot_total = tot_total + 1;
      if (!t_fail) begin
        g_pass = g_pass + 1; tot_pass = tot_pass + 1;
        if (verbose) $display("  ok: %0s", t_name);
      end
    end
  endtask

  // ---------------------------------------------------------------
  // Programa de teste
  // ---------------------------------------------------------------
  integer i;
  integer trace_steps;

  initial begin
    verbose     = $test$plusargs("verbose");
    if ($test$plusargs("vcd")) begin
      $dumpfile("test_rv32i.vcd");
      $dumpvars(0, test_rv32i);
    end
    tot_pass    = 0;
    tot_total   = 0;
    groups_fail = 0;
    // O #1 inicial garante que o always @(rst) (que força uut.rst) já
    // esteja esperando quando rst mudar de x para 1.
    #1; rst = 1; #1;

    // =============================================================
    // 0. Sanidade das codificações do próprio test bench
    //    (valores gerados pelo assembler GNU riscv64-unknown-elf-as)
    // =============================================================
    grp("TB: codificacoes");
    t_enc("nop",              ADDI(0,0,0),            32'h00000013);
    t_enc("addi x1,x0,1",     ADDI(1,0,1),            32'h00100093);
    t_enc("addi x3,x1,-1",    ADDI(3,1,-1),           32'hfff08193);
    t_enc("add x3,x1,x2",     ADD(3,1,2),             32'h002081b3);
    t_enc("sub x3,x1,x2",     SUB(3,1,2),             32'h402081b3);
    t_enc("sll x3,x1,x2",     SLL(3,1,2),             32'h002091b3);
    t_enc("slt x3,x1,x2",     SLT(3,1,2),             32'h0020a1b3);
    t_enc("sltu x3,x1,x2",    SLTU(3,1,2),            32'h0020b1b3);
    t_enc("xor x3,x1,x2",     XOR(3,1,2),            32'h0020c1b3);
    t_enc("srl x3,x1,x2",     SRL(3,1,2),             32'h0020d1b3);
    t_enc("sra x3,x1,x2",     SRA(3,1,2),             32'h4020d1b3);
    t_enc("or x3,x1,x2",      OR(3,1,2),             32'h0020e1b3);
    t_enc("and x3,x1,x2",     AND(3,1,2),            32'h0020f1b3);
    t_enc("slli x3,x1,5",     SLLI(3,1,5),            32'h00509193);
    t_enc("srli x3,x1,5",     SRLI(3,1,5),            32'h0050d193);
    t_enc("srai x3,x1,5",     SRAI(3,1,5),            32'h4050d193);
    t_enc("slti x3,x1,-5",    SLTI(3,1,-5),           32'hffb0a193);
    t_enc("sltiu x3,x1,7",    SLTIU(3,1,7),           32'h0070b193);
    t_enc("xori x3,x1,-1",    XORI(3,1,-1),           32'hfff0c193);
    t_enc("ori x3,x1,0x7ff",  ORI(3,1,12'h7FF),       32'h7ff0e193);
    t_enc("andi x3,x1,-2048", ANDI(3,1,12'h800),      32'h8000f193);
    t_enc("lui x9,0x12345",   LUI(9,20'h12345),       32'h123454b7);
    t_enc("auipc x3,0xfffff", AUIPC(3,20'hFFFFF),     32'hfffff197);
    t_enc("jal x1,+8",        JAL(1,8),               32'h008000ef);
    t_enc("jal x0,-4096",     JAL(0,-4096),           32'h800ff06f);
    t_enc("jal x5,+4096",     JAL(5,4096),            32'h000012ef);
    t_enc("jal x0,+2048",     JAL(0,2048),            32'h0010006f);
    t_enc("jalr x0,0(x1)",    JALR(0,0,1),            32'h00008067);
    t_enc("jalr x5,-4(x1)",   JALR(5,-4,1),           32'hffc082e7);
    t_enc("beq x1,x2,+8",     BEQ(1,2,8),             32'h00208463);
    t_enc("bne x1,x2,-8",     BNE(1,2,-8),            32'hfe209ce3);
    t_enc("blt x1,x2,+400",   BLT(1,2,400),           32'h1820c863);
    t_enc("bge x1,x2,-400",   BGE(1,2,-400),          32'he620d8e3);
    t_enc("bltu x1,x2,+2048", BLTU(1,2,2048),         32'h0020e0e3);
    t_enc("bgeu x1,x2,-4096", BGEU(1,2,-4096),        32'h8020f063);
    t_enc("lb x3,-2048(x1)",  LB(3,12'h800,1),        32'h80008183);
    t_enc("lh x3,2(x1)",      LH(3,2,1),              32'h00209183);
    t_enc("lw x2,4(x1)",      LW(2,4,1),              32'h0040a103);
    t_enc("lbu x3,1(x1)",     LBU(3,1,1),             32'h0010c183);
    t_enc("lhu x3,2(x1)",     LHU(3,2,1),             32'h0020d183);
    t_enc("sb x2,-1(x1)",     SB(2,-1,1),             32'hfe208fa3);
    t_enc("sh x2,2(x1)",      SH(2,2,1),              32'h00209123);
    t_enc("sw x4,-8(x3)",     SW(4,-8,3),             32'hfe41ac23);
    t_enc("sw x2,2047(x3)",   SW(2,12'h7FF,3),        32'h7e21afa3);
    t_enc("fence",            FENCE(0),               32'h0ff0000f);
    t_enc("ecall",            ECALL(0),               32'h00000073);
    t_enc("ebreak",           EBREAK(0),              32'h00100073);
    grp_end;

    // =============================================================
    // 1. Reset e busca de instruções
    // =============================================================
    grp("RESET / FETCH");

    // Após o reset: pc = 0x80000000 e todos os registradores = 0
    begin_test("reset: pc=0x80000000 e regs=0");
    emit(NOP_W);
    run_prog;
    if (!reset_ok) begin
      fail_hdr;
      $display("    apos o INIT: pc=%h (esperado %h) / algum reg != 0", uut.core.pc, ROM_BASE);
    end
    end_test;

    // A 1a instrução (palavra 0) deve executar UMA vez.
    // Teste com LW "encadeado": x1=0x100 ; RAM[0x100]=0x200 ; RAM[0x200]=0x300
    //   lw x1,0(x1) executado 1x -> x1=0x200 ; executado 2x -> x1=0x300
    begin_test("1a instrucao executa exatamente 1 vez");
    ram_put(64,  32'h0000_0200);
    ram_put(128, 32'h0000_0300);
    setr(1, 32'h100);
    org(0);
    emit(LW(1,0,1));
    run_prog;
    chk_reg(1, 32'h0000_0200);
    end_test;

`ifndef NO_POWERON_TEST
    // Mesmo teste, mas reproduzindo o estado de power-on do FPGA (addr = PC_RESET
    // antes do reset). Se a CPU busca a 1a instrucao duas vezes, x1 vira 0x300.
    // (Desative com  iverilog -DNO_POWERON_TEST  se 'addr' deixar de ser um reg da cpu.)
    begin_test("power-on: 1a instrucao executa exatamente 1 vez");
    poweron = 1;
    ram_put(64,  32'h0000_0200);
    ram_put(128, 32'h0000_0300);
    setr(1, 32'h100);
    org(0);
    emit(LW(1,0,1));
    run_prog;
    chk_reg(1, 32'h0000_0200);
    end_test;
`endif

    // Idem para uma instrução do meio do programa
    begin_test("instrucao do meio executa exatamente 1 vez");
    ram_put(64,  32'h0000_0200);
    ram_put(128, 32'h0000_0300);
    setr(1, 32'h100);
    emit(LW(1,0,1));           // idx1
    run_prog;
    chk_reg(1, 32'h0000_0200);
    end_test;

    // Execução sequencial: 3 LUIs seguidos, cada um no seu registrador
    begin_test("execucao sequencial de LUIs");
    emit(LUI(3, 20'h00001));
    emit(LUI(4, 20'h00002));
    emit(LUI(5, 20'h00003));
    run_prog;
    chk_reg(3, 32'h0000_1000);
    chk_reg(4, 32'h0000_2000);
    chk_reg(5, 32'h0000_3000);
    end_test;
    grp_end;

    // =============================================================
    // 2. LUI / AUIPC
    // =============================================================
    grp("LUI");
    begin_test("LUI x3,0x12345");
    emit(LUI(3,20'h12345)); run_prog; chk_reg(3,32'h12345000); end_test;
    begin_test("LUI x3,0xABCDE");
    emit(LUI(3,20'hABCDE)); run_prog; chk_reg(3,32'hABCDE000); end_test;
    begin_test("LUI x3,0xFFFFF");
    emit(LUI(3,20'hFFFFF)); run_prog; chk_reg(3,32'hFFFFF000); end_test;
    begin_test("LUI x3,0x80000");
    emit(LUI(3,20'h80000)); run_prog; chk_reg(3,32'h80000000); end_test;
    begin_test("LUI x3,0x00001 (menor imm != 0)");
    emit(LUI(3,20'h00001)); run_prog; chk_reg(3,32'h00001000); end_test;
    begin_test("LUI x3,0 (escreve 0)");
    emit(LUI(3,20'h00000)); run_prog; chk_reg(3,32'h00000000); end_test;
    begin_test("LUI x31,0x7FFFF (ultimo registrador)");
    emit(LUI(31,20'h7FFFF)); run_prog; chk_reg(31,32'h7FFFF000); end_test;
    begin_test("LUI x0,0x12345 (x0 continua 0)");
    emit(LUI(0,20'h12345)); run_prog; end_test;
    grp_end;

    grp("AUIPC");
    // O AUIPC fica na palavra idx (pc = 0x80000000 + 4*idx)
    begin_test("AUIPC x3,0   @0x80000004");
    emit(AUIPC(3,20'h00000)); run_prog; chk_reg(3,32'h80000004); end_test;
    begin_test("AUIPC x3,1   @0x80000004");
    emit(AUIPC(3,20'h00001)); run_prog; chk_reg(3,32'h80001004); end_test;
    begin_test("AUIPC x3,0xFFFFF @0x80000004 (negativo)");
    emit(AUIPC(3,20'hFFFFF)); run_prog; chk_reg(3,32'h7FFFF004); end_test;
    begin_test("AUIPC x3,0x12345 @0x8000000C");
    emit(NOP_W); emit(NOP_W);
    emit(AUIPC(3,20'h12345)); run_prog; chk_reg(3,32'h9234500C); end_test;
    begin_test("AUIPC x3,0 @0x80000100 (palavra 64)");
    org(64);
    emit(AUIPC(3,20'h00000)); run_prog; chk_reg(3,32'h80000100); end_test;
    begin_test("AUIPC x0,1 (x0 continua 0)");
    emit(AUIPC(0,20'h00001)); run_prog; end_test;
    grp_end;

    grp("REGFILE (x1..x31 via LUI)");
    begin_test("LUI em todos os registradores x1..x31");
    for (i = 1; i < 32; i = i + 1) emit(LUI(i, i));
    run_prog;
    for (i = 1; i < 32; i = i + 1) chk_reg(i, i << 12);
    end_test;
    grp_end;

    // =============================================================
    // 3. LW / SW / LED
    // =============================================================
    grp("LW");
    t_ld("LW  0(0x100)",             LW(3,0,1),        32'h100, 32'h80F17F01);
    t_ld("LW  4(0x100)",             LW(3,4,1),        32'h100, 32'hA1B2C3D4);
    t_ld("LW -4(0x108)",             LW(3,-4,1),       32'h108, 32'hA1B2C3D4);
    t_ld("LW  0(0x000) (endereco 0)",LW(3,0,1),        32'h000, 32'h00C0FFEE);
    t_ld("LW  2044(0) (imm max)",    LW(3,12'h7FC,1),  32'h000, 32'h5A5AA5A5);
    t_ld("LW -2048(0x900) (imm min)",LW(3,12'h800,1),  32'h900, 32'h80F17F01);
    begin_test("LW x31,0(x1): rd=x31");
    ram_put(64, 32'h80F17F01); setr(1,32'h100);
    emit(LW(31,0,1)); run_prog; chk_reg(31, 32'h80F17F01); end_test;
    begin_test("LW x1,0(x1): rd=rs1");
    ram_put(64, 32'h80F17F01); setr(1,32'h100);
    emit(LW(1,0,1)); run_prog; chk_reg(1, 32'h80F17F01); end_test;
    begin_test("LW x0,0(x1): x0 continua 0");
    ram_put(64, 32'h80F17F01); setr(1,32'h100);
    emit(LW(0,0,1)); run_prog; end_test;
    begin_test("LW da ROM: 0x80000400");
    uut.rom_inst.data[256] = 32'h1357_2468;
    setr(1,32'h8000_0400);
    emit(LW(3,0,1)); run_prog; chk_reg(3,32'h13572468); end_test;
    begin_test("2 LWs seguidos (x3 e x4)");
    ram_put(64, 32'h80F17F01); ram_put(65, 32'hA1B2C3D4); setr(1,32'h100);
    emit(LW(3,0,1)); emit(LW(4,4,1)); run_prog;
    chk_reg(3,32'h80F17F01); chk_reg(4,32'hA1B2C3D4); end_test;
    grp_end;

    grp("SW");
    t_st("SW x2,0(x1)  base=0x100",     SW(2,0,1),         32'h100, 32'h11223344, 64,  32'h11223344);
    t_st("SW x2,4(x1)  base=0x100",     SW(2,4,1),         32'h100, 32'h55667788, 65,  32'h55667788);
    t_st("SW x2,-4(x1) base=0x108",     SW(2,-4,1),        32'h108, 32'h55667788, 65,  32'h55667788);
    t_st("SW x2,0(x1)  base=0 (end 0)", SW(2,0,1),         32'h000, 32'hCAFEBABE, 0,   32'hCAFEBABE);
    t_st("SW x2,2044(x1) base=0",       SW(2,12'h7FC,1),   32'h000, 32'h0BADCAFE, 511, 32'h0BADCAFE);
    t_st("SW x2,-2048(x1) base=0x900",  SW(2,12'h800,1),   32'h900, 32'h99887766, 64,  32'h99887766);
    t_st("SW x0,0(x1)  grava zero",     SW(0,0,1),         32'h100, 32'h11223344, 64,  32'h00000000);
    t_st("SW x1,0(x1)  rs2=rs1",        SW(1,0,1),         32'h100, 32'h11223344, 64,  32'h00000100);
    begin_test("2 SWs seguidos");
    ram_put(64, 32'hAABBCCDD);
    setr(1,32'h100); setr(2,32'h01020304); setr(4,32'h05060708);
    emit(SW(2,0,1)); emit(SW(4,4,1)); run_prog;
    chk_ram(64,32'h01020304); chk_ram(65,32'h05060708); end_test;
    begin_test("SW depois LW (RAM ida e volta)");
    setr(1,32'h100); setr(2,32'hDEC0DED1);
    emit(SW(2,8,1)); emit(LW(3,8,1)); run_prog;
    chk_ram(66,32'hDEC0DED1); chk_reg(3,32'hDEC0DED1); end_test;
    grp_end;

    grp("LED (0x2000)");
    begin_test("SW 0x2A em 0x2000 -> leds (ativo em 0)");
    setr(1,32'h2000); setr(2,32'h2A);
    emit(SW(2,0,1)); run_prog;
    if (leds !== ~6'h2A) begin
      fail_hdr; $display("    leds: esperado=%b obtido=%b", ~6'h2A, leds);
    end
    end_test;
    begin_test("SW 0x15 depois LW de 0x2000 (6 bits baixos)");
    setr(1,32'h2000); setr(2,32'h15);
    emit(SW(2,0,1)); emit(LW(3,0,1)); run_prog;
    if (leds !== ~6'h15) begin
      fail_hdr; $display("    leds: esperado=%b obtido=%b", ~6'h15, leds);
    end
    chk_reg_mask(3, 32'h15, 32'h3F);
    end_test;
    grp_end;

    // =============================================================
    // 4. OP-IMM
    // =============================================================
    grp("ADDI");
    t_ri("ADDI 10+5",                ADDI(3,1,5),            32'd10,        32'd15);
    t_ri("ADDI 0+(-1)",              ADDI(3,1,-1),           32'd0,         32'hFFFFFFFF);
    t_ri("ADDI 0x7FFFFFFF+1 (overflow)", ADDI(3,1,1),        32'h7FFFFFFF,  32'h80000000);
    t_ri("ADDI 1+2047 (imm max)",    ADDI(3,1,12'h7FF),      32'd1,         32'h00000800);
    t_ri("ADDI 0+(-2048) (imm min)", ADDI(3,1,12'h800),      32'd0,         32'hFFFFF800);
    t_ri("ADDI 100+(-100)=0",        ADDI(3,1,-100),         32'd100,       32'd0);
    t_ri("ADDI 0xFFFFFFFF+1 (wrap)", ADDI(3,1,1),            32'hFFFFFFFF,  32'd0);
    t_ri("ADDI x3,x0,-1 (rs1=x0)",   ADDI(3,0,-1),           SENT,         32'hFFFFFFFF);
    t_ri("ADDI x3,x0,0x123 (li)",    ADDI(3,0,12'h123),      SENT,         32'h00000123);
    t_ri_rd("ADDI x1,x1,5 (rd=rs1)", ADDI(1,1,5), 1,         32'd10,        32'd15);
    t_ri_rd("ADDI x0,x1,5 (rd=x0)",  ADDI(0,1,5), 0,         32'd10,        32'd0);
    t_ri_rd("ADDI x31,x1,7 (rd=x31)",ADDI(31,1,7), 31,       32'd1,         32'd8);
    begin_test("ADDI encadeado: x3=1, x3=x3+2, x3=x3+4");
    emit(ADDI(3,0,1)); emit(ADDI(3,3,2)); emit(ADDI(3,3,4)); run_prog;
    chk_reg(3,32'd7); end_test;
    grp_end;

    grp("SLTI");
    t_ri("SLTI  1<2",                SLTI(3,1,2),            32'd1,         32'd1);
    t_ri("SLTI  2<1",                SLTI(3,1,1),            32'd2,         32'd0);
    t_ri("SLTI -1<0",                SLTI(3,1,0),            32'hFFFFFFFF,  32'd1);
    t_ri("SLTI -2<-1",               SLTI(3,1,-1),           32'hFFFFFFFE,  32'd1);
    t_ri("SLTI  0<-1",               SLTI(3,1,-1),           32'd0,         32'd0);
    t_ri("SLTI -1<-1 (igual)",       SLTI(3,1,-1),           32'hFFFFFFFF,  32'd0);
    t_ri("SLTI 0x80000000<2047",     SLTI(3,1,12'h7FF),      32'h80000000,  32'd1);
    t_ri("SLTI 0x7FFFFFFF<-2048",    SLTI(3,1,12'h800),      32'h7FFFFFFF,  32'd0);
    grp_end;

    grp("SLTIU");
    t_ri("SLTIU 1<2",               SLTIU(3,1,2),            32'd1,         32'd1);
    t_ri("SLTIU 0<0xFFFFFFFF(imm -1)", SLTIU(3,1,-1),        32'd0,         32'd1);
    t_ri("SLTIU 0xFFFFFFFF<imm -1 (igual)", SLTIU(3,1,-1),   32'hFFFFFFFF,  32'd0);
    t_ri("SLTIU 5<0",               SLTIU(3,1,0),            32'd5,         32'd0);
    t_ri("SLTIU 0<1 (seqz)",        SLTIU(3,1,1),            32'd0,         32'd1);
    t_ri("SLTIU 1<1 (seqz)",        SLTIU(3,1,1),            32'd1,         32'd0);
    t_ri("SLTIU 0xFFFFFFFF<1",      SLTIU(3,1,1),            32'hFFFFFFFF,  32'd0);
    grp_end;

    grp("XORI");
    t_ri("XORI 0xFF00FF00^0xFF",     XORI(3,1,12'h0FF),      32'hFF00FF00,  32'hFF00FFFF);
    t_ri("XORI x^-1 (NOT)",          XORI(3,1,-1),           32'h12345678,  32'hEDCBA987);
    t_ri("XORI x^0 = x",             XORI(3,1,0),            32'h12345678,  32'h12345678);
    t_ri("XORI 0x555^0x7FF",         XORI(3,1,12'h7FF),      32'h00000555,  32'h000002AA);
    t_ri("XORI x^x(imm) = 0",        XORI(3,1,12'h055),      32'h00000055,  32'h00000000);
    grp_end;

    grp("ORI");
    t_ri("ORI 0xFF00FF00|0x0F0",     ORI(3,1,12'h0F0),       32'hFF00FF00,  32'hFF00FFF0);
    t_ri("ORI x|-1",                 ORI(3,1,-1),            32'h12345678,  32'hFFFFFFFF);
    t_ri("ORI 1|-2048 (sign ext)",   ORI(3,1,12'h800),       32'h00000001,  32'hFFFFF801);
    t_ri("ORI x|0 = x",              ORI(3,1,0),             32'hCAFEBABE,  32'hCAFEBABE);
    grp_end;

    grp("ANDI");
    t_ri("ANDI 0x12345678&0xFF",     ANDI(3,1,12'h0FF),      32'h12345678,  32'h00000078);
    t_ri("ANDI x&-1 = x",            ANDI(3,1,-1),           32'h12345678,  32'h12345678);
    t_ri("ANDI 0xFFFFFFFF&-2048",    ANDI(3,1,12'h800),      32'hFFFFFFFF,  32'hFFFFF800);
    t_ri("ANDI 0x12345678&-2048",    ANDI(3,1,12'h800),      32'h12345678,  32'h12345000);
    t_ri("ANDI x&0 = 0",             ANDI(3,1,0),            32'hFFFFFFFF,  32'h00000000);
    grp_end;

    grp("SLLI");
    t_ri("SLLI 1<<0",               SLLI(3,1,0),             32'h00000001,  32'h00000001);
    t_ri("SLLI 1<<31",              SLLI(3,1,31),            32'h00000001,  32'h80000000);
    t_ri("SLLI 0xABCD<<5",          SLLI(3,1,5),             32'h0000ABCD,  32'h001579A0);
    t_ri("SLLI 0xFFFFFFFF<<16",     SLLI(3,1,16),            32'hFFFFFFFF,  32'hFFFF0000);
    t_ri("SLLI 0xF0000001<<4",      SLLI(3,1,4),             32'hF0000001,  32'h00000010);
    t_ri_rd("SLLI x1,x1,4 (rd=rs1)",SLLI(1,1,4), 1,          32'h00000003,  32'h00000030);
    grp_end;

    grp("SRLI");
    t_ri("SRLI 0x80000000>>31",     SRLI(3,1,31),            32'h80000000,  32'h00000001);
    t_ri("SRLI 0xFFFFFFFF>>4",      SRLI(3,1,4),             32'hFFFFFFFF,  32'h0FFFFFFF);
    t_ri("SRLI x>>0 = x",           SRLI(3,1,0),             32'h80000000,  32'h80000000);
    t_ri("SRLI 0x12345678>>8",      SRLI(3,1,8),             32'h12345678,  32'h00123456);
    t_ri("SRLI 0xFFFFFFFF>>31",     SRLI(3,1,31),            32'hFFFFFFFF,  32'h00000001);
    grp_end;

    grp("SRAI");
    t_ri("SRAI 0x80000000>>>31",    SRAI(3,1,31),            32'h80000000,  32'hFFFFFFFF);
    t_ri("SRAI 0x80000000>>>1",     SRAI(3,1,1),             32'h80000000,  32'hC0000000);
    t_ri("SRAI 0x7FFFFFFF>>>4",     SRAI(3,1,4),             32'h7FFFFFFF,  32'h07FFFFFF);
    t_ri("SRAI 0xF0000000>>>4",     SRAI(3,1,4),             32'hF0000000,  32'hFF000000);
    t_ri("SRAI 0x12345678>>>8",     SRAI(3,1,8),             32'h12345678,  32'h00123456);
    t_ri("SRAI 0xFEDCBA98>>>8",     SRAI(3,1,8),             32'hFEDCBA98,  32'hFFFEDCBA);
    t_ri("SRAI x>>>0 = x",          SRAI(3,1,0),             32'h80000001,  32'h80000001);
    grp_end;

    // =============================================================
    // 5. OP (registrador-registrador)
    // =============================================================
    grp("ADD");
    t_rr("ADD 10+20",               ADD(3,1,2),   32'd10,        32'd20,        32'd30);
    t_rr("ADD 0xFFFFFFFF+1 (wrap)", ADD(3,1,2),   32'hFFFFFFFF,  32'd1,         32'd0);
    t_rr("ADD 0x7FFFFFFF+1",        ADD(3,1,2),   32'h7FFFFFFF,  32'd1,         32'h80000000);
    t_rr("ADD 0x12345678+0x0FEDCBA9",ADD(3,1,2),  32'h12345678,  32'h0FEDCBA9,  32'h22222221);
    t_rr("ADD 0+0 (escreve 0)",     ADD(3,1,2),   32'd0,         32'd0,         32'd0);
    t_rr_rd("ADD x1,x1,x2 (rd=rs1)",ADD(1,1,2), 1, 32'd7,        32'd8,         32'd15);
    t_rr_rd("ADD x2,x1,x2 (rd=rs2)",ADD(2,1,2), 2, 32'd7,        32'd8,         32'd15);
    t_rr_rd("ADD x3,x1,x1 (rs1=rs2)",ADD(3,1,1),3, 32'd21,       32'd0,         32'd42);
    t_rr_rd("ADD x0,x1,x2 (rd=x0)", ADD(0,1,2), 0, 32'd7,        32'd8,         32'd0);
    t_rr_rd("ADD x3,x0,x1 (rs1=x0)",ADD(3,0,1), 3, 32'd7,        32'd8,         32'd7);
    t_rr_rd("ADD x31,x1,x2 (rd=x31)",ADD(31,1,2),31,32'd1,       32'd2,         32'd3);
    grp_end;

    grp("SUB");
    t_rr("SUB 30-10",               SUB(3,1,2),   32'd30,        32'd10,        32'd20);
    t_rr("SUB 0-1",                 SUB(3,1,2),   32'd0,         32'd1,         32'hFFFFFFFF);
    t_rr("SUB 0x80000000-1",        SUB(3,1,2),   32'h80000000,  32'd1,         32'h7FFFFFFF);
    t_rr("SUB 5-5 (escreve 0)",     SUB(3,1,2),   32'd5,         32'd5,         32'd0);
    t_rr("SUB 10-20",               SUB(3,1,2),   32'd10,        32'd20,        32'hFFFFFFF6);
    t_rr_rd("SUB x3,x0,x1 (neg)",   SUB(3,0,1), 3, 32'd7,        32'd0,         32'hFFFFFFF9);
    t_rr_rd("SUB x1,x1,x2 (rd=rs1)",SUB(1,1,2), 1, 32'd9,        32'd4,         32'd5);
    grp_end;

    grp("SLL");
    t_rr("SLL 1<<0",                SLL(3,1,2),   32'd1,         32'd0,         32'd1);
    t_rr("SLL 1<<31",               SLL(3,1,2),   32'd1,         32'd31,        32'h80000000);
    t_rr("SLL 1<<4",                SLL(3,1,2),   32'd1,         32'd4,         32'h00000010);
    t_rr("SLL 1<<32 (usa so 5 bits => <<0)", SLL(3,1,2), 32'd1,  32'd32,        32'd1);
    t_rr("SLL 0xABCD<<0xFFFFFFE5 (=<<5)", SLL(3,1,2), 32'h0000ABCD, 32'hFFFFFFE5, 32'h001579A0);
    t_rr("SLL 0xF0000001<<4",       SLL(3,1,2),   32'hF0000001,  32'd4,         32'h00000010);
    grp_end;

    grp("SLT");
    t_rr("SLT  1<2",                SLT(3,1,2),   32'd1,         32'd2,         32'd1);
    t_rr("SLT  2<1",                SLT(3,1,2),   32'd2,         32'd1,         32'd0);
    t_rr("SLT -1<1",                SLT(3,1,2),   32'hFFFFFFFF,  32'd1,         32'd1);
    t_rr("SLT  1<-1",               SLT(3,1,2),   32'd1,         32'hFFFFFFFF,  32'd0);
    t_rr("SLT  5<5",                SLT(3,1,2),   32'd5,         32'd5,         32'd0);
    t_rr("SLT 0x80000000<0x7FFFFFFF",SLT(3,1,2),  32'h80000000,  32'h7FFFFFFF,  32'd1);
    t_rr("SLT 0x7FFFFFFF<0x80000000",SLT(3,1,2),  32'h7FFFFFFF,  32'h80000000,  32'd0);
    grp_end;

    grp("SLTU");
    t_rr("SLTU 1<2",                SLTU(3,1,2),  32'd1,         32'd2,         32'd1);
    t_rr("SLTU 0xFFFFFFFF<1",       SLTU(3,1,2),  32'hFFFFFFFF,  32'd1,         32'd0);
    t_rr("SLTU 1<0xFFFFFFFF",       SLTU(3,1,2),  32'd1,         32'hFFFFFFFF,  32'd1);
    t_rr("SLTU 0x80000000<0x7FFFFFFF",SLTU(3,1,2),32'h80000000,  32'h7FFFFFFF,  32'd0);
    t_rr("SLTU 5<5",                SLTU(3,1,2),  32'd5,         32'd5,         32'd0);
    t_rr_rd("SLTU x3,x0,x1 (snez)", SLTU(3,0,1),3, 32'd9,        32'd0,         32'd1);
    grp_end;

    grp("XOR");
    t_rr("XOR 0xFF00FF00^0x0F0F0F0F",XOR(3,1,2), 32'hFF00FF00,  32'h0F0F0F0F,  32'hF00FF00F);
    t_rr("XOR x^x = 0",             XOR(3,1,2),  32'h12345678,  32'h12345678,  32'd0);
    t_rr("XOR x^0 = x",             XOR(3,1,2),  32'h12345678,  32'd0,         32'h12345678);
    t_rr("XOR 0xAAAAAAAA^0x55555555",XOR(3,1,2), 32'hAAAAAAAA,  32'h55555555,  32'hFFFFFFFF);
    grp_end;

    grp("SRL");
    t_rr("SRL 0x80000000>>31",      SRL(3,1,2),   32'h80000000,  32'd31,        32'd1);
    t_rr("SRL 0x80000000>>1",       SRL(3,1,2),   32'h80000000,  32'd1,         32'h40000000);
    t_rr("SRL 0xFFFFFFFF>>4",       SRL(3,1,2),   32'hFFFFFFFF,  32'd4,         32'h0FFFFFFF);
    t_rr("SRL x>>0 = x",            SRL(3,1,2),   32'h80000000,  32'd0,         32'h80000000);
    t_rr("SRL 0xF0000000>>0xFFFFFFE4 (=>>4)",SRL(3,1,2),32'hF0000000,32'hFFFFFFE4,32'h0F000000);
    grp_end;

    grp("SRA");
    t_rr("SRA 0x80000000>>>31",     SRA(3,1,2),   32'h80000000,  32'd31,        32'hFFFFFFFF);
    t_rr("SRA 0x80000000>>>1",      SRA(3,1,2),   32'h80000000,  32'd1,         32'hC0000000);
    t_rr("SRA 0x7FFFFFFF>>>4",      SRA(3,1,2),   32'h7FFFFFFF,  32'd4,         32'h07FFFFFF);
    t_rr("SRA 0xFFFFFFF0>>>4",      SRA(3,1,2),   32'hFFFFFFF0,  32'd4,         32'hFFFFFFFF);
    t_rr("SRA 0xF0000000>>>0xFFFFFFE4 (=>>>4)",SRA(3,1,2),32'hF0000000,32'hFFFFFFE4,32'hFF000000);
    grp_end;

    grp("OR");
    t_rr("OR 0xFF00FF00|0x0F0F0F0F",OR(3,1,2),   32'hFF00FF00,  32'h0F0F0F0F,  32'hFF0FFF0F);
    t_rr("OR 0|0 (escreve 0)",      OR(3,1,2),   32'd0,         32'd0,         32'd0);
    t_rr("OR x|0 = x",              OR(3,1,2),   32'h12345678,  32'd0,         32'h12345678);
    grp_end;

    grp("AND");
    t_rr("AND 0xFF00FF00&0x0F0F0F0F",AND(3,1,2), 32'hFF00FF00,  32'h0F0F0F0F,  32'h0F000F00);
    t_rr("AND x&0 = 0",             AND(3,1,2),  32'h12345678,  32'd0,         32'd0);
    t_rr("AND 0xFFFFFFFF&x = x",    AND(3,1,2),  32'hFFFFFFFF,  32'h12345678,  32'h12345678);
    grp_end;

    // =============================================================
    // 6. Branches   ([1]=Bxx  [2]=marcador  [3]=destino, offset +8)
    // =============================================================
    grp("BEQ");
    t_br("BEQ 5==5  tomado",            BEQ(1,2,8),  32'd5,        32'd5,        1);
    t_br("BEQ 5==6  nao tomado",        BEQ(1,2,8),  32'd5,        32'd6,        0);
    t_br("BEQ 0==0  tomado",            BEQ(1,2,8),  32'd0,        32'd0,        1);
    t_br("BEQ -1==-1 tomado",           BEQ(1,2,8),  32'hFFFFFFFF, 32'hFFFFFFFF, 1);
    t_br("BEQ 0x80000000==0x7FFFFFFF nao", BEQ(1,2,8), 32'h80000000,32'h7FFFFFFF,0);
    begin_test("BEQ x0,x0,+8 tomado (le x0)");
    emit(BEQ(0,0,8)); emit(LUI(3,20'h1)); emit(LUI(4,20'h2)); run_prog;
    chk_reg(4,32'h2000); chk_reg(3,SENT); end_test;
    begin_test("BEQ longo: +2048 (bit imm[11])");
    emit(BEQ(0,0,2048));       // idx1 -> idx513
    emit(LUI(3,20'h1));        // idx2 (pulado)
    org(513); emit(LUI(4,20'h2));
    run_prog;
    chk_reg(4,32'h2000); chk_reg(3,SENT); end_test;
    begin_test("BEQ +400 e -400 (ida e volta)");
    emit(BEQ(0,0,400));        // idx1  -> idx101
    emit(LUI(3,20'h1));        // idx2  : destino do salto para tras
    emit(BEQ(0,0,400));        // idx3  -> idx103
    emit(LUI(6,20'h6));        // idx4  : veneno (deve ser pulado)
    org(101); emit(LUI(4,20'h2));    // idx101
    emit(BEQ(0,0,-400));       // idx102 -> idx2
    emit(LUI(5,20'h5));        // idx103 : fim
    finish_at(103);
    run_prog;
    chk_reg(3,32'h1000); chk_reg(4,32'h2000); chk_reg(5,32'h5000); chk_reg(6,SENT); end_test;
    grp_end;

    grp("BNE");
    t_br("BNE 5!=6  tomado",            BNE(1,2,8),  32'd5,        32'd6,        1);
    t_br("BNE 5!=5  nao tomado",        BNE(1,2,8),  32'd5,        32'd5,        0);
    t_br("BNE 0!=1  tomado",            BNE(1,2,8),  32'd0,        32'd1,        1);
    t_br("BNE -1!=0 tomado",            BNE(1,2,8),  32'hFFFFFFFF, 32'd0,        1);
    begin_test("BNE laco para tras (conta 3 voltas)");
    setr(1,32'd3); setr(2,32'd0);
    emit(ADDI(1,1,-1));        // idx1 : x1--
    emit(ADDI(2,2,1));         // idx2 : x2++
    emit(BNE(1,0,-8));         // idx3 : volta p/ idx1 enquanto x1 != 0
    emit(LUI(4,20'h2));        // idx4
    run_prog;
    chk_reg(1,32'd0); chk_reg(2,32'd3); chk_reg(4,32'h2000); end_test;
    grp_end;

    grp("BLT");
    t_br("BLT 1<2    tomado",           BLT(1,2,8),  32'd1,        32'd2,        1);
    t_br("BLT 2<1    nao",              BLT(1,2,8),  32'd2,        32'd1,        0);
    t_br("BLT -1<1   tomado",           BLT(1,2,8),  32'hFFFFFFFF, 32'd1,        1);
    t_br("BLT 1<-1   nao",              BLT(1,2,8),  32'd1,        32'hFFFFFFFF, 0);
    t_br("BLT 5<5    nao",              BLT(1,2,8),  32'd5,        32'd5,        0);
    t_br("BLT 0x80000000<0x7FFFFFFF tomado", BLT(1,2,8), 32'h80000000,32'h7FFFFFFF,1);
    t_br("BLT -2<-1  tomado",           BLT(1,2,8),  32'hFFFFFFFE, 32'hFFFFFFFF, 1);
    grp_end;

    grp("BGE");
    t_br("BGE 2>=1   tomado",           BGE(1,2,8),  32'd2,        32'd1,        1);
    t_br("BGE 1>=2   nao",              BGE(1,2,8),  32'd1,        32'd2,        0);
    t_br("BGE 5>=5   tomado",           BGE(1,2,8),  32'd5,        32'd5,        1);
    t_br("BGE 1>=-1  tomado",           BGE(1,2,8),  32'd1,        32'hFFFFFFFF, 1);
    t_br("BGE -1>=1  nao",              BGE(1,2,8),  32'hFFFFFFFF, 32'd1,        0);
    t_br("BGE 0x7FFFFFFF>=0x80000000 tomado", BGE(1,2,8), 32'h7FFFFFFF,32'h80000000,1);
    grp_end;

    grp("BLTU");
    t_br("BLTU 1<2   tomado",           BLTU(1,2,8), 32'd1,        32'd2,        1);
    t_br("BLTU 2<1   nao",              BLTU(1,2,8), 32'd2,        32'd1,        0);
    t_br("BLTU 1<0xFFFFFFFF tomado",    BLTU(1,2,8), 32'd1,        32'hFFFFFFFF, 1);
    t_br("BLTU 0xFFFFFFFF<1 nao",       BLTU(1,2,8), 32'hFFFFFFFF, 32'd1,        0);
    t_br("BLTU 5<5   nao",              BLTU(1,2,8), 32'd5,        32'd5,        0);
    t_br("BLTU 0x7FFFFFFF<0x80000000 tomado", BLTU(1,2,8), 32'h7FFFFFFF,32'h80000000,1);
    grp_end;

    grp("BGEU");
    t_br("BGEU 2>=1  tomado",           BGEU(1,2,8), 32'd2,        32'd1,        1);
    t_br("BGEU 1>=2  nao",              BGEU(1,2,8), 32'd1,        32'd2,        0);
    t_br("BGEU 5>=5  tomado",           BGEU(1,2,8), 32'd5,        32'd5,        1);
    t_br("BGEU 0xFFFFFFFF>=1 tomado",   BGEU(1,2,8), 32'hFFFFFFFF, 32'd1,        1);
    t_br("BGEU 1>=0xFFFFFFFF nao",      BGEU(1,2,8), 32'd1,        32'hFFFFFFFF, 0);
    t_br("BGEU 0x80000000>=0x7FFFFFFF tomado", BGEU(1,2,8), 32'h80000000,32'h7FFFFFFF,1);
    grp_end;

    // =============================================================
    // 7. JAL / JALR
    // =============================================================
    grp("JAL");
    begin_test("JAL x5,+8 (link e salto)");
    emit(JAL(5,8));            // idx1 @0x80000004 -> idx3 ; x5 = 0x80000008
    emit(LUI(3,20'h1));        // idx2 pulado
    emit(LUI(4,20'h2));        // idx3
    run_prog;
    chk_reg(5,32'h80000008); chk_reg(4,32'h2000); chk_reg(3,SENT); end_test;
    begin_test("JAL x0,+8 (j: sem link)");
    emit(JAL(0,8)); emit(LUI(3,20'h1)); emit(LUI(4,20'h2)); run_prog;
    chk_reg(4,32'h2000); chk_reg(3,SENT); end_test;
    begin_test("JAL para tras (-8) com link");
    emit(JAL(0,12));           // idx1 -> idx4
    emit(LUI(3,20'h1));        // idx2 : destino do salto para tras
    emit(JAL(0,12));           // idx3 -> idx6
    emit(JAL(5,-8));           // idx4 @0x80000010 -> idx2 ; x5 = 0x80000014
    emit(LUI(6,20'h6));        // idx5 : veneno (pulado)
    emit(LUI(4,20'h2));        // idx6 : fim
    run_prog;
    chk_reg(3,32'h1000); chk_reg(4,32'h2000); chk_reg(5,32'h80000014); chk_reg(6,SENT); end_test;
    begin_test("JAL +2048 (bit imm[11])");
    emit(JAL(0,2048));         // idx1 -> idx513
    emit(LUI(3,20'h1));
    org(513); emit(LUI(4,20'h2));
    run_prog;
    chk_reg(4,32'h2000); chk_reg(3,SENT); end_test;
    begin_test("JAL +4096 / -4096 (imm[19:12])");
    emit(JAL(0,4096));         // idx1    -> idx1025
    emit(LUI(3,20'h1));        // idx2    : destino do salto para tras
    emit(JAL(0,8));            // idx3    -> idx5
    emit(LUI(6,20'h6));        // idx4    : veneno
    emit(LUI(5,20'h5));        // idx5    : fim
    org(1025); emit(LUI(4,20'h2));   // idx1025
    emit(JAL(0,-4096));        // idx1026 -> idx2
    finish_at(5);
    run_prog;
    chk_reg(3,32'h1000); chk_reg(4,32'h2000); chk_reg(5,32'h5000); chk_reg(6,SENT); end_test;
    begin_test("JAL x31,+8 (link em x31)");
    emit(JAL(31,8)); emit(LUI(3,20'h1)); emit(LUI(4,20'h2)); run_prog;
    chk_reg(31,32'h80000008); chk_reg(4,32'h2000); chk_reg(3,SENT); end_test;
    grp_end;

    grp("JALR");
    begin_test("JALR x5,0(x1)  x1=0x8000000C");
    setr(1,32'h8000000C);
    emit(JALR(5,0,1));         // idx1 @0x80000004 -> idx3 ; x5 = 0x80000008
    emit(LUI(3,20'h1));        // idx2 pulado
    emit(LUI(4,20'h2));        // idx3
    run_prog;
    chk_reg(5,32'h80000008); chk_reg(4,32'h2000); chk_reg(3,SENT); end_test;
    begin_test("JALR x5,8(x1)  x1=0x80000004");
    setr(1,32'h80000004);
    emit(JALR(5,8,1)); emit(LUI(3,20'h1)); emit(LUI(4,20'h2)); run_prog;
    chk_reg(5,32'h80000008); chk_reg(4,32'h2000); chk_reg(3,SENT); end_test;
    begin_test("JALR x5,-4(x1) x1=0x80000010");
    setr(1,32'h80000010);
    emit(JALR(5,-4,1)); emit(LUI(3,20'h1)); emit(LUI(4,20'h2)); run_prog;
    chk_reg(5,32'h80000008); chk_reg(4,32'h2000); chk_reg(3,SENT); end_test;
    begin_test("JALR zera o bit 0 do alvo (x1=0x8000000C,imm=1)");
    setr(1,32'h8000000C);
    emit(JALR(5,1,1));         // idx1: alvo = 0x8000000D & ~1 = 0x8000000C (idx3)
    emit(LUI(3,20'h1));        // idx2 pulado
    emit(JAL(6,4));            // idx3: x6 = pc+4 => revela o pc real (0x80000010 se o bit 0 foi limpo)
    emit(LUI(4,20'h2));        // idx4
    run_prog;
    chk_reg(5,32'h80000008); chk_reg(6,32'h80000010); chk_reg(4,32'h2000); chk_reg(3,SENT); end_test;
    begin_test("JALR x1,0(x1) (rd=rs1: usa x1 antigo no alvo)");
    setr(1,32'h8000000C);
    emit(JALR(1,0,1)); emit(LUI(3,20'h1)); emit(LUI(4,20'h2)); run_prog;
    chk_reg(1,32'h80000008); chk_reg(4,32'h2000); chk_reg(3,SENT); end_test;
    begin_test("JALR x0,0(x1) (ret: sem link)");
    setr(1,32'h8000000C);
    emit(JALR(0,0,1)); emit(LUI(3,20'h1)); emit(LUI(4,20'h2)); run_prog;
    chk_reg(4,32'h2000); chk_reg(3,SENT); end_test;
    begin_test("chamada e retorno: JAL x5 + JALR x0,0(x5)");
    emit(JAL(5,12));           // idx1 -> idx4 ; x5 = 0x80000008 (idx2)
    emit(LUI(3,20'h1));        // idx2 : executa apos o retorno
    emit(JAL(0,12));           // idx3 -> idx6
    emit(LUI(4,20'h2));        // idx4 : "funcao"
    emit(JALR(0,0,5));         // idx5 : retorna para idx2
    emit(LUI(6,20'h6));        // idx6 : fim
    run_prog;
    chk_reg(3,32'h1000); chk_reg(4,32'h2000); chk_reg(5,32'h80000008); chk_reg(6,32'h6000); end_test;
    grp_end;

    // =============================================================
    // 8. Loads de byte / meia-palavra
    //    RAM[0x100] = 0x80F17F01  (bytes +0=01 +1=7F +2=F1 +3=80)
    // =============================================================
    grp("LB");
    t_ld("LB  0(0x100) = 0x01",          LB(3,0,1),   32'h100, 32'h00000001);
    t_ld("LB  1(0x100) = 0x7F",          LB(3,1,1),   32'h100, 32'h0000007F);
    t_ld("LB  2(0x100) = 0xF1 (sinal)",  LB(3,2,1),   32'h100, 32'hFFFFFFF1);
    t_ld("LB  0(0x103) = 0x80 (sinal)",  LB(3,0,1),   32'h103, 32'hFFFFFF80);
    t_ld("LB -2(0x104) -> 0x102",        LB(3,-2,1),  32'h104, 32'hFFFFFFF1);
    t_ld("LB  0(0x101) = 0x7F",          LB(3,0,1),   32'h101, 32'h0000007F);
    t_ld("LB  0(0x104) = 0xD4 (lane 0 neg)", LB(3,0,1),32'h104, 32'hFFFFFFD4);
    t_ld("LB  0(0x105) = 0xC3 (lane 1 neg)", LB(3,0,1),32'h105, 32'hFFFFFFC3);
    t_ld("LB  0(0x106) = 0xB2 (lane 2 neg)", LB(3,0,1),32'h106, 32'hFFFFFFB2);
    t_ld("LB  0(0x107) = 0xA1 (lane 3 neg)", LB(3,0,1),32'h107, 32'hFFFFFFA1);
    grp_end;

    grp("LBU");
    t_ld("LBU 0(0x100) = 0x01",          LBU(3,0,1),  32'h100, 32'h00000001);
    t_ld("LBU 1(0x100) = 0x7F",          LBU(3,1,1),  32'h100, 32'h0000007F);
    t_ld("LBU 2(0x100) = 0xF1 (sem sinal)",LBU(3,2,1),32'h100, 32'h000000F1);
    t_ld("LBU 0(0x103) = 0x80 (sem sinal)",LBU(3,0,1),32'h103, 32'h00000080);
    t_ld("LBU -2(0x104) -> 0x102",       LBU(3,-2,1), 32'h104, 32'h000000F1);
    t_ld("LBU 0(0x104) = 0xD4",          LBU(3,0,1),  32'h104, 32'h000000D4);
    t_ld("LBU 0(0x105) = 0xC3",          LBU(3,0,1),  32'h105, 32'h000000C3);
    t_ld("LBU 0(0x106) = 0xB2",          LBU(3,0,1),  32'h106, 32'h000000B2);
    t_ld("LBU 0(0x107) = 0xA1",          LBU(3,0,1),  32'h107, 32'h000000A1);
    grp_end;

    grp("LH");
    t_ld("LH  0(0x100) = 0x7F01",        LH(3,0,1),   32'h100, 32'h00007F01);
    t_ld("LH  2(0x100) = 0x80F1 (sinal)",LH(3,2,1),   32'h100, 32'hFFFF80F1);
    t_ld("LH  0(0x102) = 0x80F1 (sinal)",LH(3,0,1),   32'h102, 32'hFFFF80F1);
    t_ld("LH -4(0x106) -> 0x102",        LH(3,-4,1),  32'h106, 32'hFFFF80F1);
    t_ld("LH  0(0x104) = 0xC3D4 (sinal)",LH(3,0,1),   32'h104, 32'hFFFFC3D4);
    t_ld("LH  0(0x106) = 0xA1B2 (sinal)",LH(3,0,1),   32'h106, 32'hFFFFA1B2);
    grp_end;

    grp("LHU");
    t_ld("LHU 0(0x100) = 0x7F01",        LHU(3,0,1),  32'h100, 32'h00007F01);
    t_ld("LHU 2(0x100) = 0x80F1 (s/ sinal)",LHU(3,2,1),32'h100,32'h000080F1);
    t_ld("LHU -4(0x106) -> 0x102",       LHU(3,-4,1), 32'h106, 32'h000080F1);
    t_ld("LHU 0(0x104) = 0xC3D4",        LHU(3,0,1),  32'h104, 32'h0000C3D4);
    t_ld("LHU 0(0x106) = 0xA1B2",        LHU(3,0,1),  32'h106, 32'h0000A1B2);
    grp_end;

    // =============================================================
    // 9. Stores de byte / meia-palavra  (RAM[0x100] inicial = AABBCCDD)
    // =============================================================
    grp("SB");
    t_st("SB +0 (0x123456EE -> so o byte baixo)", SB(2,0,1),  32'h100, 32'h123456EE, 64, 32'hAABBCCEE);
    t_st("SB +1",                       SB(2,1,1),  32'h100, 32'h123456EE, 64, 32'hAABBEEDD);
    t_st("SB +2",                       SB(2,2,1),  32'h100, 32'h123456EE, 64, 32'hAAEECCDD);
    t_st("SB +3 (base=0x103)",          SB(2,0,1),  32'h103, 32'h123456EE, 64, 32'hEEBBCCDD);
    t_st("SB -1(0x101) -> byte 0",      SB(2,-1,1), 32'h101, 32'h123456EE, 64, 32'hAABBCCEE);
    t_st("SB x0,0(0x101) -> byte 1 = 0",SB(0,0,1),  32'h101, 32'h123456EE, 64, 32'hAABB00DD);
    grp_end;

    grp("SH");
    t_st("SH +0 (0x1234BEEF -> so meia palavra baixa)", SH(2,0,1), 32'h100, 32'h1234BEEF, 64, 32'hAABBBEEF);
    t_st("SH +2",                       SH(2,2,1),  32'h100, 32'h1234BEEF, 64, 32'hBEEFCCDD);
    t_st("SH 0(0x102)",                 SH(2,0,1),  32'h102, 32'h1234BEEF, 64, 32'hBEEFCCDD);
    t_st("SH -4(0x106) -> 0x102",       SH(2,-4,1), 32'h106, 32'h1234BEEF, 64, 32'hBEEFCCDD);
    grp_end;

    // =============================================================
    // 10. FENCE / ECALL / EBREAK  (tratadas como NOP)
    // =============================================================
    grp("FENCE/ECALL/EBREAK");
    t_nop_like("FENCE  (nao muda estado, execucao segue)", FENCE(0));
    t_nop_like("ECALL  (tratada como NOP, execucao segue)", ECALL(0));
    t_nop_like("EBREAK (tratada como NOP, execucao segue)", EBREAK(0));
    grp_end;

// =============================================================
    // 11. Extensão M (MUL, MULH, MULHSU, MULHU, DIV, DIVU, REM, REMU)
    // =============================================================
    grp("TB: codificacoes RV32M");
    t_enc("mul x3,x1,x2",    MUL(3,1,2),    32'h022081b3);
    t_enc("mulh x3,x1,x2",   MULH(3,1,2),   32'h022091b3);
    t_enc("mulhsu x3,x1,x2", MULHSU(3,1,2), 32'h0220a1b3);
    t_enc("mulhu x3,x1,x2",  MULHU(3,1,2),  32'h0220b1b3);
    t_enc("div x3,x1,x2",    DIV(3,1,2),    32'h0220c1b3);
    t_enc("divu x3,x1,x2",   DIVU(3,1,2),   32'h0220d1b3);
    t_enc("rem x3,x1,x2",    REM(3,1,2),    32'h0220e1b3);
    t_enc("remu x3,x1,x2",   REMU(3,1,2),   32'h0220f1b3);
    grp_end;

    grp("MUL");
    t_rr("MUL 6 * 7 = 42",                  MUL(3,1,2), 32'd6,          32'd7,          32'd42);
    t_rr("MUL 0 * 12345 = 0",               MUL(3,1,2), 32'd0,          32'd12345,      32'd0);
    t_rr("MUL -5 * 7 = -35",                MUL(3,1,2), 32'hFFFFFFFB,   32'd7,          32'hFFFFFFDD);
    t_rr("MUL -5 * -7 = 35",                MUL(3,1,2), 32'hFFFFFFFB,   32'hFFFFFFF9,   32'd35);
    t_rr("MUL 0x10000 * 0x10000 (32b low)", MUL(3,1,2), 32'h00010000,   32'h00010000,   32'h00000000);
    t_rr("MUL 0x12345678 * 0x9ABCDEF0",     MUL(3,1,2), 32'h12345678,   32'h9ABCDEF0,   32'h242D2080);
    t_rr_rd("MUL x1,x1,x2 (rd=rs1)",        MUL(1,1,2), 1, 32'd9,       32'd8,          32'd72);
    t_rr_rd("MUL x0,x1,x2 (rd=x0)",         MUL(0,1,2), 0, 32'd9,       32'd8,          32'd0);
    grp_end;

    grp("MULH / MULHSU / MULHU");
    // MULH (signed x signed -> high 32 bits)
    t_rr("MULH 0x10000 * 0x10000 = 1",      MULH(3,1,2),   32'h00010000, 32'h00010000, 32'h00000001);
    t_rr("MULH -1 * -1 = 0",                MULH(3,1,2),   32'hFFFFFFFF, 32'hFFFFFFFF, 32'h00000000);
    t_rr("MULH -1 * 5 = -1",                MULH(3,1,2),   32'hFFFFFFFF, 32'd5,        32'hFFFFFFFF);
    t_rr("MULH 0x80000000 * 0x80000000",    MULH(3,1,2),   32'h80000000, 32'h80000000, 32'h40000000);
    t_rr("MULH 0x7FFFFFFF * 0x7FFFFFFF",    MULH(3,1,2),   32'h7FFFFFFF, 32'h7FFFFFFF, 32'h3FFFFFFF);
    // Ponto fixo Q16.16: 2.5 (0x00028000) * -1.5 (0xFFFE8000) = -3.75 -> high = 0xFFFFFFFC
    t_rr("MULH Q16.16 (2.5 * -1.5)",        MULH(3,1,2),   32'h00028000, 32'hFFFE8000, 32'hFFFFFFFC);

    // MULHSU (signed rs1 x unsigned rs2 -> high 32 bits)
    t_rr("MULHSU -1(s) * 2(u) = -1",        MULHSU(3,1,2), 32'hFFFFFFFF, 32'd2,        32'hFFFFFFFF);
    t_rr("MULHSU -1(s) * 0xFFFFFFFF(u)",    MULHSU(3,1,2), 32'hFFFFFFFF, 32'hFFFFFFFF, 32'hFFFFFFFF);
    t_rr("MULHSU 0x80000000(s)*0x80000000(u)",MULHSU(3,1,2),32'h80000000, 32'h80000000, 32'hC0000000);
    t_rr("MULHSU 2(s) * 0x80000000(u) = 1", MULHSU(3,1,2), 32'd2,        32'h80000000, 32'h00000001);

    // MULHU (unsigned x unsigned -> high 32 bits)
    t_rr("MULHU 0x80000000 * 2 = 1",        MULHU(3,1,2),  32'h80000000, 32'd2,        32'h00000001);
    t_rr("MULHU 0xFFFFFFFF * 0xFFFFFFFF",   MULHU(3,1,2),  32'hFFFFFFFF, 32'hFFFFFFFF, 32'hFFFFFFFE);
    t_rr("MULHU 0x12345678 * 0x9ABCDEF0",   MULHU(3,1,2),  32'h12345678, 32'h9ABCDEF0, 32'h0B00EA4E);
    grp_end;

    grp("DIV");
    t_rr("DIV  20 / 3 = 6",                 DIV(3,1,2), 32'd20,        32'd3,        32'd6);
    t_rr("DIV -20 / 3 = -6 (trunca p/ 0)",  DIV(3,1,2), 32'hFFFFFFEC,  32'd3,        32'hFFFFFFFA);
    t_rr("DIV  20 / -3 = -6",               DIV(3,1,2), 32'd20,        32'hFFFFFFFD, 32'hFFFFFFFA);
    t_rr("DIV -20 / -3 = 6",                DIV(3,1,2), 32'hFFFFFFEC,  32'hFFFFFFFD, 32'd6);
    t_rr("DIV  0 / -5 = 0",                 DIV(3,1,2), 32'd0,         32'hFFFFFFFB, 32'd0);
    // Casos especiais obrigatorios da spec RISC-V:
    t_rr("DIV  42 / 0 = -1 (div por zero)", DIV(3,1,2), 32'd42,        32'd0,        32'hFFFFFFFF);
    t_rr("DIV -42 / 0 = -1 (div por zero)", DIV(3,1,2), 32'hFFFFFFD6,  32'd0,        32'hFFFFFFFF);
    t_rr("DIV  0 / 0 = -1 (div por zero)",  DIV(3,1,2), 32'd0,         32'd0,        32'hFFFFFFFF);
    t_rr("DIV  INT_MIN / -1 = INT_MIN (ovf)",DIV(3,1,2),32'h80000000,  32'hFFFFFFFF, 32'h80000000);
    grp_end;

    grp("DIVU");
    t_rr("DIVU 20 / 3 = 6",                 DIVU(3,1,2), 32'd20,       32'd3,        32'd6);
    t_rr("DIVU 0x80000000 / 2 = 0x40000000",DIVU(3,1,2), 32'h80000000, 32'd2,        32'h40000000);
    t_rr("DIVU 0xFFFFFFFF / 2 = 0x7FFFFFFF",DIVU(3,1,2), 32'hFFFFFFFF, 32'd2,        32'h7FFFFFFF);
    t_rr("DIVU 0x80000000 / 0xFFFFFFFF = 0",DIVU(3,1,2), 32'h80000000, 32'hFFFFFFFF, 32'd0);
    // Caso especial obrigatorio da spec RISC-V:
    t_rr("DIVU 42 / 0 = 0xFFFFFFFF",        DIVU(3,1,2), 32'd42,       32'd0,        32'hFFFFFFFF);
    grp_end;

    grp("REM");
    t_rr("REM  20 % 3 = 2",                 REM(3,1,2), 32'd20,        32'd3,        32'd2);
    t_rr("REM -20 % 3 = -2 (sinal dividendo)",REM(3,1,2),32'hFFFFFFEC, 32'd3,        32'hFFFFFFFE);
    t_rr("REM  20 % -3 = 2 (sinal dividendo)",REM(3,1,2),32'd20,       32'hFFFFFFFD, 32'd2);
    t_rr("REM -20 % -3 = -2",               REM(3,1,2), 32'hFFFFFFEC,  32'hFFFFFFFD, 32'hFFFFFFFE);
    // Casos especiais obrigatorios da spec RISC-V:
    t_rr("REM  42 % 0 = 42 (div por zero)", REM(3,1,2), 32'd42,        32'd0,        32'd42);
    t_rr("REM -42 % 0 = -42 (div por zero)",REM(3,1,2), 32'hFFFFFFD6,  32'd0,        32'hFFFFFFD6);
    t_rr("REM  INT_MIN % -1 = 0 (ovf)",     REM(3,1,2), 32'h80000000,  32'hFFFFFFFF, 32'd0);
    grp_end;

    grp("REMU");
    t_rr("REMU 20 % 3 = 2",                 REMU(3,1,2), 32'd20,       32'd3,        32'd2);
    t_rr("REMU 0xFFFFFFFF % 10 = 5",        REMU(3,1,2), 32'hFFFFFFFF, 32'd10,       32'd5);
    t_rr("REMU 0x80000000 % 0xFFFFFFFF",    REMU(3,1,2), 32'h80000000, 32'hFFFFFFFF, 32'h80000000);
    // Caso especial obrigatorio da spec RISC-V:
    t_rr("REMU 42 % 0 = 42 (div por zero)", REMU(3,1,2), 32'd42,       32'd0,        32'd42);
    grp_end;

    // Sequência típica de fusão MULH + MUL (o compilador GCC gera isso
    // quando o código C faz DIV seguido de REM nos mesmos operandos)
    grp("RV32M: sequencia 64b e Q16.16");
    begin_test("MULH + MUL mesmo par (x3=high, x4=low)");
    setr(1, 32'h12345678);
    setr(2, 32'h9ABCDEF0);
    emit(MULH(3,1,2));
    emit(MUL(4,1,2));
    run_prog;
    chk_reg(3, 32'hF8CC93D6);
    chk_reg(4, 32'h242D2080);
    end_test;
    grp_end;

    // =============================================================
    // Execucao do programa REAL compilado de program.s
    // O arquivo build/program.hex deve estar no diretorio de execucao.
    // Use +steps=N para definir quantas instrucoes rastrear (padrao: 1000).
    // =============================================================
    $display("\n\n############################################################");
    $display("# EXECUCAO DO PROGRAMA REAL: build/program.hex");
    $display("############################################################");

    trace_steps = DEFAULT_TRACE_STEPS;
    if ($value$plusargs("steps=%d", trace_steps)) begin end
    if (trace_steps <= 0) trace_steps = DEFAULT_TRACE_STEPS;

    // Para a CPU antes de substituir a ROM usada pelos testes unitarios.
    rst = 1;
    repeat (2) @(negedge clk);

    // Evita que palavras antigas dos testes individuais sejam executadas
    // caso o arquivo hexadecimal seja menor que a ROM.
    for (i = 0; i < 2048; i = i + 1)
      uut.rom_inst.data[i] = NOP_W;

    // Carrega as palavras geradas a partir de program.s.
    $readmemh("build/program.hex", uut.rom_inst.data);

    // Reinicia a CPU e comeca a rastrear a partir do endereco-base da ROM.
    rst = 0;
    repeat (INIT_CYC) @(negedge clk);

    $display("Rastreando %0d instrucoes...", trace_steps);
    for (i = 0; i < trace_steps; i = i + 1)
      trace_instruction;

    $display("\n############################################################");
    $display("# FIM DO RASTREAMENTO");
    $display("# LEDs finais: %b", leds);
    $display("# Timer final: count=%0d  target=%0d", uut.tim_a.count, uut.tim_a.target);
    $display("############################################################");

    // =============================================================
    // Resultado final dos testes individuais
    // =============================================================
    $display("\n==================== RESULTADO FINAL ====================");
    $display("Testes: %0d/%0d passaram  |  grupos com falha: %0d", tot_pass, tot_total, groups_fail);
    if (tot_pass == tot_total) $display("TODOS OS TESTES PASSARAM!");
    else                       $display("%0d TESTE(S) FALHARAM.", tot_total - tot_pass);
    $finish;
  end

endmodule
