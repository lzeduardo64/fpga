module multiplier(
  input  wire [31:0] a,
  input  wire [31:0] b,
  input  wire [2:0]  mode,

  output wire [31:0] out
);

  wire a_signed = (mode == 3'b001) || (mode == 3'b010); 
  wire b_signed = (mode == 3'b001);                          

  wire signed [32:0] a_ext = {a_signed ? a[31] : 1'b0, a};
  wire signed [32:0] b_ext = {b_signed ? b[31] : 1'b0, b};

  wire signed [65:0] prod = a_ext * b_ext;

  assign out = (mode[1:0] == 2'b00) ? prod[31:0] : prod[63:32];

endmodule
