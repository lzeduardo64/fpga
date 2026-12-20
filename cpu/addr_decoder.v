module addr_decoder (
  input wire [31:0] addr,
  output wire rom_en,
  output wire ram_en,
  output wire led_en,
  output wire gpu_en,
  output wire tim_a_en,
  output wire led_ws2812_en,
  output wire uart_en,
  output wire sdram_en
);

assign ram_en = (addr <= 32'h00001FFF);

assign led_en = (addr == 32'h00002000);
assign tim_a_en = (addr == 32'h00002004 || addr == 32'h00002008);
assign led_ws2812_en = (addr == 32'h0000200C);
assign uart_en = (addr == 32'h00002010 || addr == 32'h00002011);

assign sdram_en = (addr >= 32'h30000000 && addr <= 32'h301FFFFF);

assign rom_en = (addr >= 32'h80000000 &&
                 addr <= 32'h80005FFF);

assign gpu_en = (addr >= 32'h90000000 &&
                 addr <= 32'h90004AFF);

endmodule
