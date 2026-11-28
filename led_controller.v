module led_controller(
  input wire clk,
  input wire [5:0] data_in,
  input wire enable,
  output wire [5:0] data_out,
  output wire [5:0] leds
);

  reg [5:0] on;

  always @(posedge clk) begin
    if (enable)
      on <= data_in;
  end

  assign data_out = on;
  assign leds = ~on;

endmodule
