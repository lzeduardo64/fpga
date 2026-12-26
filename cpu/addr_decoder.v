module addr_decoder (
  input wire [31:0] addr,
  output reg rom_en,
  output reg ram_en,
  output reg led_en,
  output reg gpu_en,
  output reg tim_a_en,
  output reg led_ws2812_en,
  output reg uart_en,
  output reg sdram_en,
  output reg spia_en,
  output reg spib_en
);

always @(*) begin
  rom_en = 0;
  ram_en = 0;
  led_en = 0;
  gpu_en = 0;
  tim_a_en = 0;
  led_ws2812_en = 0;
  uart_en = 0;
  sdram_en = 0;
  spia_en = 0;
  spib_en = 0;

  casez (addr)
    32'h0000_????: ram_en = 1;
    32'h1000_000?: led_en = 1;
    32'h1000_001?: tim_a_en = 1;
    32'h1000_002?: led_ws2812_en = 1;
    32'h1000_003?: uart_en = 1;
    32'h1000_004?: spia_en = 1;
    32'h1000_005?: spib_en = 1;
    32'h20??_????: sdram_en = 1;
    32'h8000_????: rom_en = 1;
    32'h9000_????: gpu_en = 1;
  endcase
end

endmodule
