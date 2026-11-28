module addr_decoder (
  input wire [31:0] addr,
  output wire rom_en,
  output wire ram_en,
  output wire led_en
);

assign ram_en = (addr <= 32'h00001FFF);

assign led_en = (addr == 32'h00002000);

assign rom_en = (addr >= 32'h80000000 &&
                 addr <= 32'h80001FFF);

endmodule
