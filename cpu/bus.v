module bus (
  input wire clk,
  input wire rst,

  output wire [5:0] leds
);

  wire [31:0] addr;
  wire ram_en, rom_en, led_en;
  wire [31:0] ram_data_out, rom_data_out, led_data_out;
  wire cpu_write ;

  wire [31:0] cpu_data_out;
  wire [31:0] cpu_data_in;
  assign cpu_data_in = ram_en ? ram_data_out : rom_en ? rom_data_out : led_en ? {26'd0, led_data_out} : 32'h00000000;

  wire [2:0] cpu_funct3;
  
  addr_decoder decoder(
    .addr(addr),
    .rom_en(rom_en),
    .ram_en(ram_en),
    .led_en(led_en)
  );

  cpu core(
    .clk(clk),
    .addr(addr),
    .write(cpu_write),
    .data_in(cpu_data_in),
    .data_out(cpu_data_out),
    .rst(rst),
    .funct3(cpu_funct3)
  );

  ram ram_inst(
    .clk(clk),
    .enable(ram_en),
    .write(cpu_write),
    .data_in(cpu_data_out),
    .data_out(ram_data_out),
    .addr(addr),
    .width(cpu_funct3)
  );

  rom rom_inst(
    .clk(clk),
    .enable(rom_en),
    .data_out(rom_data_out),
    .addr(addr)
  );

  led_controller led_ctrl(
    .clk(clk),
    .leds(leds),
    .data_in(cpu_data_out[5:0]),
    .data_out(led_data_out[5:0]),
    .enable(led_en),
    .rst(rst)
  );

endmodule
