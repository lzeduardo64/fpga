module ram (
  input wire clk,
  input wire enable,
  input wire write,
  input wire [2:0] width,
  input wire [31:0] addr,
  input wire [31:0] data_in,
  output reg [31:0] data_out
);

  reg [31:0] data[2047:0];

  wire [10:0] addr_in;
  assign addr_in = addr[12:2];

  always @(posedge clk) begin
    if (enable & write) begin
      case (width)
        3'b000: begin
          case (addr[1:0])
            2'b00: data[addr_in][7:0] <= data_in[7:0];
            2'b01: data[addr_in][15:8] <= data_in[7:0];
            2'b10: data[addr_in][23:16] <= data_in[7:0];
            2'b11: data[addr_in][31:24] <= data_in[7:0];
          endcase
        end
        3'b001: begin
          if (addr[1]) data[addr_in][31:16] <= data_in[15:0];
          else data[addr_in][15:0] <= data_in[15:0];
        end
        default: data[addr_in] <= data_in;
      endcase  
    end
    if (enable) data_out <= data[addr_in];
  end
endmodule
