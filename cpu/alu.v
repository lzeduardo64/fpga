module alu(
  input wire [31:0] a,
  input wire [31:0] b,
  input wire [2:0] mode,
  input wire alt,

  output reg [31:0] out
);

always @(*) begin
    case (mode)
      3'b000: out = alt ? (a - b) : (a + b);
      3'b001: out = a << b[4:0];
      3'b010: out = ($signed(a) < $signed(b)) ? 32'd1 : 32'd0;
      3'b011: out = (a < b) ? 32'd1 : 32'd0;
      3'b100: out = a ^ b;
      3'b101: begin
        if (alt) begin
          out = $signed(a) >>> b[4:0];
        end else begin
          out = a >> b[4:0];
        end
      end
      3'b110: out = a | b;
      3'b111: out = a & b;
      default: out = 32'b0;
    endcase
  end

endmodule
