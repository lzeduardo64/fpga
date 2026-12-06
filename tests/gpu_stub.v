`timescale 1ns/1ps

// =====================================================================
//  gpu_stub.v  --  SUBSTITUTO do gpu.v, SÓ PARA SIMULAÇÃO (Icarus)
//
//  O gpu.v real usa primitivas da Gowin (PLL, serializadores TMDS...)
//  que o Icarus Verilog não conhece. Este módulo tem as mesmas portas
//  que o top.v usa, mas não faz nada: as saídas TMDS ficam paradas.
//  Na simulação, compile ESTE arquivo no lugar do gpu.v.
//  Na síntese (Gowin IDE), NÃO adicione este arquivo ao projeto.
//
//  Se o seu gpu.v tiver portas com larguras diferentes das abaixo,
//  ajuste aqui para ficarem iguais.
// =====================================================================
module gpu (
    input  wire        clk,
    input  wire        enable,
    input  wire [31:0] addr,
    input  wire [31:0] data_in,
    input  wire        write,

    output wire        tmds_clk_p,
    output wire        tmds_clk_n,
    output wire [2:0]  tmds_d_p,
    output wire [2:0]  tmds_d_n
);

    assign tmds_clk_p = 1'b0;
    assign tmds_clk_n = 1'b1;
    assign tmds_d_p   = 3'b000;
    assign tmds_d_n   = 3'b111;

endmodule
