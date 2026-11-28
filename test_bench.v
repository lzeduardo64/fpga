`timescale 1ns/1ps

module test_cpu;

  reg clk;
  reg rst;
  wire [5:0] leds;

  integer errors;

  bus uut (
    .clk(clk),
    .rst(rst),
    .leds(leds)
  );

  // Clock de aproximadamente 27 MHz
  initial begin
    clk = 0;
    forever #18.518 clk = ~clk;
  end

  initial begin
    rst = 1;
    errors = 0;

    // Aguarda inicialização dos módulos
    #1;

    // ------------------------------------------------
    // Programa na ROM
    // ------------------------------------------------

    // lw x2, 4(x1)
    uut.rom_inst.data[0] = 32'h0040A103;

    // sw x2, 8(x3)
    uut.rom_inst.data[1] = 32'h0021A423;

    // lw x4, -4(x1)
    uut.rom_inst.data[2] = 32'hFFC0A203;

    // sw x4, -8(x3)
    uut.rom_inst.data[3] = 32'hFE41AC23;

    // lw x0, 0(x1)
    uut.rom_inst.data[4] = 32'h0000A003;

    // sw x0, 12(x3)
    uut.rom_inst.data[5] = 32'h0001A623;

    // lw x5, 0(x1)
    uut.rom_inst.data[6] = 32'h0000A283;

    // sw x5, 16(x3)
    uut.rom_inst.data[7] = 32'h0051A823;

    // sw x7, 0(x6)       -> escreve x7 nos LEDs (0x00002000)
    uut.rom_inst.data[8] = 32'h00732023;

    // lw x8, 0(x6)       -> lê estado dos LEDs para x8 (0x00002000)
    uut.rom_inst.data[9] = 32'h00032403;


    // ------------------------------------------------
    // Dados iniciais da RAM
    // ------------------------------------------------

    // Endereço 0x3C
    uut.ram_inst.data[15] = 32'h33333333;

    // Endereço 0x40
    uut.ram_inst.data[16] = 32'h44444444;

    // Endereço 0x44
    uut.ram_inst.data[17] = 32'h55555555;


    // ------------------------------------------------
    // Inicialização da CPU
    // ------------------------------------------------

    repeat (2) @(negedge clk);

    rst = 0;

    // A CPU executa INIT na próxima borda de subida
    @(negedge clk);

    // Registradores-base e dado para os LEDs
    uut.core.regs[1] = 32'h00000040;
    uut.core.regs[3] = 32'h00000080;
    uut.core.regs[6] = 32'h00002000; // Endereço mapeado dos LEDs
    uut.core.regs[7] = 32'h0000002A; // Valor de teste (6'b101010)


    // ------------------------------------------------
    // Aguarda execução do programa
    // ------------------------------------------------

    repeat (130) @(negedge clk);


    // ------------------------------------------------
    // Verificação dos LOADS
    // ------------------------------------------------

    $display("\n========== TESTE LOAD ==========");

    if (uut.core.regs[2] === 32'h55555555)
      $display("PASSOU: LW x2, 4(x1)");
    else begin
      $display("FALHOU: LW x2, 4(x1) | Obtido: %h",
               uut.core.regs[2]);
      errors = errors + 1;
    end

    if (uut.core.regs[4] === 32'h33333333)
      $display("PASSOU: LW x4, -4(x1)");
    else begin
      $display("FALHOU: LW x4, -4(x1) | Obtido: %h",
               uut.core.regs[4]);
      errors = errors + 1;
    end

    if (uut.core.regs[5] === 32'h44444444)
      $display("PASSOU: LW x5, 0(x1)");
    else begin
      $display("FALHOU: LW x5, 0(x1) | Obtido: %h",
               uut.core.regs[5]);
      errors = errors + 1;
    end

    if (uut.core.regs[0] === 32'h00000000)
      $display("PASSOU: x0 permaneceu zero");
    else begin
      $display("FALHOU: x0 foi modificado: %h",
               uut.core.regs[0]);
      errors = errors + 1;
    end


    // ------------------------------------------------
    // Verificação dos STORES
    // ------------------------------------------------

    $display("\n========== TESTE STORE ==========");

    // RAM[0x88]
    if (uut.ram_inst.data[34] === 32'h55555555)
      $display("PASSOU: SW x2, 8(x3)");
    else begin
      $display("FALHOU: SW x2, 8(x3) | Obtido: %h",
               uut.ram_inst.data[34]);
      errors = errors + 1;
    end

    // RAM[0x78]
    if (uut.ram_inst.data[30] === 32'h33333333)
      $display("PASSOU: SW x4, -8(x3)");
    else begin
      $display("FALHOU: SW x4, -8(x3) | Obtido: %h",
               uut.ram_inst.data[30]);
      errors = errors + 1;
    end

    // RAM[0x8C]
    if (uut.ram_inst.data[35] === 32'h00000000)
      $display("PASSOU: SW x0, 12(x3)");
    else begin
      $display("FALHOU: SW x0, 12(x3) | Obtido: %h",
               uut.ram_inst.data[35]);
      errors = errors + 1;
    end

    // RAM[0x90]
    if (uut.ram_inst.data[36] === 32'h44444444)
      $display("PASSOU: SW x5, 16(x3)");
    else begin
      $display("FALHOU: SW x5, 16(x3) | Obtido: %h",
               uut.ram_inst.data[36]);
      errors = errors + 1;
    end


// ------------------------------------------------
    // Verificação dos LEDs (Escrita active-low / Leitura lógica)
    // ------------------------------------------------

    $display("\n========== TESTE LEDS ==========");

    // Escrita de 6'h2A (6'b101010) -> saída física active-low fica ~6'h2A (6'b010101)
    if (leds === ~6'h2A)
      $display("PASSOU: Escrita SW x7, 0(x6) -> leds (active-low) = %b", leds);
    else begin
      $display("FALHOU: Escrita SW x7, 0(x6) | Esperado: %b | Obtido: %b",
               ~6'h2A, leds);
      errors = errors + 1;
    end

    // Leitura do valor lógico armazenado via LW x8, 0(x6)
    if (uut.core.regs[8][5:0] === 6'h2A)
      $display("PASSOU: Leitura LW x8, 0(x6) -> x8[5:0] = %b",
               uut.core.regs[8][5:0]);
    else begin
      $display("FALHOU: Leitura LW x8, 0(x6) | Esperado: 101010 | Obtido: %h",
               uut.core.regs[8]);
      errors = errors + 1;
    end


    // ------------------------------------------------
    // Resultado final
    // ------------------------------------------------

    $display("\n========== RESULTADO FINAL ==========");

    if (errors == 0)
      $display("TODOS OS TESTES PASSARAM!");
    else
      $display("%0d TESTE(S) FALHARAM.", errors);

    $finish;
  end

endmodule
